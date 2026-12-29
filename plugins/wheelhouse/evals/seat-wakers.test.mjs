// Who wakes whom is read from the roster's group and role, never a name (assistants #429): the desk wakes
// every seat whose group is not worker; the seat whose role is dispatcher wakes every worker; with no
// dispatcher the desk wakes them. add-seat's waker.sh finds the waker and writes the entry; the doctor's
// waker-checks.sh warns on a seat with no entry and on an entry for a seat off the roster. Each case builds
// a Wheelhouse in a scratch folder and runs the real scripts, offline. No fixture names a real seat.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const waker = join(plugin, "skills", "add-seat", "scripts", "waker.sh");
const checks = join(plugin, "skills", "doctor", "scripts", "waker-checks.sh");

const SEATS = {
  desk: { name: "Deskly", group: "desk", command: "deskly", harness: "." },
  crew: {
    name: "Crewe",
    group: "crew",
    command: "crewe",
    harness: "harnesses/crewe",
    model: "deep",
  },
  disp: {
    name: "Router",
    group: "standing",
    command: "router",
    harness: "harnesses/router",
    role: "dispatcher",
    model: "deep",
  },
  other: {
    name: "Renamed",
    group: "standing",
    command: "renamed",
    harness: "harnesses/renamed",
    role: "dispatcher",
    model: "deep",
  },
  w1: {
    name: "Wanda",
    group: "workers",
    command: "wanda",
    harness: "harnesses/wanda",
    model: "balanced",
  },
  w2: { name: "Wilf", group: "workers", command: "wilf", harness: "harnesses/wilf", model: "fast" },
};
const entry = (s, git = ".") => ({ git, path: s.harness });

// A Wheelhouse in a scratch folder: its roster seats, and each seat's delegates_to by command.
function wheelhouse(seats, delegates = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wakers-"));
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({ seats, humans: [{ name: "H", command: "h", default: true }] }),
  );
  for (const s of seats) {
    const m = join(dir, s.harness, ".agents", "harness");
    mkdirSync(m, { recursive: true });
    writeFileSync(
      join(m, "plugin.json"),
      JSON.stringify({ name: s.command, delegates_to: delegates[s.command] ?? [] }),
    );
  }
  return dir;
}
const manifest = (dir, s) =>
  JSON.parse(readFileSync(join(dir, s.harness, ".agents", "harness", "plugin.json"), "utf8"));
const run = (script, args) => spawnSync("bash", [script, ...args], { encoding: "utf8" });
const find = (dir, seat, group) =>
  JSON.parse(
    run(waker, ["find", "--dir", dir, "--seat", seat, ...(group ? ["--group", group] : [])]).stdout,
  );
const verdicts = (dir) =>
  Object.fromEntries(JSON.parse(run(checks, ["--dir", dir]).stdout).map((c) => [c.name, c]));
const clean = (dir) => rmSync(dir, { recursive: true, force: true });

test("the desk wakes every seat that is not a worker, and the dispatcher wakes the workers", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.crew, SEATS.disp, SEATS.w1]);
  assert.equal(find(dir, "crewe").waker, "deskly");
  assert.equal(find(dir, "router").waker, "deskly");
  assert.equal(find(dir, "wanda").waker, "router");
  assert.equal(find(dir, "deskly").waker, null);
  clean(dir);
});

test("a renamed dispatcher is found by its role, so the rename changes nothing", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.other, SEATS.w1]);
  assert.equal(find(dir, "wanda").waker, "renamed");
  const w = run(waker, ["write", "--dir", dir, "--seat", "wanda", "--harness", "harnesses/wanda"]);
  assert.equal(w.status, 0, w.stderr);
  assert.deepEqual(manifest(dir, SEATS.other).delegates_to, [
    { git: "../..", path: "harnesses/wanda", model: "balanced", auto_approve: "all" },
  ]);
  clean(dir);
});

test("with no dispatcher the desk wakes the workers", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.w1]);
  assert.equal(find(dir, "wanda").waker, "deskly");
  run(waker, ["write", "--dir", dir, "--seat", "wanda", "--harness", "harnesses/wanda"]);
  assert.deepEqual(manifest(dir, SEATS.desk).delegates_to, [
    { git: ".", path: "harnesses/wanda", model: "balanced", auto_approve: "all" },
  ]);
  clean(dir);
});

test("write is once only, and a non-worker's entry carries no auto_approve", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.crew, SEATS.disp, SEATS.w1]);
  for (let i = 0; i < 2; i++) {
    run(waker, ["write", "--dir", dir, "--seat", "crewe", "--harness", "harnesses/crewe"]);
  }
  assert.deepEqual(manifest(dir, SEATS.desk).delegates_to, [
    { git: ".", path: "harnesses/crewe", model: "deep" },
  ]);
  assert.deepEqual(manifest(dir, SEATS.disp).delegates_to, []);
  clean(dir);
});

