// The doctor reports each fault in what a harness loads from ynm at session start (ynm-hook-checks.sh): a
// hook with no namespace (even beside a correct one), a wrong load list, no block size and a missing or
// differing Wheelhouse name, in every wake mode. Each case plants one fault in a scratch Wheelhouse and runs the real script.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "../skills/doctor/scripts/ynm-hook-checks.sh",
);

const good = (seat) =>
  `ynm hook session-start --namespace seat/${seat} --namespace common=15% --namespace "user/$(id -un)=10%"`;
const HOOKS = "memory hook namespace";
const LOAD = "memory load list";
const SIZE = "memory size";
const NAME = "wheelhouse name";
// wheelhouse.json: no file, and each way a wake mode is chosen.
const MODES = [
  undefined,
  { wake: "full" },
  { wake: "brief" },
  { wake: "full", seat_wake: { wick: "brief" } },
];

// commands: per harness, its session-start commands; profiles: per harness, a profile's.
function check({
  commands = {},
  profiles = {},
  config = { context: { size: "medium" } },
  conf,
  desk = "hq",
  labels = {},
} = {}) {
  const wh = mkdtempSync(join(tmpdir(), "wheelhouse-ynm-hooks-"));
  const write = (rel, value) => {
    mkdirSync(dirname(join(wh, rel)), { recursive: true });
    writeFileSync(join(wh, rel), typeof value === "string" ? value : JSON.stringify(value));
  };
  const hooks = (list) => ({ on_session_start: list.map((command) => ({ command })) });
  // trial is a seat on trial: a harness with no roster entry.
  for (const seat of ["hq", "eno", "wick", "trial"]) {
    const base = seat === "hq" ? "" : `harnesses/${seat}/`;
    const manifest = { hooks: hooks(commands[seat] ?? [good(seat)]) };
    const label = seat in labels ? labels[seat] : "house";
    if (label) manifest.labels = { wheelhouse: label };
    if (seat === "hq") {
      manifest.name = desk;
    } else {
      manifest.name = seat;
      write(`${base}AGENTS.md`, "# seat\n");
    }
    if (profiles[seat]) manifest.profiles = { retro: { hooks: hooks(profiles[seat]) } };
    write(`${base}.agents/harness/plugin.json`, manifest);
  }
  write(".agents/skills/roster/assets/roster.json", {
    seats: [
      { command: "hq", harness: "." },
      { command: "eno", harness: "harnesses/eno" },
      { command: "wick", harness: "harnesses/wick" },
    ],
  });
  if (config) write(".ynm/config.json", config);
  if (conf) write("wheelhouse.json", conf);
  try {
    const out = spawnSync("bash", [script, "--dir", wh], { encoding: "utf8" });
    assert.equal(out.status, 0, out.stderr);
    const checks = JSON.parse(out.stdout);
    const by = (n) => checks.find((c) => c.name === n);
    return { checks, by, bad: checks.filter((c) => !c.ok).map((c) => c.name) };
  } finally {
    rmSync(wh, { recursive: true, force: true });
  }
}

test("a Wheelhouse set up right passes every check, in every wake mode", () => {
  for (const conf of MODES) assert.deepEqual(check({ conf }).bad, [], JSON.stringify(conf));
});

test("a ynm start hook with no namespace is an error, alone, wrapped, in a profile or beside a good one", () => {
  const planted = [
    { commands: { wick: ["ynm hook session-start"] } },
    { commands: { wick: [good("wick"), "ynm hook session-start"] } },
    { commands: { wick: [`${good("wick")}; ynm hook session-start || true`] } },
    { profiles: { wick: ["ynm hook session-start"] } },
    { commands: { hq: ["ynm hook session-start --memory small"] } },
    { commands: { trial: ["ynm hook session-start"] } },
  ];
  for (const conf of MODES) {
    for (const plant of planted) {
      const c = check({ ...plant, conf }).by(HOOKS);
      const seat = Object.keys(plant.commands ?? plant.profiles)[0];
      assert.equal(c.ok, false, JSON.stringify(plant));
      assert.equal(c.level, "error");
      assert.match(c.detail, new RegExp(`: ${seat}$`));
      assert.match(c.fix, /--namespace seat\/<command>/);
    }
  }
});

