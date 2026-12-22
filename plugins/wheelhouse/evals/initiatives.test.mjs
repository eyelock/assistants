// The initiative map shows every open epic (an initiative) with its goal, stage and beads done of
// total, what is next and what waits on a human; `resolve` names a bead with its initiative.
// Each case runs the real initiatives.sh against a stand-in bd that serves a fixed work graph.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { after, before, test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const initSh = join(plugin, "skills", "report", "scripts", "initiatives.sh");

// E1 (building) holds T1 (closed), T2 (open, ready), T3 (in progress) and a nested epic E2 holding
// T4; H1 is an inbox bead that blocks T2; O1 is an orphan; I2 is an inbox bead under nothing and
// S1 a session bead (neither is ever an orphan); E3 is a closed epic with no stage label.
const b = (id, title, o = {}) => ({
  id,
  title,
  issue_type: "task",
  status: "open",
  priority: 2,
  ...o,
});
const graph = [
  b("E1", "Ship the thing", { issue_type: "epic", priority: 1, labels: ["stage:building"] }),
  b("E2", "Nested epic", { issue_type: "epic", priority: 1, parent: "E1" }),
  b("T1", "Done task", { status: "closed", parent: "E1" }),
  b("T2", "Ready task", {
    parent: "E1",
    dependencies: [{ type: "blocks", depends_on_id: "H1" }],
  }),
  b("T3", "Busy task", { status: "in_progress", parent: "E1", assignee: "gahan" }),
  b("T4", "Nested task", { priority: 3, parent: "E2" }),
  b("H1", "Decide something", { priority: 1, labels: ["inbox"], assignee: "stakker" }),
  b("I2", "A note for the human", { labels: ["inbox"] }),
  b("S1", "Session: gahan", { labels: ["session:gahan"] }),
  b("O1", "Lost task"),
  b("E3", "Old epic", { issue_type: "epic", status: "closed" }),
];

let tmp;
let wh;
let bin;
before(() => {
  tmp = mkdtempSync(join(tmpdir(), "initiatives-test-"));
  wh = join(tmp, "wh");
  bin = join(tmp, "bin");
  mkdirSync(bin);
  mkdirSync(join(wh, ".beads"), { recursive: true });
  writeFileSync(join(tmp, "graph.json"), JSON.stringify(graph));
  writeFileSync(
    join(bin, "bd"),
    `#!/bin/sh
[ "$BD_MODE" = fail ] && { echo "bd: broken" >&2; exit 1; }
cat "$GRAPH"
`,
  );
  chmodSync(join(bin, "bd"), 0o755);
});
after(() => rmSync(tmp, { recursive: true, force: true }));

const run = (args, env = {}, dir = wh) => {
  const r = spawnSync("bash", [initSh, ...args, "--dir", dir], {
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${bin}:${process.env.PATH}`,
      GRAPH: join(tmp, "graph.json"),
      ...env,
    },
  });
  return { rc: r.status, out: r.stdout, err: r.stderr, all: `${r.stdout}${r.stderr}` };
};

test("the map rolls nested epics up, names what waits on a human and lists real orphans", () => {
  const { rc, all } = run([]);
  assert.equal(rc, 0, all);
  assert.match(all, /E1 \[building, 1\/4 done/);
  assert.match(all, /waits on a human: H1/);
  assert.match(all, /^- O1 /m);
  assert.doesNotMatch(all, /^- I2 /m, "an inbox bead is never an orphan");
  assert.doesNotMatch(all, /^- S1 /m, "a session bead is never an orphan");
  assert.doesNotMatch(all, /E2 \[/, "a nested epic has no block of its own");
  assert.doesNotMatch(all, /E3/, "a closed initiative is hidden by default");
  assert.match(run(["--closed"]).all, /E3 \[done/);
});

test("resolve names a bead with its initiative, or says it has none", () => {
  const { all } = run(["resolve", "T4", "T1", "O1", "I2", "ZZ"]);
  assert.match(all, /T4 — Ship the thing \(building, 1\/4\)/);
  assert.match(all, /O1 — no initiative/);
  assert.match(all, /ZZ — not a bead/);
});

test("orphans prints only the open beads under no initiative", () => {
  assert.equal(run(["orphans"]).out.trim(), "O1 P2 Lost task");
});

test("--json holds the one open initiative", () => {
  const j = JSON.parse(run(["--json"]).out);
  assert.equal(j.initiatives.length, 1);
  assert.equal(j.initiatives[0].id, "E1");
});

test("exit codes: a failing bd is 3, no .beads is 2, resolve with no id is 1", () => {
  const failed = run([], { BD_MODE: "fail" });
  assert.equal(failed.rc, 3);
  assert.match(failed.err, /bd list failed/);
  assert.equal(run([], {}, join(tmp, "none")).rc, 2);
  assert.equal(run(["resolve"]).rc, 1);
});
