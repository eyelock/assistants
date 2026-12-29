// A seat's start costs few bd calls (ynw-m28ww): three reads of the work graph, not four, and no bd sync
// or Dolt-remote check in a worker's wake (the patrol pushes, and the session end syncs). The crew
// still syncs, --sync and WAKE_WORKER_SYNC=1 put it back, and a worker's memory (ynm) still syncs.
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
const wakeDir = join(plugin, "skills", "wake", "scripts");
const libSrc = join(plugin, "skills", "work-graph", "scripts", "wheelhouse-lib.sh");
const memorySrc = join(plugin, "skills", "work-graph", "scripts", "memory.sh");

const list = [
  { id: "c-1", title: "Done one", status: "closed", updated_at: "2026-12-01T00:00:00Z" },
  { id: "c-2", title: "Done two", status: "closed", updated_at: "2026-12-02T00:00:00Z" },
  { id: "w-1", title: "Mine", status: "in_progress", updated_at: "2026-12-03T00:00:00Z" },
];
const ready = [
  { id: "a-1", title: "Assigned to tess", assignee: "tess", priority: 1, issue_type: "task" },
  { id: "o-1", title: "Someone elses", assignee: "other", priority: 1, issue_type: "task" },
  { id: "u-1", title: "Spare", priority: 2, issue_type: "task" },
  { id: "u-2", title: "Spare epic", priority: 0, issue_type: "epic" },
];

function run(args, { group = "workers", env = {}, list: beads = list, worktrees = null } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-wake-light-"));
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
        seats: [{ name: "Tess", group, command: "tess", harness: ".", mandate: "Build." }],
        humans: [],
      }),
    );
    if (worktrees) writeFileSync(join(dir, "worktrees.json"), JSON.stringify(worktrees));
    mkdirSync(join(dir, "bin"));
    const log = join(dir, "calls.log");
    const stubs = {
      bd: `#!/bin/bash
echo "bd $*" >> "${log}"
case "$*" in
  *"dolt remote"*) echo '[{"name":"origin"}]' ;;
  *"session:"*) echo '[]' ;;
  *"list --status closed"*) echo '${JSON.stringify(beads.filter((b) => b.status === "closed"))}' ;;
  *"list --status in_progress"*) echo '${JSON.stringify(beads.filter((b) => b.status === "in_progress"))}' ;;
  *"ready --limit 0"*) echo '${JSON.stringify(ready)}' ;;
  *"sync"*) echo synced ;;
  *) echo '[]' ;;
esac
`,
      ynm: `#!/bin/sh\necho "ynm $*" >> "${log}"\necho '[]'\n`,
      gh: "#!/bin/sh\nexit 1\n",
      // The take asks `ynh ps` once; a real one can take seconds on a loaded machine.
      ynh: "#!/bin/sh\necho '{\"sessions\":[]}'\n",
    };
    for (const [name, body] of Object.entries(stubs)) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    spawnSync("git", ["init", "-q"], { cwd: dir });
    spawnSync("git", ["remote", "add", "origin", "https://example.invalid/x.git"], { cwd: dir });
    const r = spawnSync("bash", [join(dir, "scripts", "wake.sh"), ...args], {
      cwd: dir,
      encoding: "utf8",
      timeout: 50000,
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        WAKE_BD_SECS: "10",
        WAKE_SYNC_SECS: "10",
        WAKE_YNM_SECS: "2",
        WL_RETRY_PAUSE: "0",
        ...env,
      },
    });
    const calls = existsSync(log) ? readFileSync(log, "utf8") : "";
    return { r, calls };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const count = (calls, re) => (calls.match(re) ?? []).length;

test("a worker's wake reads the work graph with three bd calls and never syncs it", () => {
  const { r, calls } = run(["tess"]);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(count(calls, /^bd list --status closed /gm), 1);
  assert.equal(count(calls, /^bd list --status in_progress /gm), 1);
  assert.equal(count(calls, /^bd ready --limit 0/gm), 1);
  assert.equal(count(calls, /^bd list --status closed,/gm), 0);
  assert.equal(count(calls, /^bd ready --(assignee|unassigned)/gm), 0);
  assert.equal(count(calls, /^bd sync/gm), 0);
  assert.equal(count(calls, /dolt remote/g), 0);
  const j = JSON.parse(r.stdout);
  assert.equal(j.sync.work, "skipped");
  assert.equal(j.workRead, true);
});

test("the three reads are split by status and by assignee", () => {
  const j = JSON.parse(run(["tess"]).r.stdout);
  assert.deepEqual(j.record, ["Done two", "Done one"]);
  assert.deepEqual(j.inProgress, ["Mine"]);
  assert.deepEqual(j.assigned, ["Assigned to tess"]);
  assert.deepEqual(j.unassignedReady, ["Spare"]);
});