test("a load list without the seat's own namespace, or with another seat's, is an error", () => {
  const cases = [
    [["ynm hook session-start --namespace common=15%"], /own namespace.*: wick/],
    [[], /own namespace.*: wick/],
    [[good("eno")], /own namespace.*wick.*another seat's notes: wick \(loads seat\/eno\)/],
    [[`${good("wick")} --namespace seat/eno=5%`], /another seat's notes: wick \(loads seat\/eno\)/],
    [[`${good("wick")} --namespace=seat`], /another seat's notes: wick \(loads seat\)/],
  ];
  for (const conf of MODES) {
    for (const [wick, want] of cases) {
      const c = check({ commands: { wick }, conf }).by(LOAD);
      assert.equal(c.level, "error", JSON.stringify(wick));
      assert.match(c.detail, want);
    }
  }
});

test("no common or user namespace, or a second hook, is a warning", () => {
  for (const wick of [
    ["ynm hook session-start --namespace seat/wick --namespace user=10%"],
    ["ynm hook session-start --namespace seat/wick --namespace common=15%"],
    [good("wick"), good("wick")],
  ]) {
    const c = check({ commands: { wick } }).by(LOAD);
    assert.equal(c.ok, false, JSON.stringify(wick));
    assert.equal(c.level, "warn");
    assert.match(c.detail, /: wick$/);
  }
});

test("no block size, or one ynm does not know, is an error; --memory on every hook will do", () => {
  for (const conf of MODES) {
    for (const config of [null, {}, { context: {} }]) {
      const c = check({ config, conf }).by(SIZE);
      assert.equal(c.level, "error", JSON.stringify(config));
      assert.match(c.detail, /for: hq eno wick trial$/);
    }
  }
  assert.match(check({ config: { context: { size: "huge" } } }).by(SIZE).detail, /huge/);
  const sized = (seat) => [`${good(seat)} --memory small`];
  const all = Object.fromEntries(["hq", "eno", "wick", "trial"].map((s) => [s, sized(s)]));
  assert.equal(check({ config: null, commands: all }).by(SIZE).ok, true);
  assert.match(
    check({ commands: { wick: [`${good("wick")} --memory=big`] } }).by(SIZE).detail,
    /wick \(big\)/,
  );
});

// Each form ends the invocation with something other than a space or the end of the command.
const WRAPPED = [
  "x=$(ynm hook session-start)",
  "(ynm hook session-start)",
  "bash -c 'ynm hook session-start'",
  'sh -c "ynm hook session-start"',
  "ynm hook session-start>&1",
  "ynm hook session-start>/dev/null",
  "x=`ynm hook session-start`",
];

test("a bare hook wrapped, quoted or redirected is found beside a good one", () => {
  for (const command of WRAPPED) {
    const r = check({ commands: { wick: [good("wick"), command] } });
    assert.equal(r.by(HOOKS).ok, false, command);
    assert.match(r.by(HOOKS).detail, /: wick$/, command);
    assert.equal(r.by(LOAD).level, "error", command);
    assert.match(r.by(LOAD).detail, /every seat's notes.*: wick$/, command);
  }
});

test("a wrapped hook that names its namespace passes", () => {
  const own = "ynm hook session-start --namespace common --namespace user --namespace seat/wick";
  for (const command of [`x=$(${own})`, `(${own})`, `bash -c '${own}'`, `${own}>&1`]) {
    assert.deepEqual(check({ commands: { wick: [command] } }).bad, [], command);
  }
});

test("the Wheelhouse's name is the desk's label, not the desk manifest's name", () => {
  const seats = { commands: { gaffer: [good("gaffer")] }, desk: "gaffer" };
  const r = check(seats);
  assert.equal(r.by(NAME).ok, true);
  assert.equal(r.by(NAME).detail, "house");
});

test("a desk with no label, or a harness with a missing or different one, is an error", () => {
  for (const conf of MODES) {
    const cases = [
      [{ hq: null }, /no labels\.wheelhouse/],
      [{ wick: null }, /: wick \(no label\)$/],
      [{ trial: "other" }, /: trial \(other\)$/],
    ];
    for (const [labels, want] of cases) {
      const c = check({ labels, conf }).by(NAME);
      assert.equal(c.level, "error", JSON.stringify(labels));
      assert.match(c.detail, want);
    }
  }
});
