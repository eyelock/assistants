// memory-checks.sh holds the doctor's backend-dependent memory checks. Each case runs the real
// script in a scratch Wheelhouse, with memory.sh, ynm and bd stubbed: memory.sh answers the backend
// from $BACKEND (or fails with $BACKEND_FAIL) and a recall from $RECALL; ynm and bd answer from
// files in $STUB_DIR. PATH holds only jq, git, node and the stubs.
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const script = join(plugin, "skills", "doctor", "scripts", "memory-checks.sh");

// Linux refuses one argument over 131072 bytes (assistants #544). A jq wrapper on the path refuses one
// too, so a case fails on macOS as well, which allows it.
const LIMIT = 131072;
const realJq = execFileSync("sh", ["-c", "command -v jq"], { encoding: "utf8" }).trim();
const jqStub = `#!/bin/bash
LC_ALL=C
for a in "$@"; do
  [ \${#a} -le ${LIMIT} ] || { echo "jq: Argument list too long" >&2; exit 126; }
done
exec "${realJq}" "$@"
`;

const memoryStub = `#!/bin/sh
case "$1" in
  backend) [ -z "$BACKEND_FAIL" ] || { echo "$BACKEND_FAIL" >&2; exit 2; }; echo "$BACKEND" ;;
  recall) printf '%s\\n' "$RECALL" ;;
esac
`;
const ynmStub = `#!/bin/sh
printf '%s\\n' "$*" >> "$STUB_DIR/ynm.log"
cat "$STUB_DIR/ynm.json"
`;
const bdStub = `#!/usr/bin/env node
const fs = require("node:fs");
const d = process.env.STUB_DIR;
const a = process.argv.slice(2).filter((x) => x !== "--readonly");
if (a[0] === "memories") {
  if (process.env.BAD_MEMORIES) process.exit(1);
  console.log(fs.readFileSync(d + "/memories.json", "utf8"));
} else if (a[0] === "dolt") console.log(process.env.REMOTE ? '[{"name":"origin"}]' : "[]");
`;

