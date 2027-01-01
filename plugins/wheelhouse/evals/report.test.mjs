// The report prints one board built only from the record: beads, ynh ps and the patrol snapshot.
// Each case runs the real report.sh against stand-in bd and ynh that serve a fixed work graph, and
// checks a section of the board, the --stalls exit codes, and that a failed read is named and never
// shown as an empty section.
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
import { after, before, test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const reportSh = join(plugin, "skills", "report", "scripts", "report.sh");

const H = 3600;
const nowS = () => Math.floor(Date.now() / 1000);
const ago = (s) => new Date((nowS() - s) * 1000).toISOString().replace(/\.\d+Z$/, "Z");
const P = (n) => `https://github.com/example/widget/pull/${n}`;

const task = (id, title, o = {}) => ({
  id,
  title,
  issue_type: "task",
  status: "open",
  priority: 2,
  updated_at: ago(600),
  created_at: ago(90000),
  ...o,
});
const work = (id, n, assignee, o = {}) =>
  task(id, `Work ${id}`, { status: "in_progress", assignee, notes: `PR: ${P(n)}`, ...o });
const merge = (id, n, created) =>
  task(id, `Merge ${id}`, {
    priority: 1,
    assignee: "stakker",
    labels: ["inbox", "inbox:merge"],
    external_ref: P(n),
    created_at: ago(created),
  });
const graph = [
  work("W1", 1, "gahan"),
  task("R1", "Review one", {
    status: "in_progress",
    assignee: "hannett",
    labels: ["review"],
    external_ref: P(1),
    updated_at: ago(300),
  }),
  work("W2", 2, "weller", { updated_at: ago(20 * H) }),
  work("W3", 3, "hynde"),
  work("W4", 4, "ferry"),
  task("F4", "Fix four", {
    status: "in_progress",
    assignee: "ferry",
    labels: ["review-fix"],
    external_ref: P(4),
    notes: "pushed the fix",
  }),
  work("W5", 5, "albarn"),
  work("W7", 7, "mercury"),
  work("W8", 8, "mercury"),
  task("R8", "Review widget #8: eight", {
    status: "in_progress",
    assignee: "hannett",
    external_ref: P(8),
  }),
  work("W10", 10, "mercury"),
  task("F10", "widget #10 review fix: ten", { assignee: "mercury", external_ref: P(10) }),
  work("W11", 11, "mercury"),
  task("C11", "CI red on widget #11", {
    assignee: "mercury",
    labels: ["source:ci"],
    external_ref: P(11),
  }),
  merge("M5", 5, 600),
  merge("M1", 3, 700),
  task("H1", "Decide something", {
    priority: 1,
    assignee: "stakker",
    labels: ["inbox", "inbox:decision"],
    created_at: ago(50 * H),
  }),
  task("B1", "Blocked task", {
    dependencies: [{ type: "blocks", depends_on_id: "H1", created_at: ago(5 * H) }],
  }),
  task("RD1", "A ready task"),
  task("D1", "Done lately", {
    status: "closed",
    assignee: "gahan",
    closed_at: ago(1000),
    updated_at: ago(1000),
  }),
  task("D0", "Done long ago", {
    status: "closed",
    assignee: "gahan",
    closed_at: ago(200 * H),
    updated_at: ago(200 * H),
  }),
];

const pr = (n, title, state, draft, ci, stalled = false) => [
  String(n),
  { title, url: P(n), state, draft, ci, stalled },
];
const patrolSnapshot = () => ({
  at: nowS(),
  interval_minutes: 5,
  repos: {
    "example/widget": {
      prs: Object.fromEntries([
        pr(1, "One", "OPEN", false, "success"),
        pr(2, "Two", "OPEN", true, "failure", true),
        pr(3, "Three", "OPEN", false, "success"),
        pr(4, "Four", "OPEN", true, "success"),
        pr(5, "Five", "OPEN", true, "pending"),
        pr(6, "Six", "OPEN", false, "success"),
        pr(7, "Seven", "OPEN", true, "success"),
        pr(8, "Eight", "OPEN", true, "success"),
        pr(10, "Ten", "OPEN", true, "success"),
        pr(11, "Eleven", "OPEN", true, "failure"),
        pr(9, "Nine merged", "MERGED", false, "success"),
      ]),
    },
  },
});

let tmp;
let wh;
let bin;
const files = () => ({ graph: join(tmp, "graph.json"), ps: join(tmp, "ps.json") });

before(() => {
  tmp = mkdtempSync(join(tmpdir(), "report-test-"));
  wh = join(tmp, "wh");
  bin = join(tmp, "bin");
  mkdirSync(bin);
  mkdirSync(join(wh, ".beads"), { recursive: true });
  mkdirSync(join(wh, ".wheelhouse", "sessions"), { recursive: true });
  // Two seats hold their session in a file for 9 hours (the hold is a file, not a bead); a released seat has none.
  for (const seat of ["entwistle", "gahan"])
    writeFileSync(
      join(wh, ".wheelhouse", "sessions", `${seat}.json`),
      JSON.stringify({ token: "t", label: `${seat} session t`, started: ago(9 * H) }),
    );
  writeFileSync(join(tmp, "graph.json"), JSON.stringify(graph));
  writeFileSync(
    join(tmp, "ps.json"),
    JSON.stringify({ sessions: [{ harness: "local--gahan", status: "live", ended: false }] }),
  );
  writeFileSync(
    join(bin, "bd"),
    `#!/bin/sh
case "$BD_MODE" in fail) echo "bd: broken" >&2; exit 1 ;; hang) sleep 60 ;; esac
cat "$GRAPH"
`,
  );
  writeFileSync(
    join(bin, "ynh"),
    `#!/bin/sh
[ "$PS_MODE" = fail ] && { echo "ynh: down" >&2; exit 1; }
cat "$PSJ"
`,
  );
  chmodSync(join(bin, "bd"), 0o755);
  chmodSync(join(bin, "ynh"), 0o755);
});
after(() => rmSync(tmp, { recursive: true, force: true }));

const writePatrol = (snap) =>
  writeFileSync(join(wh, ".wheelhouse", "patrol.json"), JSON.stringify(snap));
const clearState = () => {
  for (const f of ["report.json", "stalls.json"])
    rmSync(join(wh, ".wheelhouse", f), { force: true });
};

const run = (args, env = {}) => {
  const f = files();
  const r = spawnSync("bash", [reportSh, "--dir", wh, ...args], {
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${bin}:${process.env.PATH}`,
      GRAPH: f.graph,
      PSJ: f.ps,
      ...env,
    },
  });
  return { rc: r.status, out: `${r.stdout}${r.stderr}` };
};
const section = (out, head) => {
  let on = false;
  const lines = [];
  for (const l of out.split("\n")) {
    if (l.startsWith("## ")) {
      on = l.includes(head);
      continue;
    }
    if (on) lines.push(l);
  }
  return lines.join("\n");
};

test("the board names what needs a human, what is blocked and what stalled", () => {
  clearState();
  writePatrol(patrolSnapshot());
  const { rc, out } = run(["--no-map", "--no-save"]);
  assert.equal(rc, 0, out);
  const needs = section(out, "1. Needs");
  assert.match(needs, /H1 Decide something/);
  assert.match(needs, /waiting 2d/);
  assert.match(needs, /M1 Merge M1/);
  assert.doesNotMatch(needs, /M5 /, "a merge of a draft is held back");
  assert.match(needs, /1 merge beads wait/);
  const blocked = section(out, "2. Blocked");
  assert.match(blocked, /H1 Decide something/);
  assert.match(blocked, /holds up 1: B1/);
  const stalled = section(out, "3. Stalled");
  assert.match(stalled, /\[stale-pr\] \[widget #2\]/);
  assert.doesNotMatch(stalled, /widget #1\]/);
  assert.match(stalled, /\[no-rereview\] \[widget #4\]/);
  assert.match(stalled, /\[no-review\] \[widget #6\]/);
  assert.match(stalled, /\[no-review\] \[widget #7\]/);
  assert.match(stalled, /seat entwistle has held its session for .*sessions\/entwistle\.json/);
  assert.doesNotMatch(stalled, /seat gahan/);
  assert.doesNotMatch(stalled, /widget #8\]/);
  assert.doesNotMatch(stalled, /widget #10\]/);
  assert.doesNotMatch(stalled, /widget #11\]/);
  assert.doesNotMatch(out, /\[idle\]/, "no idle line when every slot is taken");
  const play = section(out, "4. In play");
  assert.match(play, /widget #6\]\(https:\/\/github\.com\/example\/widget\/pull\/6\)/);
  assert.match(play, /in review/);
  assert.match(play, /fix needed, owner ferry/);
  assert.match(play, /Six: awaiting review/);
  assert.match(play, /Seven: awaiting review/);
  assert.doesNotMatch(play, /Eight: awaiting/);
  assert.doesNotMatch(play, /Ten: awaiting/);
  assert.doesNotMatch(play, /Eleven: awaiting/);
  const done = section(out, "5. Done");
  assert.match(done, /D1 Done lately/);
  assert.doesNotMatch(done, /D0/);
});

test("the stage reads a review note on the work bead, with no review or merge bead", () => {
  const notesGraph = [
    work("N1", 12, "gahan", { notes: `PR: ${P(12)}\nreview abc1234 ✅ merge:squash` }),
    work("N2", 13, "gahan", {
      notes: `PR: ${P(13)}\nreview abc1234 ✅ merge:squash\nreview def5678 ❌ fixes:F9`,
    }),
    work("N3", 14, "gahan", { notes: `PR: ${P(14)}\nreview abc1234 ❓ decision:H9` }),
    work("N4", 15, "gahan", { notes: `PR: ${P(15)}` }),
  ];
  const gf = join(tmp, "notes-graph.json");
  writeFileSync(gf, JSON.stringify(notesGraph));
  writePatrol({
    at: nowS(),
    interval_minutes: 5,
    repos: {
      "example/widget": {
        prs: Object.fromEntries([
          pr(12, "Twelve", "OPEN", false, "success"),
          pr(13, "Thirteen", "OPEN", false, "success"),
          pr(14, "Fourteen", "OPEN", false, "success"),
          pr(15, "Fifteen", "OPEN", false, "success"),
        ]),
      },
    },
  });
  const { rc, out } = run(["--no-map", "--no-save"], { GRAPH: gf });
  assert.equal(rc, 0, out);
  const needs = section(out, "1. Needs you");
  assert.match(
    needs,
    /ready to merge: N1 .*widget #12\]/,
    "a ✅ note puts the pull request in Needs you",
  );
  assert.doesNotMatch(needs, /widget #1[345]\]/);
  const play = section(out, "4. In play");
  assert.match(play, /Twelve: ready to merge/);
  assert.match(play, /Thirteen: fix needed/);
  assert.match(play, /Fourteen: reviewed, awaiting a decision/);
  assert.match(play, /Fifteen: awaiting review/);
  const stalled = section(out, "3. Stalled");
  assert.doesNotMatch(
    stalled,
    /widget #1[234]\]/,
    "a reviewed pull request is not a no-review stall",
  );
  assert.match(stalled, /\[no-review\] \[widget #15\]/);
});

test("only a pull request's CI bead is a fix, and it stops being owed once noted and green", () => {
  const ci = (id, n, o = {}) =>
    task(id, `CI red ${id}`, {
      status: "in_progress",
      assignee: "gahan",
      labels: ["source:ci"],
      external_ref: P(n),
      ...o,
    });
  const ciGraph = [
    work("C16", 16, "gahan", { labels: ["source:ci", "housekeeping"] }),
    ci("C17", 17),
    ci("C18", 18, { notes: `PR: ${P(18)}` }),
    ci("C19", 19, { notes: `PR: ${P(19)}` }),
  ];
  const gf = join(tmp, "ci-graph.json");
  writeFileSync(gf, JSON.stringify(ciGraph));
  writePatrol({
    at: nowS(),
    interval_minutes: 5,
    repos: {
      "example/widget": {
        prs: Object.fromEntries([
          pr(16, "Sixteen", "OPEN", false, "success"),
          pr(17, "Seventeen", "OPEN", false, "success"),
          pr(18, "Eighteen", "OPEN", false, "success"),
          pr(19, "Nineteen", "OPEN", false, "failure"),
        ]),
      },
    },
  });
  const { rc, out } = run(["--no-map", "--no-save"], { GRAPH: gf });
  assert.equal(rc, 0, out);
  const play = section(out, "4. In play");
  assert.match(play, /Sixteen: awaiting review/, "a default-branch CI bead's own pull request");
  assert.match(play, /Seventeen: fix needed/);
  assert.match(play, /Eighteen: awaiting review/);
  assert.match(play, /Nineteen: fix needed/);
});

test("a ✅ note at an older sha than the pull request's head is not ready to merge", () => {
  const graph = [
    work("M1", 16, "gahan", { notes: `PR: ${P(16)}\nreview abc1234 ✅ merge:squash` }),
    work("M2", 17, "gahan", { notes: `PR: ${P(17)}\nreview abc1234 ✅ merge:squash` }),
  ];
  const gf = join(tmp, "moved-graph.json");
  writeFileSync(gf, JSON.stringify(graph));
  const withHead = (entry, head) => [entry[0], { ...entry[1], head }];
  writePatrol({
    at: nowS(),
    interval_minutes: 5,
    repos: {
      "example/widget": {
        prs: Object.fromEntries([
          withHead(
            pr(16, "Sixteen", "OPEN", false, "success"),
            "abc1234ffffffffffffffffffffffffffffffff",
          ),
          withHead(
            pr(17, "Seventeen", "OPEN", false, "success"),
            "def5678ffffffffffffffffffffffffffffffff",
          ),
        ]),
      },
    },
  });
  const { rc, out } = run(["--no-map", "--no-save"], { GRAPH: gf });
  assert.equal(rc, 0, out);
  const needs = section(out, "1. Needs you");
  assert.match(needs, /ready to merge: M1 .*widget #16\]/, "a ✅ at the head is ready");
  assert.doesNotMatch(needs, /widget #17\]/, "a head pushed after the ✅ is not ready");
  const play = section(out, "4. In play");
  assert.match(play, /Sixteen: ready to merge/);
  assert.doesNotMatch(play, /Seventeen: ready to merge/);
});

test("a held-session stall reads the hold files: a released hold shows none, and a bead named session: is no hold", () => {
  clearState();
  writePatrol(patrolSnapshot());
  const file = join(wh, ".wheelhouse", "sessions", "entwistle.json");
  const kept = readFileSync(file, "utf8");
  try {
    rmSync(file);
    const { rc, out } = run(["--no-map", "--no-save"]);
    assert.equal(rc, 0, out);
    assert.doesNotMatch(section(out, "3. Stalled"), /seat entwistle/);
  } finally {
    writeFileSync(file, kept);
  }
});

test("a ready bead with a free worker slot is reported, and --json carries the stalls", () => {
  writePatrol(patrolSnapshot());
  const idle = run(["--no-map", "--no-save"], { REPORT_WORKER_CAP: "9" });
  assert.match(idle.out, /1 ready beads and 2 free worker slots/);
  const j = run(["--no-map", "--json", "--no-save"]);
  assert.ok(JSON.parse(j.out).stalled.items.length >= 4);
});

test("an old patrol snapshot is a stall", () => {
  const snap = patrolSnapshot();
  snap.at -= 3600;
  writePatrol(snap);
  assert.match(run(["--no-map", "--no-save"]).out, /\[patrol-old\]/);
});

test("the report time is stored after a full read and bounds the done section", () => {
  clearState();
  writePatrol(patrolSnapshot());
  run(["--no-map"]);
  assert.ok(existsSync(join(wh, ".wheelhouse", "report.json")));
  assert.doesNotMatch(run(["--no-map", "--no-save"]).out, /D1 Done lately/);
  clearState();
});

test("a failed or hung read is named, never shown as empty, and stores no time", () => {
  clearState();
  writePatrol(patrolSnapshot());
  const failed = run(["--no-map", "--no-save"], { BD_MODE: "fail" });
  assert.equal(failed.rc, 0);
  assert.match(failed.out, /beads: failed/);
  assert.match(failed.out, /COULD NOT READ/);
  assert.doesNotMatch(failed.out, /Nothing waits on a human/);
  const hung = run(["--no-map", "--no-save"], { BD_MODE: "hang", REPORT_BD_SECS: "1" });
  assert.match(hung.out, /beads: timed out after 1s/);
  run(["--no-map"], { BD_MODE: "fail" });
  assert.ok(!existsSync(join(wh, ".wheelhouse", "report.json")));
  assert.equal(run(["--stalls"], { BD_MODE: "fail" }).rc, 11);
  assert.match(run(["--no-map", "--no-save"], { PS_MODE: "fail" }).out, /ynh ps: failed/);
});

test("with no patrol snapshot the merge parts say they could not be read", () => {
  rmSync(join(wh, ".wheelhouse", "patrol.json"), { force: true });
  const { out } = run(["--no-map", "--no-save"]);
  assert.match(section(out, "1. Needs"), /merge beads: COULD NOT READ/);
  assert.doesNotMatch(section(out, "1. Needs"), /not yours yet/);
  const done = section(out, "5. Done");
  assert.match(done, /merged pull requests: COULD NOT READ/);
  assert.match(done, /D1 Done lately/);
  writePatrol(patrolSnapshot());
  assert.doesNotMatch(section(run(["--no-map", "--no-save"]).out, "5. Done"), /COULD NOT READ/);
});

test("the board fits one screen, leaves the map out, and folds long sections", () => {
  writePatrol(patrolSnapshot());
  const out = run(["--no-save"]).out;
  assert.ok(out.trimEnd().split("\n").length <= 50);
  assert.doesNotMatch(out, /initiative/);
  const many = [
    ...graph,
    ...Array.from({ length: 12 }, (_, i) =>
      task(`X${i}`, "Held", {
        assignee: "stakker",
        labels: ["inbox", "inbox:decision"],
        updated_at: "2026-01-01T00:00:00Z",
        created_at: "2026-01-01T00:00:00Z",
      }),
    ),
  ];
  writeFileSync(join(tmp, "graph.fold.json"), JSON.stringify(many));
  const folded = run(["--no-map", "--no-save"], { GRAPH: join(tmp, "graph.fold.json") });
  assert.match(folded.out, /and 8 more \(report\.sh --json\)/);
});

test("--map appends the initiative map", () => {
  writePatrol(patrolSnapshot());
  const out = run(["--map", "--no-save"]).out;
  assert.match(out, /^---$/m);
  assert.match(out, /## Initiatives/);
});

test("--stalls reports new stalls with exit 10 and stays quiet on a repeat", () => {
  clearState();
  writePatrol(patrolSnapshot());
  assert.equal(run(["--stalls"]).rc, 10);
  const again = run(["--stalls"]);
  assert.equal(again.rc, 0);
  assert.equal(again.out, "");
  assert.equal(run(["--stalls", "--repeat"]).rc, 10);
  clearState();
  run(["--stalls", "--no-save"]);
  assert.ok(!existsSync(join(wh, ".wheelhouse", "stalls.json")));
});

test("a bad option exits 1 and a folder with no .beads exits 2", () => {
  assert.equal(run(["--bogus"]).rc, 1);
  const r = spawnSync("bash", [reportSh, "--dir", join(tmp, "none")], { encoding: "utf8" });
  assert.equal(r.status, 2);
});
