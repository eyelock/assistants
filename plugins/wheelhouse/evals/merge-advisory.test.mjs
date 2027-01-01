// merge-advisory.sh takes a private advisory fix to merged and puts every ruleset back. Each case
// runs the real script on a real pseudo-terminal against a gh stub that keeps GitHub's state in a
// JSON file. No case touches GitHub.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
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
  "merge-advisory.sh",
);
const GHSA = "GHSA-aaaa-bbbb-cccc";
const MAIN = "a".repeat(40);
const DEV = "b".repeat(40);
const OTHER = "c".repeat(40);

// The stub: `world.json` holds the state; `world.act` says what "the person" or a fault does.
const ghStub = `#!/usr/bin/env node
const fs = require("node:fs");
const file = process.env.WORLD;
const w = JSON.parse(fs.readFileSync(file, "utf8"));
const a = process.argv.slice(2);
const save = () => fs.writeFileSync(file, JSON.stringify(w));
const out = (v) => process.stdout.write(typeof v === "string" ? v + "\\n" : JSON.stringify(v));
const fail = (m) => { process.stderr.write("gh: " + m + "\\n"); process.exit(1); };
fs.appendFileSync(file + ".log", a.join(" ") + "\\n");
const jq = a.includes("--jq") ? a[a.indexOf("--jq") + 1] : null;
const admin = (id) => w.rulesets[id].bypass_actors.some((x) => x.actor_id === 5 && x.bypass_mode === "always");
if (a[0] === "pr" && a[1] === "list") {
  w.polls = (w.polls || 0) + 1;
  // The person clicks the button on the third listing, if every gating ruleset is open.
  if (w.polls >= 3 && ["click", "stuck"].includes(w.act) && w.gating.every(admin)) {
    for (const p of w.prs) if (p.state === "OPEN") { p.state = "MERGED"; w.contained.push(p.headRefOid); }
  }
  // A push and a click between two looks: merged at a head nobody reviewed.
  if (w.polls >= 3 && w.act === "sneak") {
    for (const p of w.prs) { p.state = "MERGED"; w.contained.push(p.headRefOid); }
    w.prs[0].headRefOid = "${OTHER}";
  }
  if (w.polls >= 3 && w.act === "move") w.prs[0].headRefOid = "${OTHER}";
  // Another pull request turns up: w.late says from which listing on, into what and in what state.
  if (w.late && w.polls >= w.late.at && !w.prs.some((p) => p.number === 9))
    w.prs.push({ number: 9, isDraft: false, headRefOid: "${OTHER}", baseRefName: w.late.base, state: w.late.state });
  save(); out(w.prs);
} else if (a[0] === "pr") {
  const p = w.prs.find((x) => String(x.number) === a[2]);
  if (a[1] === "close") p.state = "CLOSED"; else p.isDraft = false;
  save();
} else {
  const put = a[1] === "-X";
  const path = a.find((x) => x.startsWith("repos/"));
  const id = path.split("/rulesets/")[1];
  if (put) {
    const body = JSON.parse(fs.readFileSync(0, "utf8"));
    const opening = body.bypass_actors.some((x) => x.bypass_mode === "always");
    if (w.act === "stuck" && !opening) fail("Server Error (HTTP 500)");
    if (w.act === "openfail" && opening && id === "2") fail("Server Error (HTTP 500)");
    w.rulesets[id].bypass_actors = body.bypass_actors;
    save();
  } else if (path === "repos/o/r") out("true");
  else if (path.includes("/security-advisories/")) out({ state: "draft", private_fork: { full_name: "o/r-ghsa" } });
  else if (path.includes("/compare/")) {
    const sha = path.split("/compare/")[1].split("...")[0];
    if (w.contained.includes(sha)) out("ahead"); else fail("Not Found (HTTP 404)");
  } else if (path.includes("/rules/branches/")) {
    out(Object.values(w.rulesets).flatMap((r) => r.rules.map((x) => ({ type: x.type, ruleset_id: r.id, ruleset_source_type: w.source || "Repository" }))));
  } else if (path.includes("/branches/")) out("d".repeat(40));
  else if (id) out(w.rulesets[id]);
  else fail("unexpected " + jq);
}
`;

