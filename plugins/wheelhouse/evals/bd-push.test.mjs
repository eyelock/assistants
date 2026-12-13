// bd-push.sh pushes the work graph with a time limit and reports one JSON line. Each case runs the
// real script in a scratch Wheelhouse against a bd stub.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "work-graph",
  "scripts",
  "bd-push.sh",
);

const bdStub = `#!/bin/sh
[ "$1 $2" = "dolt push" ] || { echo "unexpected bd: $*" >&2; exit 9; }
case "$BD_MODE" in
  ok) echo "pushed 3 commits"; exit 0 ;;
  fail) echo "remote rejected"; echo "second line"; exit 1 ;;
  quiet-fail) echo "stderr only reason" >&2; exit 1 ;;
  slow) exec sleep 30 ;;
esac
`;

function harness() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-bdpush-"));
  mkdirSync(join(dir, "bin"));
  mkdirSync(join(dir, "wh", ".beads"), { recursive: true });
  writeFileSync(join(dir, "bin", "bd"), bdStub);
  chmodSync(join(dir, "bin", "bd"), 0o755);
  return {
    dir,
    run: (
      mode,
      args = ["--dir", join(dir, "wh")],
      path = `${join(dir, "bin")}:${process.env.PATH}`,
    ) => {
      const r = spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: { ...process.env, PATH: path, BD_MODE: mode, WL_KILL_GRACE: "1" },
      });
      let json = null;
      try {
        json = JSON.parse(r.stdout);
      } catch {}
      return { ...r, json };
    },
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

test("a push that succeeds is pushed, exit 0, with the first line of bd's output", () => {
  const h = harness();
  try {
    const r = h.run("ok");
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json, { push: "pushed", detail: "pushed 3 commits" });
  } finally {
    h.done();
  }
});

test("a push that fails is failed, exit 3, with the first line only; a reason on stderr counts", () => {
  const h = harness();
  try {
    const r = h.run("fail");
    assert.equal(r.status, 3);
    assert.deepEqual(r.json, { push: "failed", detail: "remote rejected" });
    assert.equal(h.run("quiet-fail").json.detail, "stderr only reason");
  } finally {
    h.done();
  }
});

test("a push past --secs is a timeout, exit 3", () => {
  const h = harness();
  try {
    const r = h.run("slow", ["--dir", join(h.dir, "wh"), "--secs", "1"]);
    assert.equal(r.status, 3);
    assert.equal(r.json.push, "timeout");
  } finally {
    h.done();
  }
});

test("with no perl on PATH the push is refused and reported, never run unbounded", () => {
  const h = harness();
  try {
    const bare = join(h.dir, "bare");
    mkdirSync(bare);
    for (const t of [
      "bash",
      "jq",
      "head",
      "cat",
      "dirname",
      "sed",
      "awk",
      "date",
      "grep",
      "tr",
      "cut",
      "env",
    ]) {
      const p = spawnSync("sh", ["-c", `command -v ${t}`], { encoding: "utf8" }).stdout.trim();
      if (p) symlinkSync(p, join(bare, t));
    }
    symlinkSync(join(h.dir, "bin", "bd"), join(bare, "bd"));
    const r = h.run("ok", ["--dir", join(h.dir, "wh")], bare);
    assert.equal(r.status, 3, r.stderr);
    assert.equal(r.json.push, "failed");
    assert.match(r.json.detail, /no perl/);
  } finally {
    h.done();
  }
});

test("a folder with no .beads is exit 2, and bad arguments are exit 1", () => {
  const h = harness();
  try {
    assert.equal(h.run("ok", ["--dir", join(h.dir, "none")]).status, 2);
    assert.equal(h.run("ok", ["--bogus"]).status, 1);
    assert.equal(h.run("ok", ["--secs", "0"]).status, 1);
  } finally {
    h.done();
  }
});
