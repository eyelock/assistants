// A wake that finds bd busy for a moment (another seat's write, seats woken together) tries again
// inside its limits instead of giving up on the first fast failure, and a sync that still fails says
// why. Runs the real wake.sh in a throwaway Wheelhouse with a bd stand-in that fails fast ("busy")
// the first FAILS times each distinct call is made, then answers.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const wakeDir = join(plugin, "skills", "wake", "scripts");
const libSrc = join(plugin, "skills", "work-graph", "scripts", "wheelhouse-lib.sh");
const memorySrc = join(plugin, "skills", "work-graph", "scripts", "memory.sh");

// fails: how many times each distinct bd call fails fast before it answers; syncFails: bd sync never answers.
function run(args, { fails = 0, syncFails = false, ynmSyncFails = false } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-wake-retry-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  try {
    mkdirSync(join(dir, "scripts"));
    for (const f of ["wake.sh", "sync.sh", "session.sh", "render-wake.jq", "limit-wake.jq"])
      writeFileSync(join(dir, "scripts", f), readFileSync(join(wakeDir, f)));
    writeFileSync(join(dir, "scripts", "memory.sh"), readFileSync(memorySrc));
    writeFileSync(join(dir, "scripts", "wheelhouse-lib.sh"), readFileSync(libSrc));
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify({
        seats: [
          { name: "Tess", group: "workers", command: "tess", harness: ".", mandate: "Build." },
        ],
        humans: [],
      }),
    );
    mkdirSync(join(dir, "bin"));
    mkdirSync(join(dir, "counts"));
    const stubs = {
      bd: `#!/bin/bash
key=$(printf '%s' "$*" | cksum | cut -d' ' -f1)
f="${dir}/counts/$key"
n=$(cat "$f" 2>/dev/null || echo 0)
echo $((n + 1)) > "$f"
case "$*" in *"sync"*) [ "$SYNC_FAILS" = 1 ] && { echo "Error: bd sync: database is locked" >&2; exit 1; } ;; esac
if [ "$n" -lt "$FAILS" ]; then echo "Error: database is busy" >&2; exit 1; fi
case "$*" in
  *"dolt remote"*) echo '[{"name":"origin"}]' ;;
  *"session:"*) echo '[]' ;;
  *"ready --limit 0"*) echo '[{"title":"Spare","priority":1,"issue_type":"task"}]' ;;
  *"--status in_progress"*) echo '[{"title":"Mine","notes":"","status":"in_progress"}]' ;;
  *) echo '[]' ;;
esac
`,
      ynm: `#!/bin/sh
case "$*" in *sync*) [ "$YNM_SYNC_FAILS" = 1 ] && { echo "fatal: could not read Username (no terminal)" >&2; exit 1; } ;; esac
echo '[]'
`,
      gh: "#!/bin/sh\nexit 1\n",
    };
    for (const [name, body] of Object.entries(stubs)) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    spawnSync("git", ["init", "-q"], { cwd: dir });
    if (ynmSyncFails)
      spawnSync("git", ["remote", "add", "origin", "https://example.invalid/x.git"], { cwd: dir });
    return spawnSync("bash", [join(dir, "scripts", "wake.sh"), ...args], {
      cwd: dir,
      encoding: "utf8",
      timeout: 50000,
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        FAILS: String(fails),
        SYNC_FAILS: syncFails ? "1" : "0",
        YNM_SYNC_FAILS: ynmSyncFails ? "1" : "0",
        WAKE_BD_SECS: "10",
        WAKE_SYNC_SECS: "10",
        WAKE_YNM_SECS: "2",
        WL_RETRY_PAUSE: "0",
      },
    });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test("a bd busy for two tries each call: the wake still reads the work graph", () => {
  const r = run(["tess", "--sync"], { fails: 2 });
  assert.equal(r.status, 0, r.stderr);
  const j = JSON.parse(r.stdout);
  assert.equal(j.workRead, true);
  assert.deepEqual(j.inProgress, ["Mine"]);
  assert.deepEqual(j.unassignedReady, ["Spare"]);
  assert.equal(j.sync.work, "synced");
});

test("a bd busy past every try: the work graph couldn't be read, as before", () => {
  const r = run(["tess"], { fails: 99 });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(JSON.parse(r.stdout).workRead, false);
});

test("a bd sync that still fails says why in the block", () => {
  const r = run(["tess", "--format", "text", "--sync"], { syncFails: true });
  assert.match(
    r.stdout,
    /Not synced:\*\* the work graph \(bd sync\) failed \(bd sync exit 1: Error: bd sync: database is locked\)/,
  );
});

test("a ynm sync that fails says why, and an empty local memory is not a first session", () => {
  const r = run(["tess", "--format", "text"], { ynmSyncFails: true });
  assert.equal(r.status, 0, r.stderr);
  assert.match(
    r.stdout,
    /Not synced:\*\* memory \(ynm sync\) failed \(ynm sync exit 1: fatal: could not read Username \(no terminal\)\)\. Sync failed, showing local state/,
  );
  assert.match(r.stdout, /Memory sync failed, showing local state/);
  assert.doesNotMatch(r.stdout, /This is your first session/);
});