// Runs the script on a pseudo-terminal, typing each answer when it is asked for. `signal` is sent
// to the script once that text shows.
const driver = `
import json, os, pty, signal, sys
spec = json.loads(sys.argv[1])
r, w = os.pipe()
pid, fd = pty.fork()
if pid == 0:
    os.close(r)
    os.dup2(w, 1)
    os.execvp("bash", ["bash"] + spec["argv"])
os.close(w)
seen, sent, answers, sig = b"", 0, spec["answers"], spec.get("signal")
while True:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    seen += chunk
    asked = seen.count(b"to go on: ")
    while sent < asked:
        os.write(fd, ((answers[sent] if sent < len(answers) else "no") + "\\n").encode())
        sent += 1
    if sig and sig[0].encode() in seen:
        os.kill(pid, getattr(signal, sig[1]))
        sig = None
out = b""
while True:
    chunk = os.read(r, 4096)
    if not chunk:
        break
    out += chunk
status = os.waitpid(pid, 0)[1]
print(json.dumps({"code": os.waitstatus_to_exitcode(status), "out": out.decode(), "tty": seen.decode(errors="replace")}))
`;

const bypass = (mode) => [{ actor_id: 5, actor_type: "RepositoryRole", bypass_mode: mode }];
const ruleset = (id, types, actors) => ({
  id,
  name: `rules-${id}`,
  enforcement: "active",
  conditions: {},
  rules: types.map((type) => ({ type })),
  bypass_actors: actors,
});

function scene(over = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-advisory-"));
  mkdirSync(join(dir, "bin"));
  writeFileSync(join(dir, "bin", "gh"), ghStub);
  chmodSync(join(dir, "bin", "gh"), 0o755);
  const world = join(dir, "world.json");
  writeFileSync(
    world,
    JSON.stringify({
      act: "click",
      gating: ["1", "2"],
      contained: [],
      rulesets: {
        1: ruleset(1, ["pull_request"], bypass("pull_request")),
        2: ruleset(2, ["required_status_checks"], []),
        3: ruleset(3, ["deletion", "non_fast_forward"], []),
      },
      prs: [
        { number: 1, state: "OPEN", isDraft: true, baseRefName: "main", headRefOid: MAIN },
        { number: 2, state: "OPEN", isDraft: false, baseRefName: "develop", headRefOid: DEV },
      ],
      ...over,
    }),
  );
  const state = join(dir, "state", "wheelhouse", "advisory-merge", `o--r--${GHSA}.json`);
  const env = {
    ...process.env,
    PATH: `${join(dir, "bin")}:${process.env.PATH}`,
    WORLD: world,
    XDG_STATE_HOME: join(dir, "state"),
    ADVISORY_POLL_SECS: "0",
    YNH_DELEGATION_RECORD: "",
  };
  const base = [script, "--repo", "o/r", "--ghsa", GHSA];
  const headArgs = ["--head", `main=${MAIN}`, "--head", `develop=${DEV}`];
  return {
    state,
    env,
    base,
    headArgs,
    world: () => JSON.parse(readFileSync(world, "utf8")),
    set: (patch) =>
      writeFileSync(
        world,
        JSON.stringify({ ...JSON.parse(readFileSync(world, "utf8")), ...patch }),
      ),
    log: () => (existsSync(`${world}.log`) ? readFileSync(`${world}.log`, "utf8") : ""),
    run: ({ args = headArgs, answers = ["open"], signal, extra = {} } = {}) => {
      const r = spawnSync(
        "python3",
        ["-c", driver, JSON.stringify({ argv: [...base, ...args], answers, signal })],
        { env: { ...env, ...extra }, encoding: "utf8", timeout: 120_000 },
      );
      assert.equal(r.status, 0, r.stderr);
      const res = JSON.parse(r.stdout);
      res.json = res.out.trim() ? JSON.parse(res.out) : null;
      return res;
    },
  };
}

const assertRestored = (s) => {
  const { rulesets } = s.world();
  assert.deepEqual(rulesets[1].bypass_actors, bypass("pull_request"));
  assert.deepEqual(rulesets[2].bypass_actors, []);
  assert.deepEqual(rulesets[3].bypass_actors, []);
  assert.equal(existsSync(s.state), false);
};

