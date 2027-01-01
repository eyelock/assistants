// sync.sh in bd's proxied-server mode (.beads/metadata.json's dolt_mode). bd refuses `bd dolt remote list`
// and `bd sync` there, and the Wheelhouse's scheduled push carries the work graph, so neither a start nor
// an end asks bd to sync, and neither reports the refusal as a failed or timed-out sync ("bd busy").
// Each case runs the real sync.sh in a git repository with a remote, with bd and ynm stubbed to log every
// call and bd refusing what the real one refuses in this mode.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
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

function run(args, { backend = "ynm", mode = "proxied-server" } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-sync-proxied-"));
  try {
    mkdirSync(join(dir, "scripts"));
    writeFileSync(
      join(dir, "scripts", "sync.sh"),
      readFileSync(join(plugin, "skills", "wake", "scripts", "sync.sh")),
    );
    writeFileSync(
      join(dir, "scripts", "wheelhouse-lib.sh"),
      readFileSync(join(plugin, "skills", "work-graph", "scripts", "wheelhouse-lib.sh")),
    );
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify({ seats: [], humans: [] }),
    );
    writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify({ memory: backend }));
    mkdirSync(join(dir, ".beads"));
    writeFileSync(join(dir, ".beads", "metadata.json"), JSON.stringify({ dolt_mode: mode }));
    mkdirSync(join(dir, "bin"));
    const log = join(dir, "calls.log");
    const stubs = {
      ynm: `#!/bin/sh\necho "ynm $*" >> "${log}"\nexit 0\n`,
      bd: `#!/bin/sh
echo "bd $*" >> "${log}"
case "$1" in
  dolt|sync)
    if grep -q proxied-server .beads/metadata.json 2>/dev/null; then
      echo "Error: $1 is not supported in proxied-server mode" >&2; exit 1
    fi
    if [ "$1" = dolt ]; then echo '[{"name":"origin"}]'; fi ;;
esac
exit 0
`,
    };
    for (const [name, body] of Object.entries(stubs)) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    spawnSync("git", ["init", "-q"], { cwd: dir });
    spawnSync("git", ["remote", "add", "origin", "https://example.invalid/x.git"], { cwd: dir });
    const r = spawnSync("bash", [join(dir, "scripts", "sync.sh"), "--seat", "hynde", ...args], {
      cwd: dir,
      encoding: "utf8",
      env: { ...process.env, PATH: `${join(dir, "bin")}:${process.env.PATH}` },
    });
    const calls = existsSync(log) ? readFileSync(log, "utf8") : "";
    return { r, calls, out: r.stdout ? JSON.parse(r.stdout) : null };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test("start, ynm memory: the work sync is skipped with no bd call, and memory still syncs", () => {
  const { r, calls, out } = run([]);
  assert.equal(r.status, 0, r.stderr);
  assert.doesNotMatch(calls, /^bd (sync|dolt)/m);
  assert.match(calls, /ynm sync/);
  assert.equal(out.work, "skipped");
  assert.equal(out.remote, "server");
  assert.equal(out.why, undefined);
});

test("end, ynm memory: the work graph is not synced and not reported failed or timed out", () => {
  const { r, calls, out } = run(["--end"]);
  assert.equal(r.status, 0, r.stderr);
  assert.doesNotMatch(calls, /^bd (sync|dolt)/m);
  assert.match(calls, /ynm sync/);
  assert.equal(out.push.memory, "pushed");
  assert.notEqual(out.push.work, "failed");
  assert.notEqual(out.push.work, "timeout");
  assert.equal(out.errors?.work, undefined);
});

test("start and end, Beads memory: one database, neither synced nor reported failed", () => {
  for (const args of [[], ["--end"]]) {
    const { r, calls, out } = run(args, { backend: "beads" });
    assert.equal(r.status, 0, r.stderr);
    assert.doesNotMatch(calls, /^bd (sync|dolt)/m);
    const res = args.length ? out.push : out;
    for (const v of [res.memory, res.work]) {
      assert.notEqual(v, "failed");
      assert.notEqual(v, "timeout");
    }
    assert.equal(out.errors, undefined);
  }
});

test("embedded mode is unchanged: a start checks the remote and syncs the work graph", () => {
  const { r, calls, out } = run([], { mode: "embedded" });
  assert.equal(r.status, 0, r.stderr);
  assert.match(calls, /^bd dolt remote list/m);
  assert.match(calls, /^bd sync/m);
  assert.equal(out.work, "synced");
});