test("write makes a delegate's question come back to the waker, and keeps a value already set", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.crew, SEATS.disp, SEATS.w1]);
  const write = (seat) =>
    run(waker, ["write", "--dir", dir, "--seat", seat, "--harness", `harnesses/${seat}`]);
  write("wanda");
  assert.equal(manifest(dir, SEATS.disp).delegate_questions, "model");
  // An entry that is already there still gains the setting: an existing Wheelhouse adopts it.
  write("crewe");
  const m = join(dir, SEATS.desk.harness, ".agents", "harness", "plugin.json");
  const { delegate_questions: _, ...before } = manifest(dir, SEATS.desk);
  writeFileSync(m, JSON.stringify(before));
  write("crewe");
  assert.equal(manifest(dir, SEATS.desk).delegate_questions, "model");
  writeFileSync(m, JSON.stringify({ ...before, delegate_questions: "client" }));
  write("crewe");
  assert.equal(manifest(dir, SEATS.desk).delegate_questions, "client");
  clean(dir);
});

test("a trial seat is not in the roster: find needs its group, and nothing is written until it is", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.disp], { deskly: [entry(SEATS.disp)] });
  assert.equal(run(waker, ["find", "--dir", dir, "--seat", "trialist"]).status, 4);
  assert.equal(find(dir, "trialist", "workers").waker, "router");
  assert.deepEqual(manifest(dir, SEATS.disp).delegates_to, []);
  // The doctor does not flag a trial seat's missing entry: the seat is not on the roster yet.
  const v = verdicts(dir);
  assert.equal(v["seat wakers"].ok, true);
  clean(dir);
});

test("the doctor warns on a roster seat with no entry in its waker's delegates_to", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.crew, SEATS.disp, SEATS.w1, SEATS.w2], {
    deskly: [entry(SEATS.crew), entry(SEATS.disp)],
    router: [entry(SEATS.w1, "../..")],
  });
  const v = verdicts(dir)["seat wakers"];
  assert.equal(v.ok, false);
  assert.equal(v.level, "warn");
  assert.match(v.detail, /wilf \(no entry in router's delegates_to\)/);
  assert.doesNotMatch(v.detail, /wanda|crewe/);
  clean(dir);
});

test("a worker listed only on the desk is missing from the dispatcher that wakes it", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.disp, SEATS.w1], {
    deskly: [entry(SEATS.disp), entry(SEATS.w1)],
  });
  const v = verdicts(dir);
  assert.match(v["seat wakers"].detail, /wanda \(no entry in router's delegates_to\)/);
  assert.match(
    v["delegates_to entries"].detail,
    /harnesses\/wanda \(in deskly's delegates_to, but router wakes it\)/,
  );
  clean(dir);
});

test("the doctor warns on an entry for a seat not on the roster", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.disp, SEATS.w1], {
    deskly: [entry(SEATS.disp), { git: ".", path: "harnesses/ghost" }],
    router: [entry(SEATS.w1, "../.."), { git: "../..", path: "harnesses/gone" }],
  });
  const v = verdicts(dir)["delegates_to entries"];
  assert.equal(v.ok, false);
  assert.match(v.detail, /harnesses\/ghost \(in deskly's delegates_to, on no roster seat\)/);
  assert.match(v.detail, /harnesses\/gone \(in router's delegates_to, on no roster seat\)/);
  clean(dir);
});

test("a fully wired Wheelhouse passes both checks, with and without a dispatcher", () => {
  const withD = wheelhouse([SEATS.desk, SEATS.crew, SEATS.other, SEATS.w1], {
    deskly: [entry(SEATS.crew), entry(SEATS.other)],
    renamed: [entry(SEATS.w1, "../..")],
  });
  const noD = wheelhouse([SEATS.desk, SEATS.w1], { deskly: [entry(SEATS.w1)] });
  for (const dir of [withD, noD]) {
    const v = verdicts(dir);
    assert.equal(v["seat wakers"].ok, true, JSON.stringify(v));
    assert.equal(v["delegates_to entries"].ok, true, JSON.stringify(v));
    clean(dir);
  }
});

test("the doctor warns on a waker whose charter lacks the labels rule or the usage_limit policy (#444)", () => {
  const dir = wheelhouse([SEATS.desk, SEATS.disp]);
  const rule = "`model:<tier>` and `effort:<level>` labels; a usage_limit failure.\n";
  writeFileSync(join(dir, "AGENTS.md"), rule);
  writeFileSync(join(dir, SEATS.disp.harness, "AGENTS.md"), "Dispatch.\n");
  const waker_rules = () =>
    JSON.parse(run(checks, ["--dir", dir]).stdout).find((c) => c.name === "waker rules");
  assert.equal(waker_rules().ok, false);
  assert.match(waker_rules().detail, /: router$/);
  writeFileSync(join(dir, SEATS.disp.harness, "AGENTS.md"), rule);
  assert.equal(waker_rules().ok, true);
  rmSync(dir, { recursive: true, force: true });
});