function setup({ memsh = true, wheelhouseJson, ynm = "[]", memories = "{}", withBd = true } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-memchecks-"));
  const wh = join(dir, "wh");
  const bin = join(dir, "bin");
  mkdirSync(bin);
  mkdirSync(join(wh, ".beads"), { recursive: true });
  mkdirSync(join(wh, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(wh, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  mkdirSync(join(wh, "scripts"));
  for (const t of ["jq", "git", "node"]) {
    const found = spawnSync("sh", ["-c", `command -v ${t}`], { encoding: "utf8" }).stdout.trim();
    symlinkSync(found, join(bin, t));
  }
  const put = (path, body) => {
    writeFileSync(path, body);
    chmodSync(path, 0o755);
  };
  put(join(bin, "ynm"), ynmStub);
  if (withBd) put(join(bin, "bd"), bdStub);
  // The scripts run where ynh installs them: the doctor's script beside the work-graph skill, which
  // holds the library and memory.sh. A Wheelhouse's own scripts/ plays no part.
  if (wheelhouseJson) writeFileSync(join(wh, "wheelhouse.json"), wheelhouseJson);
  writeFileSync(join(dir, "ynm.json"), ynm);
  writeFileSync(join(dir, "memories.json"), memories);
  const skills = join(dir, "skills");
  mkdirSync(join(skills, "doctor", "scripts"), { recursive: true });
  mkdirSync(join(skills, "work-graph", "scripts"), { recursive: true });
  const at = join(skills, "doctor", "scripts", "memory-checks.sh");
  copyFileSync(script, at);
  copyFileSync(
    join(plugin, "skills", "work-graph", "scripts", "wheelhouse-lib.sh"),
    join(skills, "work-graph", "scripts", "wheelhouse-lib.sh"),
  );
  if (memsh) put(join(skills, "work-graph", "scripts", "memory.sh"), memoryStub);
  return { dir, wh, bin, at };
}

function run(ctx, args, env = {}) {
  const r = spawnSync("/bin/bash", [ctx.at, ...args, "--dir", ctx.wh], {
    encoding: "utf8",
    env: { PATH: `${ctx.bin}:/usr/bin:/bin`, HOME: ctx.dir, STUB_DIR: ctx.dir, ...env },
  });
  rmSync(ctx.dir, { recursive: true, force: true });
  return r;
}

test("backend prints what memory.sh says", () => {
  const r = run(setup(), ["backend"], { BACKEND: "beads" });
  assert.equal(r.status, 0);
  assert.equal(r.stdout, "beads\n");
});

test("backend fails with memory.sh's reason when it can't be told", () => {
  const r = run(setup(), ["backend"], { BACKEND_FAIL: "wheelhouse.json is not JSON" });
  assert.equal(r.status, 1);
  assert.match(r.stdout, /wheelhouse\.json is not JSON/);
});

test("with no memory.sh, a wheelhouse.json that names Beads is refused", () => {
  const r = run(setup({ memsh: false, wheelhouseJson: '{"memory":"beads"}' }), ["backend"]);
  assert.equal(r.status, 1);
  assert.match(r.stdout, /no memory\.sh/);
});

test("with no memory.sh and no memory key, the backend is ynm", () => {
  const r = run(setup({ memsh: false }), ["backend"]);
  assert.equal(r.status, 0);
  assert.equal(r.stdout, "ynm\n");
});

test("beads reads more than 128 KB of memories", () => {
  const memories = Object.fromEntries(
    Array.from({ length: 70 }, (_, i) => [`k${i}`, "x".repeat(2000)]),
  );
  const ctx = setup({ memories: JSON.stringify(memories) });
  rmSync(join(ctx.bin, "jq"));
  writeFileSync(join(ctx.bin, "jq"), jqStub);
  chmodSync(join(ctx.bin, "jq"), 0o755);
  const r = run(ctx, ["beads"], { BACKEND: "beads", REMOTE: "1" });
  assert.equal(r.status, 0, r.stderr);
  assert.match(r.stdout, /70 memories/);
});

test("beads reports readable memory and a Dolt remote", () => {
  const ctx = setup({ memories: '{"schema_version":1,"a":"x","b":"y"}' });
  const r = run(ctx, ["beads"], { BACKEND: "beads", REMOTE: "1" });
  assert.equal(r.status, 0);
  const checks = JSON.parse(r.stdout);
  assert.deepEqual(
    checks.map((c) => [c.name, c.ok]),
    [
      ["beads memory readable", true],
      ["beads memory shared", true],
    ],
  );
  assert.equal(checks[0].detail, "2 memories");
});

test("beads warns when there is no Dolt remote, and errors when memories can't be read", () => {
  const r = run(setup({ memories: "not json" }), ["beads"], { BACKEND: "beads" });
  assert.equal(r.status, 0);
  const checks = JSON.parse(r.stdout);
  assert.deepEqual(
    checks.map((c) => [c.name, c.ok, c.level]),
    [
      ["beads memory readable", false, "error"],
      ["beads memory shared", false, "warn"],
    ],
  );
});

test("beads prints an empty list when bd is missing", () => {
  const r = run(setup({ withBd: false }), ["beads"], { BACKEND: "beads" });
  assert.equal(r.status, 0);
  assert.equal(r.stdout.trim(), "[]");
});

test("born with ynm: yes only for a pinned identity in the seat's namespace", () => {
  const pinned = '[{"namespace":"wheelhouse/hq/seat/wick","pinned":true}]';
  assert.equal(
    run(setup({ ynm: pinned }), ["born", "--seat", "wick"], { BACKEND: "ynm" }).stdout,
    "yes\n",
  );
  const other = run(
    setup({ ynm: '[{"namespace":"wheelhouse/hq/seat/eno","pinned":true}]' }),
    ["born", "--seat", "wick"],
    { BACKEND: "ynm" },
  );
  assert.equal(other.stdout, "no\n");
  const unpinned = run(
    setup({ ynm: '[{"namespace":"wheelhouse/hq/seat/wick","pinned":false}]' }),
    ["born", "--seat", "wick"],
    { BACKEND: "ynm" },
  );
  assert.equal(unpinned.stdout, "no\n");
});

test("born with Beads reads the identity through memory.sh", () => {
  const yes = run(setup(), ["born", "--seat", "wick"], {
    BACKEND: "beads",
    RECALL: '[{"id":"seat/wick/identity"}]',
  });
  assert.equal(yes.stdout, "yes\n");
  const no = run(setup(), ["born", "--seat", "wick"], { BACKEND: "beads", RECALL: "[]" });
  assert.equal(no.stdout, "no\n");
});

test("human says whether memory holds human/<name>, on either backend", () => {
  // Both backends ask memory.sh, which reads a human's new and old names.
  for (const [RECALL, want] of [
    ['[{"id":"1"}]', "yes\n"],
    ["[]", "no\n"],
  ]) {
    assert.equal(run(setup(), ["human", "--name", "pat"], { BACKEND: "ynm", RECALL }).stdout, want);
  }
  assert.equal(
    run(setup(), ["human", "--name", "pat"], {
      BACKEND: "beads",
      RECALL: '[{"id":"human/pat/note/1"}]',
    }).stdout,
    "yes\n",
  );
});

test("a bad argument or command is refused with usage", () => {
  const bad = run(setup(), ["backend", "--bogus"], { BACKEND: "ynm" });
  assert.equal(bad.status, 1);
  assert.match(bad.stderr, /unknown argument: --bogus/);
  const none = run(setup(), ["bogus"], { BACKEND: "ynm" });
  assert.equal(none.status, 1);
  assert.match(none.stderr, /usage: memory-checks\.sh/);
});
