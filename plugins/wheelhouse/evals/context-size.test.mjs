// context-size.sh: the before_prompt/after_tool hook that tells a long-running seat to hand off.

import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { appendFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const script = path.resolve(here, "../skills/seat-conduct/scripts/context-size.sh");

function world(t) {
  const dir = mkdtempSync(path.join(tmpdir(), "context-size-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const transcript = path.join(dir, "t.jsonl");
  const line = (text) => appendFileSync(transcript, `${text}\n`);
  const reply = (cacheRead, isSidechain = false) =>
    line(
      JSON.stringify({
        type: "assistant",
        isSidechain,
        message: {
          usage: {
            input_tokens: 2,
            cache_creation_input_tokens: 1000,
            cache_read_input_tokens: cacheRead,
          },
        },
      }),
    );
  const env = { ...process.env, TMPDIR: dir };
  delete env.CONTEXT_HANDOFF_LIMIT;
  // The hook runs under a shell that stands in for `claude`, holding the arguments ynh gave it.
  const feed = (input, extra = {}, args = []) =>
    execFileSync("bash", ["-c", 'bash "$0"; exit $?', script, ...args], {
      argv0: "claude",
      input,
      env: { ...env, ...extra },
      encoding: "utf8",
    });
  const run = (event, fields = {}, extra = {}, args = []) =>
    feed(
      JSON.stringify({ hook_event_name: event, transcript_path: transcript, ...fields }),
      extra,
      args,
    );
  const message = (out) => JSON.parse(out).hookSpecificOutput;
  return { dir, line, reply, run, feed, message };
}

test("silent below the limit, and past it names the size and the event", (t) => {
  const w = world(t);
  w.reply(350000);
  assert.equal(w.run("PostToolUse"), "");
  w.reply(410000);
  const out = w.message(w.run("PostToolUse"));
  assert.equal(out.hookEventName, "PostToolUse");
  assert.match(out.additionalContext, /about 411k tokens, past the 400k/);
});

test("after a tool call it repeats only each further 10k; at a prompt every time", (t) => {
  const w = world(t);
  w.reply(410000);
  assert.notEqual(w.run("PostToolUse"), "");
  assert.equal(w.run("PostToolUse"), "");
  assert.equal(w.message(w.run("UserPromptSubmit")).hookEventName, "UserPromptSubmit");
  assert.notEqual(w.run("UserPromptSubmit"), "");
  w.reply(425000);
  assert.match(w.run("PostToolUse"), /about 426k/);
});

test("a compaction resets, so the next crossing speaks again", (t) => {
  const w = world(t);
  w.reply(425000);
  w.run("PostToolUse");
  w.reply(40000);
  assert.equal(w.run("PostToolUse"), "");
  w.reply(402000);
  assert.match(w.run("PostToolUse"), /about 403k/);
});

test("skips sidechain, non-assistant and unreadable lines", (t) => {
  const w = world(t);
  w.reply(402000);
  w.reply(10000, true);
  w.line(JSON.stringify({ type: "user", message: { content: "a tool result" } }));
  w.line("not json");
  assert.match(w.run("UserPromptSubmit"), /about 403k/);
});

test("silent in a subagent, with no usage or transcript, and on an empty payload", (t) => {
  const w = world(t);
  w.reply(410000);
  assert.equal(w.run("UserPromptSubmit", { agent_id: "a1" }), "");
  assert.equal(w.run("UserPromptSubmit", { transcript_path: path.join(w.dir, "none.jsonl") }), "");
  assert.equal(w.feed(""), "");
  const other = path.join(w.dir, "other.jsonl");
  appendFileSync(other, `${JSON.stringify({ type: "response_item", payload: {} })}\n`);
  assert.equal(w.run("UserPromptSubmit", { transcript_path: other }), "");
});

test("the limit can be changed", (t) => {
  const w = world(t);
  w.reply(410000);
  assert.equal(w.run("UserPromptSubmit", {}, { CONTEXT_HANDOFF_LIMIT: "500000" }), "");
});

test("a limit that is not a whole number falls back to the default", (t) => {
  const w = world(t);
  w.reply(410000);
  for (const limit of ["400k", "4e5", "-1", "0500000", " "]) {
    const out = w.message(w.run("UserPromptSubmit", {}, { CONTEXT_HANDOFF_LIMIT: limit }));
    assert.match(out.additionalContext, /past the 400k/, limit);
  }
});

test("the limit follows the context level ynh set", (t) => {
  for (const [args, limit] of [
    [["--autocompact", "300000"], 250],
    [["--autocompact", "500000"], 400],
    [["--autocompact=700000"], 600],
    [["--autocompact", "123456"], 400],
    [[], 400],
  ]) {
    const w = world(t);
    w.reply(limit * 1000 - 2000);
    assert.equal(w.run("UserPromptSubmit", {}, {}, args), "", `below, ${args}`);
    w.reply(limit * 1000);
    const out = w.message(w.run("UserPromptSubmit", {}, {}, args));
    assert.match(out.additionalContext, new RegExp(`past the ${limit}k`), `${args}`);
  }
});

test("CONTEXT_HANDOFF_LIMIT beats the level", (t) => {
  const w = world(t);
  w.reply(260000);
  const level = ["--autocompact", "700000"];
  const out = w.run("UserPromptSubmit", {}, { CONTEXT_HANDOFF_LIMIT: "200000" }, level);
  assert.match(w.message(out).additionalContext, /past the 200k/);
});

test("--help prints usage", () => {
  assert.match(
    execFileSync("bash", [script, "--help"], { encoding: "utf8" }),
    /Usage: context-size\.sh/,
  );
});