test("opens only the gating rulesets, waits for the button, restores and reads back", () => {
  const s = scene();
  const r = s.run();
  assert.equal(r.code, 0, r.tty);
  assert.match(r.tty, /READY\. Reload/);
  assert.equal(r.json.merged, true);
  assert.equal(r.json.restored, true);
  assert.deepEqual(r.json.opened, [1, 2]);
  assert.doesNotMatch(s.log(), /-X PUT repos\/o\/r\/rulesets\/3/);
  assert.equal(s.world().prs[0].isDraft, false);
  assertRestored(s);
});

test("--open-all opens the deletion and force-push ruleset too", () => {
  const s = scene();
  const r = s.run({ args: [...s.headArgs, "--open-all"] });
  assert.deepEqual(r.json.opened, [1, 2, 3]);
  assertRestored(s);
});

test("time limit passes with no merge: exit 3, restored", () => {
  const s = scene({ act: "none" });
  const r = s.run({ extra: { ADVISORY_WAIT_SECS: "1" } });
  assert.equal(r.code, 3, r.tty);
  assert.equal(r.json.merged, false);
  assert.equal(r.json.restored, true);
  assertRestored(s);
});

for (const [name, code] of [
  ["SIGINT", 130],
  ["SIGTERM", 143],
  ["SIGHUP", 129],
]) {
  test(`${name} while waiting restores`, () => {
    const s = scene({ act: "none" });
    const r = s.run({ signal: ["READY.", name], extra: { ADVISORY_POLL_SECS: "1" } });
    assert.equal(r.code, code, r.tty);
    assert.equal(r.json.restored, true);
    assertRestored(s);
  });
}

test("a ruleset that fails to open restores the ones already opened, and never says ready", () => {
  const s = scene({ act: "openfail" });
  const r = s.run();
  assert.equal(r.code, 1, r.tty);
  assert.doesNotMatch(r.tty, /READY/);
  assertRestored(s);
});

test("a head that moves during the wait stops the run and restores", () => {
  const s = scene({ act: "move" });
  const r = s.run();
  assert.equal(r.code, 1, r.tty);
  assert.match(r.tty, /was not reviewed/);
  assertRestored(s);
});

test("an unreviewed pull request into a branch that already holds its head is refused", () => {
  const s = scene({ contained: [MAIN] });
  s.set({ prs: [{ ...s.world().prs[0], headRefOid: OTHER }, s.world().prs[1]] });
  const r = s.run();
  assert.equal(r.code, 1, r.tty);
  assert.match(r.tty, /not the reviewed/);
  assert.doesNotMatch(r.tty, /READY/);
  assert.doesNotMatch(s.log(), /-X PUT|pr ready|pr close/);
});

for (const [when, late, ready] of [
  ["before READY", { at: 2, base: "main", state: "OPEN" }, false],
  ["before READY, into a new base", { at: 2, base: "release", state: "OPEN" }, false],
  ["during the wait, into a new base", { at: 3, base: "release", state: "OPEN" }, true],
  ["during the wait, already merged", { at: 3, base: "release", state: "MERGED" }, true],
]) {
  test(`an unreviewed pull request that turns up ${when} stops the run`, () => {
    const s = scene({ act: "none", late });
    const r = s.run({ extra: { ADVISORY_WAIT_SECS: "5" } });
    assert.equal(r.code, 1, r.tty);
    assert.equal(/READY\. Reload/.test(r.tty), ready, r.tty);
    assert.match(r.tty, /unreviewed|not reviewed|UNREVIEWED/);
    assertRestored(s);
  });
}

for (const state of ["OPEN", "MERGED"]) {
  test(`an unreviewed pull request ${state} after the merge is not reported as success`, () => {
    // Listings: the start, before READY, the click, then the look after the merge.
    const s = scene({ late: { at: 4, base: "release", state } });
    const r = s.run({ answers: ["open", "close"] });
    assert.equal(r.code, 1, r.tty);
    assert.doesNotMatch(r.tty, /Done\./);
    assert.doesNotMatch(s.log(), /pr close/);
    assertRestored(s);
  });
}

