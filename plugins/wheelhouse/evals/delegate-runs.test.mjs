// delegate-runs.sh prints a session's delegate runs that stopped and the questions waiting on it, each
// once. Each case runs the real script against a stand-in ynh that serves listings from two files.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "patrol-watch",
  "scripts",
  "delegate-runs.sh",
);

// `ynh ps --all --owner <id> --json` serves runs.json, `ynh ps <id> --json` own.json; only "s-1" is known.
const ynhStub = `#!/usr/bin/env bash
echo "$*" >>"$YNH_LOG"
if [ -n "\${YNH_FAIL:-}" ]; then echo "ynh: broken" >&2; exit 1; fi
if [ "$2" = --all ]; then id=$4 f=runs.json; else id=$2 f=own.json; fi
[ "$id" = s-1 ] || { echo '{"error":{"message":"no session \\"'"$id"'\\""}}' >&2; exit 1; }
cat "$YNH_DATA/$f"
`;

const run_ = (id, status, extra = {}) => ({
  session_id: id,
  harness: "local--weller",
  status,
  ...extra,
});
const question = (handle, asked_at, text = "which branch?") => ({
  delegate: "weller",
  handle,
  question: text,
  asked_at,
  waiting_seconds: 5,
});

function withScratch(name, fn) {
  test(name, () => {
    const dir = mkdtempSync(join(tmpdir(), "wheelhouse-delegates-"));
    const wh = join(dir, "wh");
    mkdirSync(join(wh, ".beads"), { recursive: true });
    mkdirSync(join(dir, "bin"));
    writeFileSync(join(dir, "bin", "ynh"), ynhStub);
    chmodSync(join(dir, "bin", "ynh"), 0o755);
    const set = (runs, questions = []) => {
      writeFileSync(join(dir, "runs.json"), JSON.stringify({ sessions: runs }));
      writeFileSync(
        join(dir, "own.json"),
        JSON.stringify({ sessions: [{ session_id: "s-1", open_questions: questions }] }),
      );
    };
    const run = (args = [], env = {}) => {
      const r = spawnSync("bash", [script, "--dir", wh, ...args], {
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: join(dir, "bin") + delimiter + process.env.PATH,
          YNH_SESSION_ID: "s-1",
          YNH_DATA: dir,
          YNH_LOG: join(dir, "ynhlog"),
          ...env,
        },
      });
      return {
        ...r,
        news: r.stdout
          .split("\n")
          .filter(Boolean)
          .map((l) => JSON.parse(l)),
      };
    };
    try {
      fn({ dir, wh, set, run });
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
}

withScratch("the first run saves stopped runs quietly and prints an open question", (h) => {
  h.set([run_("d-1", "ended")], [question("h-1", "2026-01-01T00:00:00Z")]);
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(r.news, [
    {
      kind: "delegate-question",
      delegate: "weller",
      handle: "h-1",
      question: "which branch?",
      asked_at: "2026-01-01T00:00:00Z",
    },
  ]);
  assert.deepEqual(h.run().news, []);
  assert.match(
    readFileSync(join(h.dir, "ynhlog"), "utf8"),
    /^ps --all --owner s-1 --json\nps s-1 --json$/m,
  );
});

withScratch("each run that stops prints once, with its bead if any", (h) => {
  h.set([run_("d-1", "live"), run_("d-2", "live"), run_("d-3", "live"), run_("d-4", "idle")]);
  assert.deepEqual(h.run().news, []);
  h.set([
    run_("d-1", "ended", { bead: "w-1" }),
    run_("d-2", "dead"),
    run_("d-3", "orphaned"),
    run_("d-4", "unreachable"),
  ]);
  assert.deepEqual(h.run().news, [
    {
      kind: "delegate-ended",
      harness: "local--weller",
      status: "ended",
      session_id: "d-1",
      bead: "w-1",
    },
    { kind: "delegate-ended", harness: "local--weller", status: "dead", session_id: "d-2" },
    { kind: "delegate-ended", harness: "local--weller", status: "orphaned", session_id: "d-3" },
  ]);
  h.set([run_("d-3", "ended")]);
  assert.deepEqual(h.run().news, []);
});

withScratch("a new question on the same delegate prints again, and text stays on one line", (h) => {
  h.set([], [question("h-1", "t1")]);
  assert.equal(h.run().news.length, 1);
  h.set([], [question("h-1", "t2", "one\ntwo")]);
  const r = h.run();
  assert.equal(r.news.length, 1);
  assert.equal(r.news[0].question, "one\ntwo");
});

withScratch("the owner can be passed, as an id or an address", (h) => {
  h.set([], [question("h-1", "t1")]);
  assert.equal(h.run(["--owner", "ynh:s-1"], { YNH_SESSION_ID: "other" }).news.length, 1);
});

withScratch("a missing or unknown session, or a failed ynh ps, is a failure, never quiet", (h) => {
  h.set([]);
  const missing = h.run([], { YNH_SESSION_ID: "" });
  assert.equal(missing.status, 3);
  assert.match(missing.stderr, /YNH_SESSION_ID is not set/);
  const unknown = h.run(["--owner", "nope"]);
  assert.equal(unknown.status, 3);
  assert.equal(unknown.stderr, 'delegate-runs: ynh ps failed (exit 1): no session "nope"\n');
  const broken = h.run([], { YNH_FAIL: "1" });
  assert.equal(broken.status, 3);
  assert.match(broken.stderr, /ynh: broken/);
});

withScratch("news is printed even when the memory cannot be saved", (h) => {
  h.set([], [question("h-1", "t1")]);
  writeFileSync(join(h.wh, ".wheelhouse"), "a file, not a folder");
  const r = h.run();
  assert.equal(r.status, 4);
  assert.equal(r.news.length, 1);
});