test("every in-progress bead reaches the wake, however many closed beads are newer", () => {
  // A claim does not move updated_at, so an old in-progress bead sits behind any number of newer
  // closings. The closed read is cut at its limit, as bd cuts it; the in-progress read must not be.
  const closed = Array.from({ length: 80 }, (_, i) => ({
    id: `c-${i}`,
    title: `Closed ${i}`,
    status: "closed",
    updated_at: `2026-12-${String(1 + (i % 28)).padStart(2, "0")}T00:00:00Z`,
  }));
  const wip = Array.from({ length: 11 }, (_, i) => ({
    id: `w-${i}`,
    title: `Held ${i}`,
    status: "in_progress",
    updated_at: "2026-11-28T00:00:00Z",
  }));
  const { r, calls } = run(["tess"], { list: [...closed, ...wip] });
  assert.equal(r.status, 0, r.stderr);
  const j = JSON.parse(r.stdout);
  assert.deepEqual([...j.inProgress].sort(), wip.map((b) => b.title).sort());
  const wipCall = calls.split("\n").find((l) => l.startsWith("bd list --status in_progress"));
  assert.match(wipCall, /--limit 0/);
});

test("a worker's memory still syncs", () => {
  const { calls } = run(["tess"]);
  assert.equal(count(calls, /^ynm sync/gm), 1);
});

test("--sync and WAKE_WORKER_SYNC=1 put a worker's work sync back", () => {
  const flag = run(["tess", "--sync"]);
  assert.equal(count(flag.calls, /^bd sync/gm), 1);
  assert.equal(JSON.parse(flag.r.stdout).sync.work, "synced");
  const env = run(["tess"], { env: { WAKE_WORKER_SYNC: "1" } });
  assert.equal(count(env.calls, /^bd sync/gm), 1);
});

test("the crew and the desk still sync at their wake", () => {
  for (const group of ["crew", "desk", "standing"]) {
    const { r, calls } = run(["tess"], { group });
    assert.equal(count(calls, /^bd sync/gm), 1, `${group}: ${r.stderr}`);
  }
});

test("sync.sh --no-work-sync skips the Dolt-remote check and bd sync, and reports work skipped", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-sync-light-"));
  try {
    mkdirSync(join(dir, "bin"));
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify({ seats: [], humans: [] }),
    );
    const log = join(dir, "calls.log");
    for (const name of ["bd", "ynm"]) {
      writeFileSync(
        join(dir, "bin", name),
        `#!/bin/sh\necho "${name} $*" >> "${log}"\necho '[{"name":"origin"}]'\n`,
      );
      chmodSync(join(dir, "bin", name), 0o755);
    }
    spawnSync("git", ["init", "-q"], { cwd: dir });
    spawnSync("git", ["remote", "add", "origin", "https://example.invalid/x.git"], { cwd: dir });
    const r = spawnSync(
      "bash",
      [join(wakeDir, "sync.sh"), "--seat", "tess", "--dir", dir, "--no-work-sync"],
      {
        cwd: dir,
        encoding: "utf8",
        env: { ...process.env, PATH: `${join(dir, "bin")}:${process.env.PATH}` },
      },
    );
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(JSON.parse(r.stdout), { memory: "synced", work: "skipped", remote: "no" });
    const calls = readFileSync(log, "utf8");
    assert.equal(count(calls, /^bd /gm), 0);
    assert.equal(count(calls, /^ynm sync/gm), 1);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("the wake prints the seat's scratch home when worktrees.json has scratch_root", () => {
  const home = "/home/tess-test";
  for (const root of ["~/.scratch-x", "$HOME/.scratch-x", "/abs/root/"]) {
    const w = { scratch_root: root };
    const j = JSON.parse(run(["tess"], { worktrees: w, env: { HOME: home } }).r.stdout);
    const want = root.startsWith("/abs") ? "/abs/root/tess" : `${home}/.scratch-x/tess`;
    assert.equal(j.scratchHome, want);
  }
  const text = run(["tess", "--format", "text"], {
    worktrees: { scratch_root: "~/s" },
    env: { HOME: home },
  }).r.stdout;
  assert.ok(text.includes(`Your scratch home: \`${home}/s/tess\``), text);
});

test("the wake prints no scratch home without a scratch_root", () => {
  for (const worktrees of [null, { layout: "{scratchpad}/{repo}/{branch}" }]) {
    const j = JSON.parse(run(["tess"], { worktrees }).r.stdout);
    assert.equal(j.scratchHome, null);
    const text = run(["tess", "--format", "text"], { worktrees }).r.stdout;
    assert.ok(!text.includes("scratch home"), text);
  }
});
