// The patrol prints only what changed. patrol.sh reads each repository's pull requests, issues and
// CI with gh, compares them with the last run's snapshot, and prints the changes as a JSON list:
// [] when nothing changed, so a seat on a timer is woken only when there's news. Each case runs the
// real patrol.sh against a gh stub that answers from a JSON file the test rewrites between runs.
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
import { dirname, join, resolve } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const patrolSh = join(plugin, "skills", "patrol", "scripts", "patrol.sh");

// gh: answers pr list, pr view, issue list, issue view, repo view, run list, api commits and api actions runs from
// $GH_STATE, logs each call to $GH_LOG, and fails for a repository named in $GH_FAIL. Like gh, a
// list filters by --state, sorts newest first (by number, or by updatedAt for sort:updated-desc),
// stops at --limit and returns only the --json fields; view refuses an unknown number.
const ghStub = `#!/bin/sh
printf '%s\\n' "$*" >> "$GH_LOG"
repo=""; prev=""; state=open; limit=30; fields=""; search=""
for a in "$@"; do
  [ "$prev" = -R ] && repo="$a"
  [ "$prev" = --state ] && state="$a"
  [ "$prev" = --limit ] && limit="$a"
  [ "$prev" = --json ] && fields="$a"
  [ "$prev" = --search ] && search="$a"
  prev="$a"
done
[ "$1 $2" = "repo view" ] && repo="$3"
if [ -n "$repo" ] && [ "$repo" = "$GH_FAIL" ]; then echo "HTTP 502: Bad Gateway" >&2; exit 1; fi
case "$1 $2" in
  "pr list" | "issue list")
    key=prs; [ "$1" = issue ] && key=issues
    jq -c --arg r "$repo" --arg k "$key" --arg s "$state" --arg q "$search" --argjson n "$limit" --arg f "$fields" '
      ($f | split(",")) as $f | .repos[$r][$k] // []
      | map(select($s == "all" or ($s == "open") == (.state == "OPEN")))
      | sort_by(if $q == "sort:updated-desc" then .updatedAt // "" else .number end) | reverse | .[:$n]
      | map(with_entries(select(.key as $key | $f | index($key))))' "$GH_STATE" ;;
  "pr view" | "issue view")
    key=prs; [ "$1" = issue ] && key=issues
    jq -ce --arg r "$repo" --arg k "$key" --argjson n "$3" '.repos[$r][$k][] | select(.number == $n)' "$GH_STATE" ||
      { echo "GraphQL: Could not resolve to a number $3" >&2; exit 1; } ;;
  "repo view") jq -r --arg r "$repo" '.repos[$r].branch // "main"' "$GH_STATE" ;;
  "run list") jq -c --arg r "$repo" '.repos[$r].runs // []' "$GH_STATE" ;;
  api*)
    oid=\${2##*/}
    if [ "$4" = .event ]; then
      jq -r --arg o "$oid" '.events[$o] // "pull_request"' "$GH_STATE"
    elif [ "$4" = .commit.committer.date ]; then
      jq -r --arg o "$oid" '[.repos[].prs[] | (.commits // [])[] | select(.oid == $o) | .committedDate][0] // ""' "$GH_STATE"
    else jq -r --arg o "$oid" '.parents[$o] // 1' "$GH_STATE"; fi ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
`;

const R = "example/widget";
const pr = (number, over = {}) => ({
  number,
  title: `PR ${number}`,
  url: `https://github.com/${R}/pull/${number}`,
  state: "OPEN",
  isDraft: false,
  baseRefName: "develop",
  mergeStateStatus: "CLEAN",
  mergeCommit: null,
  statusCheckRollup: [{ __typename: "CheckRun", status: "COMPLETED", conclusion: "SUCCESS" }],
  ...over,
});
const issue = (number, over = {}) => ({
  number,
  title: `Issue ${number}`,
  url: `https://github.com/${R}/issues/${number}`,
  state: "OPEN",
  stateReason: null,
  ...over,
});
const red = [{ __typename: "CheckRun", status: "COMPLETED", conclusion: "FAILURE" }];
const run = (conclusion) => [
  {
    workflowName: "CI",
    status: "completed",
    conclusion,
    url: `https://github.com/${R}/actions/runs/1`,
    headSha: "a",
  },
];

