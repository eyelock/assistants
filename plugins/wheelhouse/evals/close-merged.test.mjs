// close-merged.sh (skills/patrol/scripts) closes the beads whose pull request has merged, with the merge
// commit in the reason, and the patrol runs it: against a fixture work graph (a bd stub that keeps its
// state in a JSON file and refuses a close as the real bd does: a bead held by another actor, a bead
// blocked by an open one) and a stub gh, with no ynh on the PATH.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const patrolDir = join(plugin, "skills", "patrol", "scripts");
const R = "example/widget";
const pr = (n) => `https://github.com/${R}/pull/${n}`;
const SHA = "0123456789abcdef0123456789abcdef01234567";
const MERGED = { state: "MERGED", mergedAt: "2026-12-11T09:00:00Z", mergeCommit: { oid: SHA } };

const bdStub = `#!/bin/sh
# A bd that keeps $BD_STATE: {open, in_progress, closed, blocked: [ids], refuse: [ids], log: []}
S="$BD_STATE"; cmd="$1"; shift
upd() { jq -c "$@" "$S" > "$S.new" && mv "$S.new" "$S"; }
flag() { f="$1"; shift; while [ $# -gt 0 ]; do [ "$1" = "$f" ] && { echo "$2"; return; }; shift; done; }
case "$cmd" in
  list) case "$*" in *"--label ask"*) echo '[]'; exit 0 ;; esac
    [ -z "$BD_FAIL" ] || { echo "bd is busy" >&2; exit 1; }; jq -c --arg s "$(flag --status "$@")" '.[$s] // []' "$S" ;;
  blocked) jq -c '[.blocked[] | {id: .}]' "$S" ;;
  unclaim)
    id="$1"; h="$(flag --if-assignee "$@")"; a="$(flag --actor "$@")"
    [ "$h" = "$a" ] || { echo "only the assignee can release" >&2; exit 1; }
    upd --arg i "$id" '.log += ["unclaim " + $i] | .in_progress |= map(if .id == $i then .assignee = "" else . end)' ;;
  close)
    id="$1"; shift; r="$(flag --reason "$@")"; a="$(flag --actor "$@")"
    holder=$(jq -r --arg i "$id" '[(.open + .in_progress)[] | select(.id == $i) | .assignee][0] // ""' "$S")
    [ -z "$holder" ] || [ "$holder" = "$a" ] || { echo "cannot close $id: assignee is \\"$holder\\", actor is \\"$a\\"; reclaim or use --force to override" >&2; exit 1; }
    jq -e --arg i "$id" '.refuse | index($i)' "$S" >/dev/null && { echo "cannot close $id: refused" >&2; exit 1; }
    upd --arg i "$id" --arg r "$r" --arg a "$a" '.log += ["close " + $i + " as " + $a]
      | .closed += [((.open + .in_progress)[] | select(.id == $i) | .close_reason = $r)]
      | .open |= map(select(.id != $i)) | .in_progress |= map(select(.id != $i))' ;;
  update)
    id="$1"; a="$(flag --actor "$@")"
    upd --arg i "$id" --arg a "$a" '.log += ["claim " + $i + " as " + $a] | .in_progress |= map(if .id == $i then .assignee = $a else . end)' ;;
  *) echo "bd stub: unexpected $cmd $*" >&2; exit 1 ;;
esac
`;

const ghStub = `#!/bin/sh
[ -z "$GH_FAIL" ] || { echo "HTTP 502" >&2; exit 1; }
case "$1 $2" in
  "pr view") jq -c --arg u "$3" '.pulls[$u] // empty' "$GH_STATE" ;;
  "pr list" | "issue list") echo '[]' ;;
  "repo view") echo main ;;
  "run list") echo '[]' ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
`;

