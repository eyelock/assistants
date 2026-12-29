// ask.sh and inbox.sh tell a bead that does not exist from a bd that is busy or failed: the
// first is "no bead <id>", the others say bd failed or timed out and never claim the bead is missing.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const scripts = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "work-graph",
  "scripts",
);

const roster = {
  seats: [
    { name: "Hq", group: "desk", command: "hq", harness: ".", mandate: "Talk." },
    {
      name: "Gore",
      group: "workers",
      command: "gore",
      harness: "harnesses/gore",
      mandate: "Build.",
    },
  ],
  humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
};

// bdBody is the shell body of a bd whose `show` misbehaves in one way.
function run(script, args, bdBody, env = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-read-bead-"));
  try {
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify(roster),
    );
    mkdirSync(join(dir, "bin"));
    writeFileSync(join(dir, "bin", "bd"), `#!/bin/sh\n${bdBody}\n`);
    chmodSync(join(dir, "bin", "bd"), 0o755);
    return spawnSync("bash", [join(scripts, script), ...args, "--dir", "."], {
      cwd: dir,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        BEADS_ACTOR: "",
        WL_RETRIES: "2",
        WL_RETRY_PAUSE: "0",
        ...env,
      },
    });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const answer = ["answer", "hq-9", "--text", "x", "--from", "gore"];
const close = ["close", "hq-9", "--reason", "done", "--from", "hq"];

const notFound = `echo '{"error":"no issues found matching the provided IDs"}'; exit 1`;
const busy = `echo "Error: database is locked by another process" >&2; exit 1`;
const slow = "sleep 5";

for (const [script, args] of [
  ["ask.sh", answer],
  ["inbox.sh", close],
]) {
  test(`${script}: a bead bd cannot find is 'no bead'`, () => {
    const r = run(script, args, `case "$1" in show) ${notFound} ;; esac`);
    assert.equal(r.status, 1, r.stderr);
    assert.match(r.stderr, /no bead hq-9/);
  });

  test(`${script}: a busy bd is said to have failed, never 'no bead'`, () => {
    const r = run(script, args, `case "$1" in show) ${busy} ;; esac`);
    assert.equal(r.status, 3, r.stderr);
    assert.match(r.stderr, /bd failed reading hq-9/);
    assert.match(r.stderr, /database is locked/);
    assert.doesNotMatch(r.stderr, /^no bead/m);
  });

  test(`${script}: a bd that times out is said to be busy, never 'no bead'`, () => {
    const r = run(script, args, `case "$1" in show) ${slow} ;; esac`, {
      WL_BD_SECS: "1",
      ASK_BD_TIMEOUT: "1",
      WL_KILL_GRACE: "0",
    });
    assert.equal(r.status, 3, r.stderr);
    assert.match(r.stderr, /timed out after 1s reading hq-9/);
    assert.doesNotMatch(r.stderr, /(^|: )no bead/m);
  });
}

test("ask.sh: a bd that is busy once and then answers is tried again", () => {
  const body = `f="$0.n"; case "$1" in show) if [ ! -f "$f" ]; then : > "$f"; ${busy}; fi
echo '[{"id":"hq-9","status":"open","assignee":"gore","labels":["ask","ask:question"],"created_by":"hq","comments":[]}]' ;; esac`;
  const r = run("ask.sh", answer, body);
  assert.doesNotMatch(r.stderr, /bd failed reading|no bead/);
});

for (const [script, args] of [
  ["ask.sh", answer],
  ["inbox.sh", close],
]) {
  test(`${script}: reading a bead needs no temp file (TMPDIR unwritable)`, () => {
    const r = run(script, args, `case "$1" in show) ${busy} ;; esac`, {
      TMPDIR: "/nonexistent-wheelhouse-tmp",
    });
    assert.equal(r.status, 3, r.stderr);
    assert.match(r.stderr, /bd failed reading hq-9/);
    assert.match(r.stderr, /database is locked/);
    assert.doesNotMatch(r.stderr, /no temporary file/);
  });
}