function harness() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-patrol-"));
  mkdirSync(join(dir, "bin"));
  writeFileSync(join(dir, "bin", "gh"), ghStub);
  chmodSync(join(dir, "bin", "gh"), 0o755);
  const wh = join(dir, "wh");
  mkdirSync(wh);
  const env = (extra = {}) => ({
    ...process.env,
    PATH: `${join(dir, "bin")}:${process.env.PATH}`,
    GH_STATE: join(dir, "state.json"),
    GH_LOG: join(dir, "gh.log"),
    GH_FAIL: "",
    WHEELHOUSE_REPOS: "",
    ...extra,
  });
  return {
    dir,
    wh,
    set: (state) => writeFileSync(join(dir, "state.json"), JSON.stringify(state)),
    patrol: (args = ["--repo", R], extra = {}) => {
      const out = spawnSync("bash", [patrolSh, ...args], {
        cwd: wh,
        encoding: "utf8",
        env: env(extra),
      });
      let json = null;
      try {
        json = JSON.parse(out.stdout);
      } catch {}
      return { ...out, json };
    },
    log: () => (existsSync(join(dir, "gh.log")) ? readFileSync(join(dir, "gh.log"), "utf8") : ""),
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

const before = {
  repos: {
    [R]: {
      branch: "develop",
      prs: [
        pr(1),
        pr(2),
        pr(3),
        pr(4, { isDraft: true }),
        pr(5),
        pr(6),
        pr(7),
        pr(8, { statusCheckRollup: red }),
        pr(9, { state: "CLOSED" }),
        pr(10),
      ],
      issues: [issue(20), issue(21), issue(22, { state: "CLOSED", stateReason: "COMPLETED" })],
      runs: run("success"),
    },
  },
};

const after = {
  repos: {
    [R]: {
      branch: "develop",
      prs: [
        pr(1, { state: "MERGED", mergeCommit: { oid: "m1" } }),
        pr(2, { state: "MERGED", mergeCommit: { oid: "s2" } }),
        pr(3, { state: "CLOSED" }),
        pr(4),
        pr(5, { isDraft: true }),
        pr(6, { baseRefName: "main" }),
        pr(7, { mergeStateStatus: "DIRTY", statusCheckRollup: red }),
        pr(8),
        pr(9),
        pr(10),
        pr(11),
      ],
      issues: [
        issue(20, { state: "CLOSED", stateReason: "NOT_PLANNED" }),
        issue(21),
        issue(22),
        issue(23),
      ],
      runs: run("failure"),
    },
  },
  parents: { m1: 2, s2: 1 },
};

test("first run: saves the snapshot, ignored by git, and prints []", () => {
  const h = harness();
  try {
    h.set(before);
    const first = h.patrol();
    assert.equal(first.status, 0, first.stderr);
    assert.deepEqual(first.json, []);
    assert.match(first.stderr, /first run/);
    assert.ok(existsSync(join(h.wh, ".wheelhouse", "patrol.json")));
    assert.equal(readFileSync(join(h.wh, ".wheelhouse", ".gitignore"), "utf8"), "*\n");
  } finally {
    h.done();
  }
});

test("a relative script path with --dir elsewhere still finds its .jq files", () => {
  const h = harness();
  try {
    h.set(before);
    const out = spawnSync("bash", ["scripts/patrol.sh", "--dir", h.wh, "--repo", R], {
      cwd: join(plugin, "skills", "patrol"),
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(h.dir, "bin")}:${process.env.PATH}`,
        GH_STATE: join(h.dir, "state.json"),
        GH_LOG: join(h.dir, "gh.log"),
        GH_FAIL: "",
        WHEELHOUSE_REPOS: "",
      },
    });
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(JSON.parse(out.stdout), []);
    assert.ok(existsSync(join(h.wh, ".wheelhouse", "patrol.json")));
  } finally {
    h.done();
  }
});

test("nothing changed: [] and exit 0", () => {
  const h = harness();
  try {
    h.set(before);
    h.patrol();
    const again = h.patrol();
    assert.equal(again.status, 0, again.stderr);
    assert.deepEqual(again.json, []);
    assert.equal(again.stderr, "");
  } finally {
    h.done();
  }
});

test("every change kind, each once, with how each pull request was merged", () => {
  const h = harness();
  try {
    h.set(before);
    h.patrol();
    h.set(after);
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    const got = Object.fromEntries(out.json.map((c) => [`${c.kind} ${c.number ?? c.branch}`, c]));
    assert.deepEqual(Object.keys(got).sort(), [
      "ci-red develop",
      "issue-closed 20",
      "issue-opened 23",
      "issue-reopened 22",
      "pr-ci-green 8",
      "pr-ci-red 7",
      "pr-closed 3",
      "pr-dirty 7",
      "pr-draft 5",
      "pr-merged 1",
      "pr-merged 2",
      "pr-opened 11",
      "pr-ready 4",
      "pr-reopened 9",
      "pr-retargeted 6",
    ]);
    assert.equal(got["pr-merged 1"].method, "merge");
    assert.equal(got["pr-merged 2"].method, "squash");
    assert.equal(got["pr-merged 1"].mergeCommit, undefined);
    assert.deepEqual([got["pr-retargeted 6"].from, got["pr-retargeted 6"].to], ["develop", "main"]);
    assert.equal(got["issue-closed 20"].reason, "NOT_PLANNED");
    assert.equal(got["pr-opened 11"].url, `https://github.com/${R}/pull/11`);
    assert.equal(got["ci-red develop"].repo, R);

    // The snapshot moved on: the same state again is no news, and CI green again is.
    assert.deepEqual(h.patrol().json, []);
    h.set({ ...after, repos: { [R]: { ...after.repos[R], runs: run("success") } } });
    assert.deepEqual(
      h.patrol().json.map((c) => c.kind),
      ["ci-green"],
    );
  } finally {
    h.done();
  }
});

test("--dry-run prints the changes but leaves the snapshot, so the next run sees them too", () => {
  const h = harness();
  try {
    h.set(before);
    h.patrol();
    h.set(after);
    const peek = h.patrol(["--repo", R, "--dry-run"]);
    assert.equal(peek.status, 0, peek.stderr);
    assert.equal(peek.json.length, 15);
    assert.equal(h.patrol().json.length, 15);
    assert.deepEqual(h.patrol(["--repo", R, "--dry-run"]).json, []);
  } finally {
    h.done();
  }
});

test("a repository gh can't read: an error, exit 3, and its changes are kept for the next run", () => {
  const h = harness();
  try {
    h.set(before);
    h.patrol();
    h.set(after);
    const down = h.patrol(["--repo", R], { GH_FAIL: R });
    assert.equal(down.status, 3);
    assert.deepEqual(down.json, [
      { kind: "error", repo: R, detail: "gh pr list: HTTP 502: Bad Gateway" },
    ]);
    const back = h.patrol();
    assert.equal(back.status, 0, back.stderr);
    assert.equal(
      back.json.length,
      15,
      "what happened while gh was down is reported once it's back",
    );
  } finally {
    h.done();
  }
});

test("--snapshot keeps the snapshot where it's told, and a new repository starts as a baseline", () => {
  const h = harness();
  try {
    const snap = join(h.dir, "seat-scratch", "patrol.json");
    mkdirSync(dirname(snap));
    h.set(before);
    h.patrol(["--repo", R, "--snapshot", snap]);
    assert.ok(existsSync(snap));
    assert.ok(!existsSync(join(h.wh, ".wheelhouse")));
    h.set({ repos: { ...before.repos, "example/gadget": { prs: [pr(1)], issues: [], runs: [] } } });
    const out = h.patrol(["--repo", R, "--repo", "example/gadget", "--snapshot", snap]);
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(out.json, [], "a repository the last run never saw reports nothing");
    assert.deepEqual(Object.keys(JSON.parse(readFileSync(snap, "utf8")).repos).sort(), [
      "example/gadget",
      R,
    ]);
  } finally {
    h.done();
  }
});

test("--snapshot under .wheelhouse/ still makes the folder ignore itself", () => {
  const h = harness();
  try {
    h.set(before);
    for (const name of [
      ".wheelhouse/reni-patrol.json",
      join(h.wh, ".wheelhouse", "abs-patrol.json"),
      ".wheelhouse/sub/nested.json",
    ]) {
      rmSync(join(h.wh, ".wheelhouse"), { recursive: true, force: true });
      mkdirSync(dirname(resolve(h.wh, name)), { recursive: true });
      const out = h.patrol(["--repo", R, "--snapshot", name]);
      assert.equal(out.status, 0, out.stderr);
      assert.ok(existsSync(resolve(h.wh, name)));
      assert.equal(readFileSync(join(h.wh, ".wheelhouse", ".gitignore"), "utf8"), "*\n", name);
    }
  } finally {
    h.done();
  }
});

test("without --repo, the repositories are the Wheelhouse's own and those under What it reaches", () => {
  const h = harness();
  try {
    const git = (cwd, ...args) => spawnSync("git", args, { cwd, encoding: "utf8" });
    git(h.wh, "init", "-q");
    git(h.wh, "remote", "add", "origin", "git@github.com:example/hq.git");
    for (const [name, url] of [
      ["api", "https://github.com/example/api.git"],
      ["docs", "https://github.com/example/docs"],
    ]) {
      mkdirSync(join(h.dir, name));
      git(join(h.dir, name), "init", "-q");
      git(join(h.dir, name), "remote", "add", "origin", url);
    }
    writeFileSync(
      join(h.wh, "AGENTS.md"),
      "# hq\n\n## What it reaches\n\nRepositories: `api`: `../api`, `docs`: `../docs`.\n\n## Rules\n\n`../elsewhere`\n",
    );
    h.set({ repos: {} });
    const out = h.patrol([]);
    assert.equal(out.status, 0, out.stderr);
    const read = [...h.log().matchAll(/^pr list -R (\S+)/gm)].map((m) => m[1]);
    assert.deepEqual([...new Set(read)], ["example/hq", "example/api", "example/docs"]);
  } finally {
    h.done();
  }
});

const world = (prs, issues = []) => ({
  repos: { [R]: { branch: "develop", prs, issues, runs: run("success") } },
});
const kinds = (out) => out.json.map((c) => `${c.kind} ${c.number}`);
const merged = (n, over = {}) =>
  pr(n, { state: "MERGED", closedAt: new Date().toISOString(), ...over });
const closedIssue = (n, over = {}) =>
  issue(n, {
    state: "CLOSED",
    stateReason: "COMPLETED",
    closedAt: new Date().toISOString(),
    ...over,
  });
const numbers = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => from + i);

test("open pull requests and issues older than the newest 30 are read, and their changes reported", () => {
  const h = harness();
  try {
    const prs = numbers(1, 45).map((n) => pr(n));
    const issues = numbers(101, 145).map((n) => issue(n));
    h.set(world(prs, issues));
    h.patrol();
    const snap = JSON.parse(readFileSync(join(h.wh, ".wheelhouse", "patrol.json"), "utf8"));
    assert.equal(Object.keys(snap.repos[R].prs).length, 45);
    assert.equal(Object.keys(snap.repos[R].issues).length, 45);
    h.set(world([merged(1), ...prs.slice(1)], [closedIssue(101), ...issues.slice(1)]));
    assert.deepEqual(kinds(h.patrol()), ["pr-merged 1", "issue-closed 101"]);
  } finally {
    h.done();
  }
});

test("more closings than --limit between patrols are all reported, and a deleted item is dropped", () => {
  const h = harness();
  try {
    h.set(world([pr(1), pr(2), pr(3)], [issue(20), issue(21)]));
    h.patrol();
    h.set(world([merged(1), merged(2), merged(3)], [closedIssue(20)]));
    const out = h.patrol(["--repo", R, "--limit", "1"]);
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(kinds(out), ["pr-merged 1", "pr-merged 2", "pr-merged 3", "issue-closed 20"]);
    assert.match(h.log(), /^pr view 1 /m);
  } finally {
    h.done();
  }
});

test("an item closed long ago that comes back into the recently updated window is not news", () => {
  const h = harness();
  try {
    const longAgo = "2020-01-01T00:00:00Z";
    h.set(world([pr(1)]));
    h.patrol();
    h.set(
      world(
        [pr(1), merged(2, { closedAt: longAgo, updatedAt: new Date().toISOString() })],
        [closedIssue(20, { closedAt: longAgo })],
      ),
    );
    assert.deepEqual(h.patrol().json, []);
  } finally {
    h.done();
  }
});

test("the first patrol after a 30-item snapshot reports only what was opened since it", () => {
  const h = harness();
  try {
    const longAgo = "2020-01-01T00:00:00Z";
    h.set(world([pr(9)]));
    h.patrol();
    const file = join(h.wh, ".wheelhouse", "patrol.json");
    const snap = JSON.parse(readFileSync(file, "utf8"));
    delete snap.repos[R].read;
    writeFileSync(file, JSON.stringify(snap));
    h.set(
      world(
        [pr(1, { createdAt: longAgo }), pr(9), pr(10, { createdAt: new Date().toISOString() })],
        [issue(20, { createdAt: longAgo })],
      ),
    );
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(kinds(out), ["pr-opened 10"]);
    assert.deepEqual(h.patrol().json, []);
  } finally {
    h.done();
  }
});

test("bad arguments are refused", () => {
  const h = harness();
  try {
    assert.equal(h.patrol(["--repo", "not a repo"]).status, 1);
    assert.equal(h.patrol(["--repo", R, "--limit", "0"]).status, 1);
    assert.equal(h.patrol(["--bogus"]).status, 1);
  } finally {
    h.done();
  }
});

test("a green draft with commits no review has seen is stalled, once, after --stale-after minutes", () => {
  const h = harness();
  try {
    const ago = (min) => new Date(Date.now() - min * 60000).toISOString();
    const commit = (min) => [{ oid: `c${min}`, committedDate: ago(min) }];
    const draft = (n, over = {}) =>
      pr(n, { isDraft: true, headRefOid: over.commits?.[0].oid, ...over });
    const state = (prs) => ({
      repos: { [R]: { branch: "develop", prs, issues: [], runs: run("success") } },
    });
    const start = [
      draft(1, { commits: commit(5) }),
      draft(2),
      draft(3),
      draft(4),
      draft(5),
      draft(6),
      pr(7),
    ];
    h.set(state(start));
    h.patrol();
    h.set(
      state([
        draft(1, { commits: commit(5) }), // pushed 5 minutes ago: too recent
        draft(2, { commits: commit(60) }), // no review at all
        draft(3, { commits: commit(60), reviews: [{ submittedAt: ago(90) }] }), // reviewed before the push
        draft(4, { commits: commit(60), reviews: [{ submittedAt: ago(30) }] }), // reviewed after the push
        draft(5, { commits: commit(60), statusCheckRollup: red }), // CI red: the red report covers it
        draft(6, { commits: commit(60) }),
        pr(7, { commits: commit(60) }), // not a draft
      ]),
    );
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(
      out.json.filter((c) => c.kind === "pr-stalled").map((c) => c.number),
      [2, 3, 6],
    );
    assert.deepEqual(
      out.json.map((c) => c.kind).filter((k) => k === "pr-ci-red"),
      ["pr-ci-red"],
    );
    assert.deepEqual(
      h.patrol().json.filter((c) => c.kind === "pr-stalled"),
      [],
      "reported once",
    );
  } finally {
    h.done();
  }
});

// Overdue asks: patrol.sh reads the open asks through ask.sh show --all (the real one, with a stand-in
// bd that answers from $BD_ASKS) and reports each ask once, as an ask-overdue change, when its age passes
// the threshold. ASK_NOW pins the clock, so ages are exact.
const NOW = 1_800_000_000;
const iso = (secsAgo) => new Date((NOW - secsAgo) * 1000).toISOString();
const ask = (id, secsAgo, kind = "question", over = {}) => ({
  id,
  title: `Ask ${id}`,
  status: "open",
  assignee: "marr",
  created_by: "albarn",
  labels: ["ask", `ask:${kind}`],
  created_at: iso(secsAgo),
  priority: 2,
  ...over,
});
const H = 3600;
const bdStub = `#!/bin/sh
case "$*" in
  *"list --label ask"*) [ -n "$BD_FAIL" ] && { echo "dolt is down" >&2; exit 1; }; cat "$BD_ASKS" ;;
  *"dep list"*) echo '[]' ;;
  *) echo '[]' ;;
esac
`;

function askHarness() {
  const h = harness();
  writeFileSync(join(h.dir, "bin", "bd"), bdStub);
  chmodSync(join(h.dir, "bin", "bd"), 0o755);
  mkdirSync(join(h.wh, ".beads"));
  mkdirSync(join(h.wh, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(h.wh, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({
      seats: [
        { name: "Ynw", group: "desk", command: "ynw", harness: "." },
        { name: "Marr", group: "workers", command: "marr", harness: "." },
      ],
      humans: [],
    }),
  );
  h.set({ repos: { [R]: { branch: "develop", prs: [pr(1)], issues: [], runs: run("success") } } });
  const asks = join(h.dir, "asks.json");
  const setAsks = (list) => writeFileSync(asks, JSON.stringify(list));
  const patrol = (args = ["--repo", R], extra = {}) =>
    h.patrol(args, { ASK_NOW: String(NOW), BD_ASKS: asks, BD_FAIL: "", ...extra });
  return { ...h, setAsks, patrol };
}

test("the ask check does not depend on ynm: a ynm that fails is never asked, and an overdue ask is still reported", () => {
  const h = askHarness();
  try {
    const calls = join(h.dir, "ynm-calls");
    writeFileSync(join(h.dir, "bin", "ynm"), `#!/bin/sh\necho "$*" >> "${calls}"\nexit 1\n`);
    chmodSync(join(h.dir, "bin", "ynm"), 0o755);
    h.setAsks([ask("x-1", 20 * H)]);
    h.patrol();
    h.setAsks([ask("x-1", 25 * H)]);
    const crossed = h.patrol();
    assert.equal(crossed.status, 0, crossed.stderr);
    assert.equal(crossed.json.length, 1);
    assert.equal(crossed.json[0].kind, "ask-overdue");
    assert.equal(existsSync(calls), false, "the patrol's ask read never called ynm");
  } finally {
    h.done();
  }
});

test("an ask crossing the threshold is reported once, not again on the next patrol", () => {
  const h = askHarness();
  try {
    h.setAsks([ask("x-1", 20 * H)]);
    assert.deepEqual(h.patrol().json, [], "the first run is a baseline");
    assert.deepEqual(h.patrol().json, [], "20h old: under the 24h default");
    h.setAsks([ask("x-1", 25 * H)]);
    const crossed = h.patrol();
    assert.equal(crossed.status, 0, crossed.stderr);
    assert.equal(crossed.json.length, 1);
    assert.deepEqual(
      {
        kind: crossed.json[0].kind,
        id: crossed.json[0].id,
        ask: crossed.json[0].ask,
        askedBy: crossed.json[0].askedBy,
        assignee: crossed.json[0].assignee,
        age: crossed.json[0].age,
      },
      {
        kind: "ask-overdue",
        id: "x-1",
        ask: "question",
        askedBy: "albarn",
        assignee: "marr",
        age: "25h",
      },
    );
    assert.deepEqual(h.patrol().json, [], "reported once: not again while it stays open");
    h.setAsks([ask("x-1", 30 * H), ask("x-2", 26 * H, "request")]);
    assert.deepEqual(
      h.patrol().json.map((c) => c.id),
      ["x-2"],
      "a second ask is reported on its own, the first stays quiet",
    );
  } finally {
    h.done();
  }
});

test("an ask:report is never overdue", () => {
  const h = askHarness();
  try {
    h.setAsks([]);
    h.patrol();
    h.setAsks([ask("x-r", 90 * H, "report"), ask("x-q", 90 * H)]);
    assert.deepEqual(
      h.patrol().json.map((c) => c.id),
      ["x-q"],
    );
  } finally {
    h.done();
  }
});

test("the threshold is set by the environment, and by --ask-overdue-after", () => {
  const h = askHarness();
  try {
    h.setAsks([ask("x-1", 2 * H)]);
    h.patrol();
    assert.deepEqual(h.patrol().json, [], "2h is under the 24h default");
    const env = h.patrol(["--repo", R, "--dry-run"], { WHEELHOUSE_ASK_OVERDUE_AFTER: "1h" });
    assert.deepEqual(
      env.json.map((c) => c.id),
      ["x-1"],
      "1h from the environment",
    );
    const flag = h.patrol(["--repo", R, "--dry-run", "--ask-overdue-after", "90m"], {
      WHEELHOUSE_ASK_OVERDUE_AFTER: "10d",
    });
    assert.deepEqual(
      flag.json.map((c) => c.id),
      ["x-1"],
      "the flag beats the environment",
    );
    const bad = h.patrol(["--repo", R, "--ask-overdue-after", "soon"]);
    assert.equal(bad.status, 1);
  } finally {
    h.done();
  }
});

test("ask.sh failing is an error, the last asks are kept, and the ask is reported once when it reads again", () => {
  const h = askHarness();
  try {
    h.setAsks([ask("x-1", 20 * H)]);
    h.patrol();
    h.setAsks([ask("x-1", 25 * H)]);
    const failed = h.patrol(["--repo", R], { BD_FAIL: "1" });
    assert.equal(failed.status, 3);
    assert.equal(failed.json.length, 1);
    assert.equal(failed.json[0].kind, "error");
    assert.equal(failed.json[0].source, "asks");
    assert.match(failed.json[0].detail, /dolt is down/);
    assert.deepEqual(
      h.patrol().json.map((c) => c.id),
      ["x-1"],
      "reported once it reads again, not lost",
    );
    assert.deepEqual(h.patrol().json, []);
  } finally {
    h.done();
  }
});

test("a Wheelhouse with no work graph reads no asks and patrols as before", () => {
  const h = harness();
  try {
    h.set({
      repos: { [R]: { branch: "develop", prs: [pr(1)], issues: [], runs: run("success") } },
    });
    h.patrol();
    const again = h.patrol();
    assert.equal(again.status, 0, again.stderr);
    assert.deepEqual(again.json, []);
  } finally {
    h.done();
  }
});

// One result of the job "Check" of the workflow "CI": run is the Actions run it came from.
const result = (run, conclusion, startedAt, over = {}) => ({
  __typename: "CheckRun",
  workflowName: "CI",
  name: "Check",
  status: conclusion ? "COMPLETED" : "QUEUED",
  conclusion,
  startedAt,
  detailsUrl: `https://github.com/${R}/actions/runs/${run}/job/1`,
  ...over,
});
const OLD = "2026-01-01T10:00:00Z";
const NEW = "2026-01-01T11:00:00Z";

// What the patrol reports for a green pull request whose rollup becomes this.
function changesFor(rollup, events = {}) {
  const h = harness();
  try {
    h.set({ repos: { [R]: { prs: [pr(1)] } } });
    h.patrol();
    h.set({ repos: { [R]: { prs: [pr(1, { statusCheckRollup: rollup })] } }, events });
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    return out.json.map((c) => c.kind);
  } finally {
    h.done();
  }
}

test("only the newest result of each check is judged", () => {
  // A superseded run, cancelled or failed, then a pass: still green, in either order.
  for (const old of ["CANCELLED", "FAILURE"]) {
    const rollup = [result(1, old, OLD), result(2, "SUCCESS", NEW)];
    assert.deepEqual(changesFor(rollup), [], old);
    assert.deepEqual(changesFor(rollup.reverse()), [], old);
  }
  // The newest result is the failure.
  assert.deepEqual(changesFor([result(1, "SUCCESS", OLD), result(2, "FAILURE", NEW)]), [
    "pr-ci-red",
  ]);
  // A queued run has no start time yet and is still the newest: pending, not red.
  for (const startedAt of [null, "0001-01-01T00:00:00Z"])
    assert.deepEqual(
      changesFor([result(1, "CANCELLED", OLD), result(2, "", startedAt)]),
      [],
      `${startedAt}`,
    );
  // A newer pass of another job, or of another workflow's job, supersedes nothing.
  for (const other of [{ name: "Lint" }, { workflowName: "Release" }])
    assert.deepEqual(
      changesFor([result(1, "FAILURE", OLD), result(2, "SUCCESS", NEW, other)]),
      ["pr-ci-red"],
      JSON.stringify(other),
    );
  // The same of a status context.
  const status = (state, startedAt, context = "build") => ({
    __typename: "StatusContext",
    context,
    state,
    startedAt,
  });
  assert.deepEqual(changesFor([status("FAILURE", OLD), status("SUCCESS", NEW)]), []);
  assert.deepEqual(changesFor([status("FAILURE", OLD), status("SUCCESS", NEW, "docs")]), [
    "pr-ci-red",
  ]);
});

test("push and pull_request runs of one job are two checks", () => {
  const rollup = [result(1, "FAILURE", OLD), result(2, "SUCCESS", NEW)];
  assert.deepEqual(changesFor(rollup, { 1: "push", 2: "pull_request" }), ["pr-ci-red"]);
});

test("a run's event is asked only where results of one job disagree", () => {
  const h = harness();
  try {
    const rollup = [result(1, "SUCCESS", OLD), result(2, "SUCCESS", NEW)];
    h.set({ repos: { [R]: { prs: [pr(1, { statusCheckRollup: rollup })] } } });
    h.patrol();
    assert.doesNotMatch(h.log(), /actions\/runs/);
  } finally {
    h.done();
  }
});
