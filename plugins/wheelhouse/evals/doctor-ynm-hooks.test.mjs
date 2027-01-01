// The doctor reports each fault in what a harness loads from ynm at session start (ynm-hook-checks.sh): a
// hook with no namespace (even beside a correct one), a wrong load list, no block size and a missing or
// differing Wheelhouse name, in every wake mode. Each case plants one fault in a scratch Wheelhouse and runs the real script.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "../skills/doctor/scripts/ynm-hook-checks.sh",
);

const own = (seat) => `wheelhouse/house/seat/${seat}`;
const loadList = (seat) => [own(seat), "common=15%", "wheelhouse/house/shared=10%", "@me=10%"];
const settings = (seat) =>
  `YNM_NAMESPACE=${own(seat)} YNM_CONTEXT_NAMESPACES=${loadList(seat).join(",")}`;
const flags = (list) => list.map((n) => `--namespace ${n}`).join(" ");
const good = (seat) => `${settings(seat)} ynm hook session-start ${flags(loadList(seat))}`;
const server = (seat) => ({
  ynm: { env: { YNM_NAMESPACE: own(seat), YNM_CONTEXT_NAMESPACES: loadList(seat).join(",") } },
});
const HOOKS = "memory hook namespace";
const LOAD = "memory load list";
const SIZE = "memory size";
const NAME = "wheelhouse name";
const SAVE = "memory save namespace";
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
  manifests = {},
  moves = [],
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
    const manifest = { hooks: hooks(commands[seat] ?? [good(seat)]), mcp_servers: server(seat) };
    const label = seat in labels ? labels[seat] : "house";
    if (label) manifest.labels = { wheelhouse: label };
    if (seat === "hq") {
      manifest.name = desk;
    } else {
      manifest.name = seat;
      write(`${base}AGENTS.md`, "# seat\n");
    }
    if (profiles[seat]) manifest.profiles = { retro: { hooks: hooks(profiles[seat]) } };
    write(`${base}.agents/harness/plugin.json`, { ...manifest, ...manifests[seat] });
  }
  write(".agents/skills/roster/assets/roster.json", {
    seats: [
      { command: "hq", harness: "." },
      { command: "eno", harness: "harnesses/eno" },
      { command: "wick", harness: "harnesses/wick" },
    ],
  });
  if (config) write(".ynm/config.json", config);
  // `ynm move` without --yes, the only ynm command the script runs: what is under the old root asked about.
  write(
    "bin/ynm",
    `#!/usr/bin/env bash
case "$*" in *--yes*) exit 1 ;; esac
jq -c --arg from "$2" '{mounts: [{level: "distributed", namespaces: [.[] | select(.level != "personal") | select(.from == $from or (.from | startswith($from + "/")))]}, {level: "personal", namespaces: [.[] | select(.level == "personal") | select(.from == $from or (.from | startswith($from + "/")))]}]}' <<'JSON'
${JSON.stringify(moves)}
JSON
`,
  );
  chmodSync(join(wh, "bin", "ynm"), 0o755);
  if (conf) write("wheelhouse.json", conf);
  try {
    const out = spawnSync("bash", [script, "--dir", wh], {
      encoding: "utf8",
      env: { ...process.env, PATH: `${join(wh, "bin")}:${process.env.PATH}` },
    });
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
      assert.match(c.fix, /--namespace wheelhouse\/house\/seat\/<command>/);
    }
  }
});

test("a load list without the seat's own namespace, or with another seat's, is an error", () => {
  const cases = [
    [["ynm hook session-start --namespace common=15%"], /own namespace.*: wick/],
    [[], /own namespace.*: wick/],
    [
      [good("eno")],
      /own namespace.*wick.*another seat's notes: wick \(loads wheelhouse\/house\/seat\/eno/,
    ],
    [
      [`${good("wick")} --namespace ${own("eno")}=5%`],
      /another seat's notes: wick \(loads wheelhouse\/house\/seat\/eno\)/,
    ],
    [[`${good("wick")} --namespace=seat`], /wick \(loads seat\)/],
    [[`${good("wick")} --namespace=wheelhouse`], /wick \(loads wheelhouse\)/],
    [[`${good("wick")} --namespace=wheelhouse/house`], /wick \(loads wheelhouse\/house\)/],
    [
      [`${good("wick")} --namespace wheelhouse/other/seat/wick`],
      /wick \(loads wheelhouse\/other\/seat\/wick\)/,
    ],
    [[`${good("wick")} --namespace seat/wick`], /from before 0\.6\.0: wick \(seat\/wick\)/],
  ];
  for (const conf of MODES) {
    for (const [wick, want] of cases) {
      const c = check({ commands: { wick }, conf }).by(LOAD);
      assert.equal(c.level, "error", JSON.stringify(wick));
      assert.match(c.detail, want);
    }
  }
});

