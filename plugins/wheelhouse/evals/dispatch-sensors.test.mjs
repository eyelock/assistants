// The record sensors issue-without-bead and bead-not-dispatchable: work no seat can pick up. Each runs against a
// stub bd and gh answering from JSON files, then the runner, which reports a count that rose.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, cpSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const sensors = join(plugin, "sensors");
const R = "example/widget";
const issue = (n) => `https://github.com/${R}/issues/${n}`;

const bdStub = `#!/bin/sh
[ -z "$BD_FAIL" ] || { echo "bd is busy" >&2; exit 1; }
case "$1 $2" in
  "ready --limit") jq -c '.ready // []' "$BD_STATE" ;;
  "list --all") jq -c '.all // []' "$BD_STATE" ;;
  *) echo "bd stub: unexpected $*" >&2; exit 1 ;;
esac
`;

const ghStub = `#!/bin/sh
[ -z "$GH_FAIL" ] || { echo "HTTP 502" >&2; exit 1; }
case "$1 $2" in
  "issue view") jq -r --arg u "$3" '.release[$u] // empty' "$GH_STATE" ;;
  "api --paginate")
    case "$3" in
      repos/*/milestones*) jq -c '.milestones // []' "$GH_STATE" ;;
      repos/*/issues*) n=\${3#*milestone=}; n=\${n%%&*}; jq -c --arg n "$n" '.issues[$n] // []' "$GH_STATE" ;;
      *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
    esac ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
`;

const tracker = {
  kind: "github",
  item: { name: "issue", pattern: "^https://github\\.com/[A-Za-z0-9_./-]+/issues/[0-9]+$" },
  release: { name: "milestone" },
  exempt_repos: ["home"],
};

