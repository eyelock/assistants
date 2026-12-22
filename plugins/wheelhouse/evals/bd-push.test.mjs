// bd-push.sh pushes the work graph with a time limit and reports one JSON line. Each case runs the
// real script in a scratch Wheelhouse against a bd stub.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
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
[ -z "$BD_LOG" ] || echo "$*" >> "$BD_LOG"
case "$1" in
  gc) case "$BD_GC" in fail) echo "gc broke" >&2; exit 1 ;; esac; echo "Dolt GC: 1.8 GB to 0.4 GB"; exit 0 ;;
  sql) case "$2" in "call dolt_push('origin','main')") ;; *) echo "unexpected sql: $2" >&2; exit 9 ;; esac ;;
  dolt) [ "$2" = push ] || { echo "unexpected bd: $*" >&2; exit 9; }
        [ -z "$BD_PROXIED_REFUSES" ] || { echo "dolt push is not supported in proxied-server mode" >&2; exit 1; } ;;
  *) echo "unexpected bd: $*" >&2; exit 9 ;;
esac
case "$BD_MODE" in
  ok) echo "pushed 3 commits"; exit 0 ;;
  fail) echo "remote rejected"; echo "second line"; exit 1 ;;
  quiet-fail) echo "stderr only reason" >&2; exit 1 ;;
  slow) exec sleep 30 ;;
  mid) sleep 3; echo "pushed big"; exit 0 ;;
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
      extra = {},
    ) => {
      const r = spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: path,
          BD_MODE: mode,
          WL_KILL_GRACE: "1",
          BD_LOG: join(dir, "bd.log"),
          BD_PROXIED_REFUSES: existsSync(join(dir, "wh", ".beads", "metadata.json")) ? "1" : "",
          ...extra,
        },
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

const proxied = (h) =>
  writeFileSync(join(h.dir, "wh", ".beads", "metadata.json"), '{"dolt_mode":"proxied-server"}');
const calls = (h) =>
  existsSync(join(h.dir, "bd.log")) ? readFileSync(join(h.dir, "bd.log"), "utf8") : "";

test("proxied-server mode pushes through dolt_push, never bd dolt push, and runs the GC", () => {
  const h = harness();
  try {
    proxied(h);
    const r = h.run("ok");
    assert.equal(r.status, 0, r.stderr);
    assert.equal(r.json.push, "pushed");
    assert.equal(r.json.gc, "ran");
    const log = calls(h);
    assert.match(log, /^sql call dolt_push\('origin','main'\)$/m);
    assert.match(log, /^gc --skip-decay --force$/m);
    assert.doesNotMatch(log, /dolt push/);
    const stamp = JSON.parse(readFileSync(join(h.dir, "wh", ".wheelhouse", "bd-gc.json"), "utf8"));
    assert.equal(stamp.result, "ran");
    assert.match(stamp.detail, /Dolt GC:/);
  } finally {
    h.done();
  }
});

test("proxied-server mode runs the GC at most once an hour, and not after a failed push", () => {
  const h = harness();
  try {
    proxied(h);
    assert.equal(h.run("ok").json.gc, "ran");
    assert.equal(h.run("ok").json.gc, "skipped");
    assert.equal(h.run("ok", ["--dir", join(h.dir, "wh"), "--gc-every", "0"]).json.gc, "off");
    rmSync(join(h.dir, "wh", ".wheelhouse"), { recursive: true });
    const r = h.run("fail");
    assert.equal(r.status, 3);
    assert.deepEqual(r.json, { push: "failed", detail: "remote rejected", gc: "skipped" });
  } finally {
    h.done();
  }
});

test("a GC that fails is reported but never fails the push, and is tried again", () => {
  const h = harness();
  try {
    proxied(h);
    const r = h.run("ok", ["--dir", join(h.dir, "wh")], undefined, { BD_GC: "fail" });
    assert.equal(r.status, 0);
    assert.equal(r.json.push, "pushed");
    assert.equal(r.json.gc, "failed");
    assert.equal(h.run("ok").json.gc, "ran");
  } finally {
    h.done();
  }
});

test("an embedded Wheelhouse keeps bd dolt push and prints no gc field", () => {
  const h = harness();
  try {
    writeFileSync(join(h.dir, "wh", ".beads", "metadata.json"), '{"dolt_mode":"embedded"}');
    const r = h.run("ok", ["--dir", join(h.dir, "wh")], undefined, { BD_PROXIED_REFUSES: "" });
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json, { push: "pushed", detail: "pushed 3 commits" });
    assert.equal(calls(h).trim(), "dolt push");
  } finally {
    h.done();
  }
});

test("a push after a GC is bounded by --big-secs, the flag clears on success, and a GC marks the next push pending", () => {
  const h = harness();
  try {
    proxied(h);
    const wh = join(h.dir, "wh");
    const stampPath = join(wh, ".wheelhouse", "bd-gc.json");
    const args = ["--dir", wh, "--secs", "1", "--big-secs", "10"];
    // No flag: the plain bound applies and a slow push times out.
    assert.equal(h.run("mid", args).json.push, "timeout");
    // The GC marks the next push pending.
    assert.equal(h.run("ok").json.gc, "ran");
    assert.equal(JSON.parse(readFileSync(stampPath, "utf8")).pending, true);
    // Pending: the same slow push fits --big-secs, and the flag clears.
    assert.equal(h.run("mid", args).json.push, "pushed");
    assert.equal(JSON.parse(readFileSync(stampPath, "utf8")).pending, false);
    // A pending push that times out keeps the flag.
    writeFileSync(
      stampPath,
      JSON.stringify({ last: Math.floor(Date.now() / 1000), pending: true }),
    );
    assert.equal(
      h.run("slow", ["--dir", wh, "--secs", "1", "--big-secs", "2"]).json.push,
      "timeout",
    );
    assert.equal(JSON.parse(readFileSync(stampPath, "utf8")).pending, true);
  } finally {
    h.done();
  }
});

test("BD_PUSH_GC_EVERY sets the GC interval, and --gc-every beats it", () => {
  const h = harness();
  try {
    proxied(h);
    assert.equal(h.run("ok").json.gc, "ran");
    assert.equal(h.run("ok").json.gc, "skipped");
    assert.equal(
      h.run("ok", ["--dir", join(h.dir, "wh")], undefined, { BD_PUSH_GC_EVERY: "0" }).json.gc,
      "off",
    );
    assert.equal(
      h.run("ok", ["--dir", join(h.dir, "wh"), "--gc-every", "0"], undefined, {
        BD_PUSH_GC_EVERY: "5",
      }).json.gc,
      "off",
    );
  } finally {
    h.done();
  }
});