function world(graph, pulls) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-close-"));
  const bin = join(dir, "bin");
  mkdirSync(bin);
  for (const t of [
    "bash",
    "jq",
    "grep",
    "sed",
    "awk",
    "head",
    "tr",
    "cat",
    "date",
    "dirname",
    "basename",
    "mkdir",
    "mv",
    "rm",
    "perl",
    "env",
    "sort",
    "git",
    "ln",
  ]) {
    const found = spawnSync("/usr/bin/env", ["bash", "-c", `command -v ${t}`], {
      encoding: "utf8",
    }).stdout.trim();
    if (found) spawnSync("ln", ["-s", found, join(bin, t)]);
  }
  for (const [n, body] of [
    ["bd", bdStub],
    ["gh", ghStub],
  ]) {
    writeFileSync(join(bin, n), body);
    chmodSync(join(bin, n), 0o755);
  }
  const wh = join(dir, "wh");
  mkdirSync(join(wh, ".beads"), { recursive: true });
  writeFileSync(join(wh, "AGENTS.md"), "# a Wheelhouse\n");
  // ask.sh (read by the patrol for overdue asks) wants a roster; the stub bd answers it no asks.
  mkdirSync(join(wh, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(wh, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({
      seats: [{ name: "Ynw", group: "desk", command: "ynw", harness: "." }],
      humans: [],
    }),
  );
  writeFileSync(
    join(dir, "bd.json"),
    JSON.stringify({
      open: [],
      in_progress: [],
      closed: [],
      blocked: [],
      refuse: [],
      log: [],
      ...graph,
    }),
  );
  writeFileSync(join(dir, "gh.json"), JSON.stringify({ pulls }));
  const env = (extra = {}) => ({
    PATH: bin,
    HOME: dir,
    BD_STATE: join(dir, "bd.json"),
    GH_STATE: join(dir, "gh.json"),
    WHEELHOUSE_REPOS: R,
    ...extra,
  });
  return { dir, wh, env, graph: () => JSON.parse(readFileSync(join(dir, "bd.json"), "utf8")) };
}

const bead = (id, n, over = {}) => ({
  id,
  title: `Bead ${id}`,
  status: "in_progress",
  assignee: "ryder",
  labels: [],
  notes: `PR: ${pr(n)}`,
  ...over,
});
const closeMerged = (w, args = [], extra = {}) => {
  const r = spawnSync("bash", [join(patrolDir, "close-merged.sh"), ...args], {
    cwd: w.wh,
    encoding: "utf8",
    env: w.env(extra),
  });
  return { code: r.status, out: r.stdout.trim() ? JSON.parse(r.stdout) : null, err: r.stderr };
};

test("a merged pull request's bead closes with the merge commit in its reason, released from its holder first and never forced", () => {
  const w = world({ in_progress: [bead("a-1", 1)] }, { [pr(1)]: MERGED });
  const r = closeMerged(w);
  assert.equal(r.code, 0);
  assert.deepEqual(r.out, [
    { bead: "a-1", pr: pr(1), result: "closed", sha: SHA, holder: "ryder" },
  ]);
  const g = w.graph();
  assert.equal(g.closed.length, 1);
  assert.equal(
    g.closed[0].close_reason,
    `pull request merged at ${SHA} (${pr(1)}, 2026-12-11T09:00:00Z); the claim of ryder released by the merge`,
  );
  // The whole record of a merge is these two writes: the reason carries the sha, link and time, and no comment follows.
  assert.deepEqual(g.log, ["unclaim a-1", "close a-1 as patrol"]);
});

test("an unheld bead closes with no release, as the actor asked", () => {
  const w = world(
    { open: [bead("a-1", 1, { status: "open", assignee: "" })] },
    { [pr(1)]: MERGED },
  );
  const r = closeMerged(w, ["--actor", "reni"]);
  assert.deepEqual(r.out, [{ bead: "a-1", pr: pr(1), result: "closed", sha: SHA }]);
  assert.deepEqual(w.graph().log, ["close a-1 as reni"]);
});

test("a pull request closed unmerged or still open leaves its bead open", () => {
  const w = world(
    { in_progress: [bead("a-1", 1), bead("a-2", 2)] },
    { [pr(1)]: { state: "CLOSED", mergedAt: null, mergeCommit: null }, [pr(2)]: { state: "OPEN" } },
  );
  const r = closeMerged(w);
  assert.equal(r.code, 0);
  assert.deepEqual(r.out, []);
  assert.deepEqual(w.graph().log, []);
});

test("a review fix, a blocked bead, an inbox bead and a session bead are named and left open, and the claim is kept", () => {
  const w = world(
    {
      in_progress: [
        bead("fix", 1, { external_ref: pr(1) }),
        bead("blk", 2),
        bead("inb", 3, { labels: ["inbox", "inbox:merge"], assignee: "stakker" }),
        bead("ses", 4, { labels: ["session:ryder"] }),
      ],
      blocked: ["blk"],
    },
    { [pr(1)]: MERGED, [pr(2)]: MERGED, [pr(3)]: MERGED, [pr(4)]: MERGED },
  );
  const r = closeMerged(w);
  assert.equal(r.code, 0);
  assert.deepEqual(
    r.out.map((c) => [c.bead, c.result]),
    [
      ["fix", "skipped"],
      ["blk", "skipped"],
      ["inb", "skipped"],
    ],
  );
  assert.deepEqual(w.graph().log, []);
  assert.equal(w.graph().in_progress.length, 4);
});

test("an open bead assigned but not claimed is named and left alone, with no error, so the patrol stays quiet", () => {
  const w = world(
    {
      open: [
        bead("acc", 1, { status: "open", assignee: "may" }),
        bead("free", 2, { status: "open", assignee: "" }),
      ],
    },
    { [pr(1)]: MERGED, [pr(2)]: MERGED },
  );
  const r = closeMerged(w);
  assert.equal(r.code, 0, r.err);
  assert.equal(r.out[0].bead, "acc");
  assert.equal(r.out[0].result, "skipped");
  assert.match(r.out[0].why, /assigned to may but not claimed/);
  assert.deepEqual(r.out[1], { bead: "free", pr: pr(2), result: "closed", sha: SHA });
  assert.deepEqual(w.graph().log, ["close free as patrol"]);
  assert.equal(w.graph().open.length, 1);
});

test("a close bd refuses is an error, the claim is put back, and the other beads still close", () => {
  const w = world(
    { in_progress: [bead("bad", 1), bead("ok", 2, { assignee: "hynde" })], refuse: ["bad"] },
    { [pr(1)]: MERGED, [pr(2)]: MERGED },
  );
  const r = closeMerged(w);
  assert.equal(r.code, 3);
  assert.equal(r.out[0].result, "error");
  assert.match(r.out[0].detail, /bd refused the close/);
  assert.equal(r.out[1].result, "closed");
  const g = w.graph();
  assert.equal(g.in_progress.find((b) => b.id === "bad").assignee, "ryder");
  assert.deepEqual(
    g.closed.map((b) => b.id),
    ["ok"],
  );
});

test("a pull request gh cannot read is an error and its bead is left as it is", () => {
  const w = world({ in_progress: [bead("a-1", 1)] }, { [pr(1)]: MERGED });
  const r = closeMerged(w, [], { GH_FAIL: "1" });
  assert.equal(r.code, 3);
  assert.equal(r.out[0].result, "error");
  assert.deepEqual(w.graph().log, []);
});

test("--dry-run reports what it would close and changes nothing", () => {
  const w = world({ in_progress: [bead("a-1", 1)] }, { [pr(1)]: MERGED });
  const r = closeMerged(w, ["--dry-run"]);
  assert.deepEqual(r.out, [
    { bead: "a-1", pr: pr(1), result: "would-close", sha: SHA, holder: "ryder" },
  ]);
  assert.deepEqual(w.graph().log, []);
});

test("the patrol closes a merged bead after its snapshot run and reports it as bead-closed; --no-close and --dry-run do not", () => {
  const run = (w, args) =>
    spawnSync("bash", [join(patrolDir, "patrol.sh"), "--dir", w.wh, "--no-sensors", ...args], {
      encoding: "utf8",
      env: w.env(),
    });
  const w = world({ in_progress: [bead("a-1", 1)] }, { [pr(1)]: MERGED });
  for (const args of [["--dry-run"], ["--no-close"]]) {
    const r = run(w, args);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    assert.deepEqual(JSON.parse(r.stdout), []);
    assert.deepEqual(w.graph().log, []);
  }
  const r = run(w, []);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(JSON.parse(r.stdout), [
    { kind: "bead-closed", bead: "a-1", pr: pr(1), sha: SHA, holder: "ryder" },
  ]);
  assert.equal(w.graph().closed.length, 1);
});

test("a pull request's CI bead closes when its pull request merges; a default-branch one closes by its PR note", () => {
  const w = world(
    {
      in_progress: [
        bead("ci-pr", 9, { notes: "", external_ref: pr(1), labels: ["source:ci"] }),
        bead("ci-main", 2, { external_ref: "", labels: ["source:ci", "housekeeping"] }),
        bead("ci-open", 9, { notes: "", external_ref: pr(3), labels: ["source:ci"] }),
      ],
    },
    { [pr(1)]: MERGED, [pr(2)]: MERGED, [pr(3)]: { state: "OPEN" } },
  );
  const r = closeMerged(w);
  assert.equal(r.code, 0);
  assert.deepEqual(
    r.out.map((c) => [c.bead, c.pr, c.result]),
    [
      ["ci-pr", pr(1), "closed"],
      ["ci-main", pr(2), "closed"],
    ],
  );
});