test("a merge at an unreviewed head is reported, and the rulesets are restored", () => {
  const s = scene({ act: "sneak" });
  const r = s.run();
  assert.equal(r.code, 1, r.tty);
  assert.match(r.tty, /UNREVIEWED/);
  assertRestored(s);
});

test("a restore that fails: exit 4, state kept, later runs refused until --restore proves it", () => {
  const s = scene({ act: "stuck" });
  const r = s.run();
  assert.equal(r.code, 4, r.tty);
  assert.equal(r.json.restored, false);
  assert.match(r.tty, /NOT RESTORED/);
  assert.equal(existsSync(s.state), true);

  const again = s.run();
  assert.equal(again.code, 1);
  assert.match(again.tty, /--restore first/);
  assert.equal(existsSync(s.state), true);

  const other = s.run({ args: ["--ghsa", "GHSA-dddd-eeee-ffff", ...s.headArgs] });
  assert.equal(other.code, 1, other.tty);
  assert.match(other.tty, new RegExp(`--ghsa ${GHSA} --restore`));
  assert.doesNotMatch(other.tty, /READY|Type "open"/);

  s.set({ act: "none" });
  const fixed = s.run({ args: ["--restore"], answers: [] });
  assert.equal(fixed.code, 0, fixed.tty);
  assertRestored(s);
});

for (const [what, record] of [
  ["garbage", "not json\n"],
  ["empty", ""],
  ["a record with no rulesets", '{"rulesets":[]}'],
  ["a record with no bypass list", '{"rulesets":[{"id":1,"before":{}}]}'],
]) {
  test(`--restore on ${what} is exit 4 and keeps the file`, () => {
    const s = scene();
    mkdirSync(dirname(s.state), { recursive: true });
    writeFileSync(s.state, record);
    const r = s.run({ args: ["--restore"], answers: [] });
    assert.equal(r.code, 4, r.tty);
    assert.equal(r.json, null);
    assert.match(r.tty, /NOT RESTORED/);
    assert.equal(readFileSync(s.state, "utf8"), record);
    assert.doesNotMatch(s.log(), /-X PUT/);
  });
}

test("direct-pushed heads: changes no ruleset, closes the open private pull requests", () => {
  const s = scene({ contained: [MAIN, DEV] });
  const r = s.run({ answers: ["close"] });
  assert.equal(r.code, 0, r.tty);
  assert.doesNotMatch(s.log(), /-X PUT/);
  assert.deepEqual(r.json.open_private_prs, []);
  assert.deepEqual(
    s.world().prs.map((p) => p.state),
    ["CLOSED", "CLOSED"],
  );
});

test("refusals change nothing", () => {
  const cases = [
    [{}, { args: ["--head", `main=${MAIN}`] }, /no --head develop/],
    [{}, { args: ["--head", `main=${OTHER}`, "--head", `develop=${DEV}`] }, /not the reviewed/],
    [{ source: "Organization" }, {}, /cannot change/],
    [{}, { answers: ["no"] }, /not confirmed/],
    [{}, { extra: { YNH_DELEGATION_RECORD: "/x" } }, /never runs this/],
  ];
  for (const [world, opts, message] of cases) {
    const s = scene(world);
    const r = s.run(opts);
    assert.equal(r.code, 1, r.tty);
    assert.match(r.tty, message);
    assert.doesNotMatch(s.log(), /-X PUT|pr ready|pr close/);
  }
});

test("without a terminal it refuses before calling gh; --dry-run reads only", () => {
  const s = scene();
  const piped = spawnSync("bash", [...s.base, ...s.headArgs], {
    env: s.env,
    input: "open\n",
    encoding: "utf8",
  });
  assert.equal(piped.status, 1);
  assert.match(piped.stderr, /from a terminal/);
  assert.equal(s.log(), "");

  const dry = spawnSync("bash", [...s.base, ...s.headArgs, "--dry-run"], {
    env: s.env,
    encoding: "utf8",
  });
  assert.equal(dry.status, 0, dry.stderr);
  assert.match(dry.stderr, /Will open ruleset 1/);
  assert.doesNotMatch(s.log(), /-X PUT|pr ready|pr close/);
});