test("a missing shared or own-user namespace, a user/ one or a second hook is a warning", () => {
  const without = (drop) =>
    `${settings("wick")} ynm hook session-start ${flags(loadList("wick").filter((n) => !n.startsWith(drop)))}`;
  for (const wick of [
    [without("common")],
    [without("wheelhouse/house/shared")],
    [without("@me")],
    [`${without("@me")} --namespace user=10%`],
    [`${good("wick")} --namespace user/other`],
    [good("wick"), good("wick")],
  ]) {
    const c = check({ commands: { wick } }).by(LOAD);
    assert.equal(c.ok, false, JSON.stringify(wick));
    assert.equal(c.level, "warn");
    assert.match(c.detail, /: wick( \([^)]*\))?$/);
  }
});

test("a harness that does not set where it saves is an error", () => {
  const plain = `ynm hook session-start ${flags(loadList("wick"))}`;
  const cases = [
    [{ commands: { wick: [plain] } }, /wick \(hook line\)$/],
    [{ manifests: { wick: { mcp_servers: { ynm: {} } } } }, /wick \(ynm server\)$/],
    [{ manifests: { wick: { mcp_servers: server("eno") } } }, /wick \(ynm server\)$/],
    [
      { manifests: { wick: { env_passthrough: ["YNM_HOME", "YNM_NAMESPACE"] } } },
      /wick \(env_passthrough lists YNM_NAMESPACE\)$/,
    ],
  ];
  for (const [plant, want] of cases) {
    const c = check(plant).by(SAVE);
    assert.equal(c.level, "error", JSON.stringify(plant));
    assert.match(c.detail, want);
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

test("a wrapped hook that names its namespaces and settings passes", () => {
  const line = good("wick");
  for (const command of [`x=$(${line})`, `(${line})`, `bash -c '${line}'`, `${line}>&1`]) {
    assert.deepEqual(check({ commands: { wick: [command] } }).bad, [], command);
  }
});

test("the Wheelhouse's name is the desk's label, not the desk manifest's name", () => {
  const seats = { desk: "gaffer" };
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

test("notes still under a seat's old name are an error, with the move that mends it", () => {
  const moves = [
    { from: "seat/wick", to: "wheelhouse/house/seat/wick", memories: 3 },
    // Another Wheelhouse's seat in the shared personal store is not this one's to move. In this
    // project's store every seat is this Wheelhouse's, a dropped one too.
    { from: "seat/stranger", to: "wheelhouse/house/seat/stranger", memories: 9, level: "personal" },
    { from: "seat/dropped", to: "wheelhouse/house/seat/dropped", memories: 2 },
  ];
  const c = check({ moves }).by("memory old names");
  assert.equal(c.level, "error");
  assert.match(c.detail, /seat\/wick \(3 shared, 0 personal\)/);
  assert.match(c.detail, /seat\/dropped \(2 shared, 0 personal\)/);
  assert.doesNotMatch(c.detail, /stranger/);
  assert.match(c.fix, /ynm move seat\/wick wheelhouse\/house\/seat\/wick --merge --yes/);
});

test("hook flags and YNM_CONTEXT_NAMESPACES naming different lists are an error", () => {
  const edited = [...loadList("wick"), "team"];
  const inHook = check({
    commands: { wick: [`${settings("wick")} ynm hook session-start ${flags(edited)}`] },
  }).by("memory flags and settings");
  assert.equal(inHook.level, "error");
  assert.match(inHook.detail, /: wick \(hook line, ynm server\)$/);
  assert.match(inHook.fix, /ynm-setup\.sh/);

  const env = { YNM_NAMESPACE: own("wick"), YNM_CONTEXT_NAMESPACES: edited.join(",") };
  const inServer = check({ manifests: { wick: { mcp_servers: { ynm: { env } } } } }).by(
    "memory flags and settings",
  );
  assert.equal(inServer.ok, false);
  assert.match(inServer.detail, /: wick \(ynm server\)$/);
});
