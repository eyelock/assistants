// The waker's usage_limit policy (assistants #444): usage-limit.sh releases the stopped seat's session hold,
// records resets_at on the bead, and `check` refuses a wake until the reset has passed. The scripts run for
// real from the installed layout; bd, ynm and ynh are stubbed, and bd keeps the bead's notes in a file.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const roster = {
  seats: [
    { name: "Hynde", group: "workers", command: "hynde", harness: "harnesses/hynde" },
    { name: "Hq", group: "desk", command: "hq", harness: "." },
    {
      name: "Router",
      group: "standing",
      command: "router",
      harness: "harnesses/router",
      role: "dispatcher",
    },
  ],
  humans: [{ name: "Rook", command: "rook", default: true }],
};

function wheelhouse(t, liveSessions = []) {
  const dir = mkdtempSync(join(tmpdir(), "usage-limit-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify(roster),
  );
  for (const [skill, files] of [
    ["wake", ["session.sh"]],
    ["work-graph", ["usage-limit.sh", "ask.sh", "memory.sh", "wheelhouse-lib.sh"]],
  ]) {
    mkdirSync(join(dir, "plugin", "skills", skill, "scripts"), { recursive: true });
    for (const f of files)
      copyFileSync(
        join(plugin, "skills", skill, "scripts", f),
        join(dir, "plugin", "skills", skill, "scripts", f),
      );
  }
  mkdirSync(join(dir, "bin"));
  const bin = (name, body) => {
    writeFileSync(join(dir, "bin", name), `#!/bin/sh\n${body}\n`);
    chmodSync(join(dir, "bin", name), 0o755);
  };
  bin("ynm", `echo "$@" >> "${dir}/ynm.log"\necho '{"memoryId":"01ABCDEFGHJKMNPQRSTVWXYZ01"}'`);
  bin(
    "bd",
    `case "$1" in
update) while [ "$1" != --append-notes ]; do shift; done; printf '%s\\n' "$2" >> "${dir}/notes" ;;
show) jq -Rs '[{id: "w-1", title: "x", labels: ["repo:x"], notes: .}]' "${dir}/notes" 2>/dev/null || echo '[{"id":"w-1"}]' ;;
*) echo '[]' ;;
esac`,
  );
  bin("ynh", `echo '${JSON.stringify({ sessions: liveSessions })}'`);
  return dir;
}
const script = (dir, skill, name, args, env = {}) =>
  spawnSync("bash", [join(dir, "plugin", "skills", skill, "scripts", name), ...args], {
    cwd: dir,
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${join(dir, "bin")}:${process.env.PATH}`,
      WAKE_SESSION_TOKEN: "waker",
      ...env,
    },
  });
const usage = (dir, args, env) => script(dir, "work-graph", "usage-limit.sh", args, env);
const json = (r) => JSON.parse(r.stdout);
const notes = (dir) => readFileSync(join(dir, "notes"), "utf8");
const hold = (dir, h) => {
  mkdirSync(join(dir, ".wheelhouse", "sessions"), { recursive: true });
  writeFileSync(join(dir, ".wheelhouse", "sessions", "hynde.json"), JSON.stringify(h));
};
const holdExists = (dir) => existsSync(join(dir, ".wheelhouse", "sessions", "hynde.json"));
const record = ["record", "--bead", "w-1", "--seat", "hynde", "--from", "router"];
const limit = [...record, "--reason", "usage_limit"];
const RESET = "2026-12-22T20:20:00Z";

test("a usage_limit result releases the hold, records resets_at and tells the desk", (t) => {
  const dir = wheelhouse(t);
  hold(dir, { token: "waker", label: "hynde subagent" });
  const r = usage(dir, [...limit, "--resets-at", RESET]);
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(json(r), {
    bead: "w-1",
    seat: "hynde",
    resets_at: RESET,
    hold: "released",
    report: "sent",
  });
  assert.equal(holdExists(dir), false);
  assert.match(notes(dir), new RegExp(`^usage_limit: seat=hynde resets_at=${RESET} at=`));
  assert.match(readFileSync(join(dir, "ynm.log"), "utf8"), /seat\/hq/);
});

test("check refuses a wake until the reset has passed", (t) => {
  const dir = wheelhouse(t);
  usage(dir, [...limit, "--resets-at", RESET]);
  const before = usage(dir, ["check", "--bead", "w-1"], {
    USAGE_LIMIT_NOW: "2026-12-22T20:19:59Z",
  });
  assert.equal(before.status, 10);
  assert.deepEqual(json(before), { bead: "w-1", wake: false, resets_at: RESET });
  const after = usage(dir, ["check", "--bead", "w-1"], { USAGE_LIMIT_NOW: RESET });
  assert.equal(after.status, 0);
  assert.equal(json(after).wake, true);
});

test("with no reset time the bead waits until it is cleared", (t) => {
  const dir = wheelhouse(t);
  const r = usage(dir, limit);
  assert.equal(json(r).resets_at, null);
  assert.match(notes(dir), /resets_at=none/);
  const late = { USAGE_LIMIT_NOW: "2030-01-01T00:00:00Z" };
  assert.equal(usage(dir, ["check", "--bead", "w-1"], late).status, 10);
  usage(dir, ["clear", "--bead", "w-1", "--from", "hq", "--why", "the human says it lifted"]);
  assert.equal(usage(dir, ["check", "--bead", "w-1"]).status, 0);
});

test("a bead with no usage limit may be woken", (t) => {
  const dir = wheelhouse(t);
  assert.equal(usage(dir, ["check", "--bead", "w-1"]).status, 0);
});

test("a hold whose ynh session is gone is released; a live holder's is left", (t) => {
  const dead = wheelhouse(t);
  hold(dead, { token: "other", label: "hynde", ynh: "gone" });
  assert.equal(json(usage(dead, limit)).hold, "released");
  const live = wheelhouse(t, [{ session_id: "alive" }]);
  hold(live, { token: "other", label: "hynde", ynh: "alive" });
  assert.equal(json(usage(live, limit)).hold, "not-yours");
  assert.equal(holdExists(live), true);
  const tokenless = wheelhouse(t);
  hold(tokenless, { token: "", label: "hynde" });
  assert.equal(json(usage(tokenless, limit)).hold, "not-yours");
});

test("a hold taken while --stopped waits on ynh ps is left", (t) => {
  const dir = wheelhouse(t);
  hold(dir, { token: "other", label: "hynde", ynh: "gone" });
  const file = join(dir, ".wheelhouse", "sessions", "hynde.json");
  const fresh = JSON.stringify({ token: "new", label: "hynde", ynh: "alive" });
  writeFileSync(
    join(dir, "bin", "ynh"),
    `#!/bin/sh\nprintf '%s\\n' '${fresh}' > '${file}'\necho '{"sessions":[{"session_id":"alive"}]}'\n`,
  );
  assert.equal(json(usage(dir, limit)).hold, "not-yours");
  assert.equal(readFileSync(file, "utf8").trim(), fresh);
});

test("the desk as waker sends no report to itself", (t) => {
  const dir = wheelhouse(t);
  const r = usage(dir, [...limit.map((a) => (a === "router" ? "hq" : a))]);
  assert.equal(json(r).report, "desk");
});

test("another reason, or a reset time that is not one, records nothing", (t) => {
  const dir = wheelhouse(t);
  hold(dir, { token: "waker" });
  assert.equal(usage(dir, [...record, "--reason", "error"]).status, 4);
  assert.equal(usage(dir, [...limit, "--resets-at", "8pm"]).status, 1);
  assert.equal(holdExists(dir), true);
  assert.equal(existsSync(join(dir, "notes")), false);
});

test("--stopped is refused on take", (t) => {
  const dir = wheelhouse(t);
  const r = script(dir, "wake", "session.sh", ["take", "--seat", "hynde", "--stopped"]);
  assert.equal(r.status, 1);
});