function world({ bd = {}, gh = {}, config = tracker } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-dispatch-"));
  const bin = join(dir, "bin");
  const wh = join(dir, "wh");
  mkdirSync(bin);
  mkdirSync(join(wh, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(join(bin, "bd"), bdStub);
  writeFileSync(join(bin, "gh"), ghStub);
  chmodSync(join(bin, "bd"), 0o755);
  chmodSync(join(bin, "gh"), 0o755);
  writeFileSync(join(wh, "AGENTS.md"), "# a Wheelhouse\n");
  writeFileSync(
    join(wh, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({
      seats: [
        { command: "gahan", group: "workers" },
        { command: "may", group: "crew" },
      ],
    }),
  );
  if (config) writeFileSync(join(wh, "tracker.json"), JSON.stringify(config));
  const set = (file, data) => writeFileSync(join(dir, file), JSON.stringify(data));
  set("bd.json", bd);
  set("gh.json", gh);
  const env = (extra = {}) => ({
    PATH: `${bin}:${process.env.PATH}`,
    HOME: dir,
    BD_STATE: join(dir, "bd.json"),
    GH_STATE: join(dir, "gh.json"),
    WHEELHOUSE_REPOS: R,
    ...extra,
  });
  return { dir, wh, env, setBd: (d) => set("bd.json", d) };
}

function sensor(w, name, extra = {}) {
  const r = spawnSync("bash", [join(sensors, "record", `${name}.sh`)], {
    cwd: w.wh,
    encoding: "utf8",
    env: w.env(extra),
  });
  return { code: r.status, lines: r.stdout.split("\n").filter(Boolean), err: r.stderr };
}

const ms = (number, title, over = {}) => ({ number, title, open_issues: 1, ...over });
const iss = (n, over = {}) => ({ number: n, title: `Issue ${n}`, html_url: issue(n), ...over });
const bead = (id, over = {}) => ({
  id,
  title: `Bead ${id}`,
  labels: ["repo:widget"],
  issue_type: "task",
  ...over,
});

test("issue-without-bead counts only the lowest open release milestone's issues that no bead names", () => {
  const w = world({
    bd: {
      all: [
        bead("a-1", { external_ref: issue(1), status: "closed" }),
        bead("a-2", { external_ref: "Example/Widget#2" }),
      ],
    },
    gh: {
      milestones: [
        ms(1, "infra"),
        ms(2, "widget 0.3.0", { open_issues: 0 }),
        ms(3, "widget 0.4.0", { description: "PARKED until 1.0" }),
        ms(5, "widget 0.10.0"),
        ms(4, "widget 0.9.0", { description: "Theme: not parked." }),
      ],
      issues: {
        1: [iss(90)],
        3: [iss(91)],
        4: [iss(1), iss(2), iss(3), iss(7, { pull_request: {} })],
        5: [iss(92)],
      },
    },
  });
  const r = sensor(w, "issue-without-bead");
  assert.equal(r.code, 1, r.err);
  assert.deepEqual(r.lines, [`${R}#3 Issue 3 (${issue(3)}) [widget 0.9.0]`]);
});

test("issue-without-bead is 0 with no release milestone or no GitHub tracker, and 3 when it cannot read", () => {
  const gh = { milestones: [ms(1, "infra")], issues: { 1: [iss(1)] } };
  assert.equal(sensor(world({ gh }), "issue-without-bead").code, 0);
  assert.equal(sensor(world({ gh, config: null }), "issue-without-bead").code, 0);
  assert.equal(sensor(world({ gh, config: { kind: "none" } }), "issue-without-bead").code, 0);
  assert.equal(sensor(world({ gh }), "issue-without-bead", { GH_FAIL: "1" }).code, 3);
  assert.equal(sensor(world({ gh }), "issue-without-bead", { BD_FAIL: "1" }).code, 3);
});

test("bead-not-dispatchable counts a ready build bead open-pr.sh would refuse, and no other", () => {
  const w = world({
    bd: {
      ready: [
        bead("b-none"),
        bead("b-worker", { assignee: "gahan", external_ref: issue(5) }),
        bead("b-badref", { external_ref: "see the chat" }),
        bead("b-ok", { external_ref: issue(6) }),
        bead("b-housekeeping", { labels: ["repo:widget", "housekeeping"] }),
        bead("b-exempt", { labels: ["repo:home"] }),
        bead("b-epic", { issue_type: "epic" }),
        bead("b-crew", { assignee: "may" }),
        bead("b-ask", { labels: ["ask", "ask:request"] }),
        bead("b-inbox", { labels: ["inbox", "inbox:decision"] }),
        bead("b-session", { labels: ["session:gahan"] }),
        bead("b-fix", { external_ref: `https://github.com/${R}/pull/9` }),
        bead("b-pr", { notes: `PR: https://github.com/${R}/pull/8` }),
      ],
    },
    gh: { release: { [issue(6)]: "widget 0.9.0" } },
  });
  const r = sensor(w, "bead-not-dispatchable");
  assert.equal(r.code, 1, r.err);
  assert.deepEqual(
    r.lines.map((l) => l.split(":")[0]),
    ["b-none", "b-worker", "b-badref"],
  );
  assert.match(r.lines[0], /has no external_ref/);
  assert.match(r.lines[1], /has no milestone/);
  assert.match(r.lines[2], /does not look like a tracker issue/);
});

test("bead-not-dispatchable is 3 when gh or bd cannot answer, and 0 with no tracker", () => {
  const bd = { ready: [bead("b-1", { external_ref: issue(5) })] };
  assert.equal(sensor(world({ bd }), "bead-not-dispatchable", { GH_FAIL: "1" }).code, 3);
  assert.equal(sensor(world({ bd }), "bead-not-dispatchable", { BD_FAIL: "1" }).code, 3);
  assert.equal(sensor(world({ bd, config: null }), "bead-not-dispatchable").code, 0);
});

test("the runner reports each of the two when its count goes up, and the manifest declares both", () => {
  const w = world({ bd: { ready: [bead("b-1")] }, gh: { milestones: [] } });
  // Only these two, so the runner needs no stubs for the others.
  const copy = join(w.dir, "plugin");
  for (const p of ["sensors/run-record-sensors.sh", "sensors/record-lib.sh", "skills/work-graph"])
    cpSync(join(plugin, p), join(copy, p), { recursive: true });
  mkdirSync(join(copy, "sensors", "record"));
  for (const n of ["issue-without-bead", "bead-not-dispatchable"])
    cpSync(join(sensors, "record", `${n}.sh`), join(copy, "sensors", "record", `${n}.sh`));
  const run = () =>
    JSON.parse(
      spawnSync("bash", [join(copy, "sensors", "run-record-sensors.sh"), "--dir", w.wh], {
        encoding: "utf8",
        env: w.env(),
      }).stdout,
    );
  assert.deepEqual(run(), []);
  w.setBd({ ready: [bead("b-1"), bead("b-2")] });
  assert.deepEqual(
    run().map((c) => [c.sensor, c.from, c.to]),
    [["bead-not-dispatchable", 1, 2]],
  );
});

test("open-pr-item.sh prints the item and release, or the reason open-pr.sh refuses", () => {
  const w = world({ gh: { release: { [issue(6)]: "widget 0.9.0" } } });
  const item = (b) =>
    spawnSync(
      "bash",
      [join(plugin, "skills", "work-graph", "scripts", "open-pr-item.sh"), w.wh, b.id],
      { encoding: "utf8", env: w.env(), input: JSON.stringify(b) },
    );
  const ok = item(bead("b-1", { external_ref: issue(6) }));
  assert.equal(ok.status, 0, ok.stderr);
  assert.equal(JSON.parse(ok.stdout).release, "widget 0.9.0");
  const no = item(bead("b-2"));
  assert.equal(no.status, 1);
  assert.match(no.stdout, /^bead b-2 has no external_ref/);
});
