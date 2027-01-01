// Memory isolation from the first session (assistants #620): two new Wheelhouses, set up with the
// plugin's ynm-setup.sh over one personal store, each with a desk and two seats, one seat name used
// in both. Every harness's real session-start command is run against a real ynm, with no model: a
// seat must see its own, common and the user's notes, and no other seat's. A missing ynm fails
// here, it never skips.
//
// A seat saves what it is told to remember at the personal level, so a seat note is planted there, in
// the namespace the ynm server's settings save in. Two Wheelhouses share a seat name and one personal
// store: the Wheelhouse's name in each namespace keeps them apart (assistants #617).
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { dirname, join, relative } from "node:path";
import { after, before, test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const pinned = join(plugin, "sensors", "rules", "includes-pinned.sh");
const setup = join(plugin, "skills", "add-seat", "scripts", "ynm-setup.sh");
const doctor = join(plugin, "skills", "doctor", "scripts", "ynm-hook-checks.sh");
const user = userInfo().username;

const scratch = mkdtempSync(join(tmpdir(), "wheelhouse-ynm-setup-"));
// Nothing of the caller's ynm, git or agent set-up reaches the scratch stores.
const env = Object.fromEntries(
  Object.entries(process.env).filter(([k]) => !/^(YNM|AGENT|GIT|CLAUDE)_/.test(k)),
);
Object.assign(env, {
  HOME: join(scratch, "home"),
  YNM_HOME: join(scratch, "ynm-home"),
  YNH_HOME: join(scratch, "ynh-home"),
  XDG_STATE_HOME: join(scratch, "state"),
  GIT_AUTHOR_NAME: "test",
  GIT_AUTHOR_EMAIL: "test@example.invalid",
  GIT_COMMITTER_NAME: "test",
  GIT_COMMITTER_EMAIL: "test@example.invalid",
});

// ynm's repository is stood in for by a local one, so no test reaches the network.
const releases = join(scratch, "ynm-releases");
const redirect = (to) => ({
  GIT_CONFIG_COUNT: "1",
  GIT_CONFIG_KEY_0: `url.${to}.insteadOf`,
  GIT_CONFIG_VALUE_0: "https://github.com/eyelock/ynm",
});
Object.assign(env, redirect(releases));
let release;

const ynmInclude = (dir) =>
  JSON.parse(readFileSync(manifest(dir), "utf8")).includes.find((i) => i.git.includes("ynm"));

function run(cmd, args, { cwd = scratch, input = "" } = {}) {
  const r = spawnSync(cmd, args, { cwd, env, input, encoding: "utf8", timeout: 60_000 });
  assert.equal(r.status, 0, `${cmd} ${args.join(" ")}: ${r.error?.message ?? r.stderr}`);
  return r.stdout;
}

const manifest = (dir) => join(dir, ".agents", "harness", "plugin.json");
const harness = (wh, seat) => (seat === wh.name ? wh.dir : join(wh.dir, "harnesses", seat));

function writeHarness(wh, seat) {
  const dir = harness(wh, seat);
  mkdirSync(dirname(manifest(dir)), { recursive: true });
  // The wake hook a seat already has, which the set-up must keep.
  const hooks = { on_session_start: [{ command: "true" }] };
  // The desk has the Wheelhouse's name; the set-up gives a seat the desk's.
  const labels = seat === wh.name ? { labels: { wheelhouse: wh.name } } : {};
  writeFileSync(
    manifest(dir),
    `${JSON.stringify({ name: seat, version: "0.1.0", ...labels, hooks })}\n`,
  );
  return dir;
}

function wheelhouse(name, seats) {
  const wh = { name, dir: join(scratch, name), seats: [name, ...seats] };
  mkdirSync(wh.dir, { recursive: true });
  run("git", ["init", "-q", "-b", "main"], { cwd: wh.dir });
  run("git", ["commit", "-q", "--allow-empty", "-m", "init"], { cwd: wh.dir });
  run("ynm", ["init", "--no-clients", "--no-hooks", "--cwd", wh.dir]);
  for (const seat of wh.seats) writeHarness(wh, seat);
  return wh;
}

const setUp = (wh, seat) => JSON.parse(run("bash", [setup], { cwd: harness(wh, seat) }));

// A codeword ends in a full stop, so that no one matches as part of another.
const word = (where, namespace) => `codeword:${where}:${namespace}.`;
const own = (wh, seat) => `wheelhouse/${wh.name}/seat/${seat}`;

function plant(wh, namespace, level, where = wh.name) {
  const out = run("ynm", [
    "remember",
    "--cwd",
    wh.dir,
    "--type",
    "semantic",
    "--namespace",
    namespace,
    "--level",
    level,
    "--content",
    word(where, namespace),
    "--json",
  ]);
  const id = JSON.parse(out).memoryId;
  assert.ok(id, `could not plant in ${namespace}: ${out}`);
  run("ynm", ["annotate", "--cwd", wh.dir, "--memory-id", id, "--pinned"]);
}

function plantSeat(wh, seat) {
  plant(wh, own(wh, seat), "personal");
}

// The harness's own ynm start commands, as its manifest holds them.
const hooks = (wh, seat) =>
  JSON.parse(readFileSync(manifest(harness(wh, seat)), "utf8"))
    .hooks.on_session_start.map((h) => h.command)
    .filter((c) => c.includes("ynm hook session-start"));

function block(wh, command) {
  const input = JSON.stringify({ session_id: "test", cwd: wh.dir });
  const out = run("sh", ["-c", command], { cwd: wh.dir, input });
  return JSON.parse(out).hookSpecificOutput?.additionalContext ?? "";
}

const codewords = (text) => [...new Set(text.match(/codeword:[a-z]+:[^\s.]+\./g) ?? [])].sort();

const shared = (wh) => `wheelhouse/${wh.name}/shared`;

function roundTrip(houses, when) {
  for (const wh of houses) {
    for (const seat of wh.seats) {
      const lines = hooks(wh, seat);
      assert.equal(lines.length, 1, `${when}: ${wh.name}/${seat} start hooks: ${lines}`);
      assert.match(lines[0], new RegExp(`--namespace ${own(wh, seat)} `), `${when}: ${lines[0]}`);
      assert.deepEqual(
        codewords(block(wh, lines[0])),
        [
          word(wh.name, own(wh, seat)),
          word(wh.name, "common"),
          word(wh.name, shared(wh)),
          word("person", `user/${user}`),
        ].sort(),
        `${when}: ${wh.name}/${seat}`,
      );
      // A note saved with no namespace, with the ynm server's settings, is the seat's own.
      const server = JSON.parse(readFileSync(manifest(harness(wh, seat)), "utf8")).mcp_servers.ynm
        .env;
      const saved = JSON.parse(
        run("env", [
          ...Object.entries(server).map(([k, v]) => `${k}=${v}`),
          "ynm",
          "remember",
          "--cwd",
          wh.dir,
          "--type",
          "semantic",
          "--content",
          `saved by ${seat} ${when}`,
          "--json",
        ]),
      );
      assert.equal(saved.namespace, own(wh, seat), `${when}: ${wh.name}/${seat}`);
    }
  }
}

let houses;
before(() => {
  mkdirSync(env.HOME, { recursive: true });
  const version = spawnSync("ynm", ["--version"], { env, encoding: "utf8" });
  assert.equal(version.status, 0, "ynm is not on PATH: these tests need ynm 0.6.7 or later");
  run("ynm", ["init", "--personal"]);
  run("git", ["init", "-q", "-b", "main", releases]);
  run("git", ["commit", "-q", "--allow-empty", "-m", "release"], { cwd: releases });
  const [tag] = version.stdout.match(/\d+\.\d+\.\d+/);
  run("git", ["tag", "-a", `v${tag}`, "-m", "release"], { cwd: releases });
  release = run("git", ["rev-parse", "HEAD"], { cwd: releases }).trim();
  houses = [wheelhouse("hq", ["gore", "dredd"]), wheelhouse("ops", ["gore", "anderson"])];
  for (const wh of houses) {
    for (const seat of wh.seats) plantSeat(wh, seat);
    plant(wh, "common", "distributed");
    plant(wh, shared(wh), "distributed");
  }
  plant(houses[0], `user/${user}`, "personal", "person");
});
after(() => rmSync(scratch, { recursive: true, force: true }));

test("the old set-up, ynm client install ynh alone, shows a seat other seats' notes", () => {
  const old = wheelhouse("old", ["gore", "hershey"]);
  for (const seat of old.seats) plantSeat(old, seat);
  plant(old, "seat/hershey", "distributed");
  run("ynm", ["client", "install", "ynh"], { cwd: harness(old, "gore") });
  const [line] = hooks(old, "gore");
  assert.equal(line, "ynm hook session-start");
  const seen = codewords(block(old, line));
  assert.ok(seen.includes(word("old", "seat/hershey")), `no leak to see: ${seen}`);

  // The set-up script mends that harness.
  plant(old, "common", "distributed");
  plant(old, shared(old), "distributed");
  const results = old.seats.map((seat) => setUp(old, seat));
  assert.deepEqual(results.at(-1).unmoved, [
    { from: "seat/hershey", to: own(old, "hershey"), project: 1, personal: 0 },
  ]);
  roundTrip([old], "mended");
});

test("two new Wheelhouses keep each seat's memory apart, and stay so", () => {
  for (const wh of houses) for (const seat of wh.seats) setUp(wh, seat);
  roundTrip(houses, "first set-up");

  const read = () =>
    houses.flatMap((w) => w.seats.map((s) => readFileSync(manifest(harness(w, s)), "utf8")));
  const first = read();
  for (const wh of houses) {
    for (const seat of wh.seats) assert.equal(setUp(wh, seat).changed, false, `${wh.name}/${seat}`);
    assert.equal(
      JSON.parse(readFileSync(join(wh.dir, ".ynm", "config.json"))).context.size,
      "medium",
    );
  }
  assert.deepEqual(read(), first, "a second run changes nothing");
  roundTrip(houses, "second set-up");

  for (const wh of houses) {
    wh.seats.push("rico");
    writeHarness(wh, "rico");
    plantSeat(wh, "rico");
    setUp(wh, "rico");
  }
  roundTrip(houses, "a seat added");
});

test("the set-up keeps a shared namespace and a chosen size, and drops other seats'", () => {
  const wh = wheelhouse("kept", ["gore"]);
  const config = join(wh.dir, ".ynm", "config.json");
  const json = JSON.parse(readFileSync(config, "utf8"));
  writeFileSync(config, JSON.stringify({ ...json, context: { size: "large" } }));
  const file = manifest(harness(wh, "gore"));
  const m = JSON.parse(readFileSync(file, "utf8"));
  const command =
    'ynm hook session-start --namespace seat --namespace seat/dredd --namespace kept=10% --namespace user/other --namespace "user/$(id -un)=10%" --namespace roadmap --namespace team --namespace wheelhouse --namespace wheelhouse/other/shared';
  m.profiles = { retro: { hooks: { on_session_start: [{ command: "ynm hook session-start" }] } } };
  m.hooks.on_session_start.push({ command });
  writeFileSync(file, JSON.stringify(m));

  const out = setUp(wh, "gore");
  assert.equal(out.size, "large");
  const load = [
    "wheelhouse/kept/seat/gore",
    "common=15%",
    "wheelhouse/kept/shared=10%",
    "wheelhouse/kept/roadmap",
    "team",
    "@me=10%",
  ];
  assert.deepEqual(hooks(wh, "gore"), [
    `YNM_NAMESPACE=${load[0]} YNM_CONTEXT_NAMESPACES=${load} ynm hook session-start ${load.map((n) => `--namespace ${n}`).join(" ")}`,
  ]);
  const after = JSON.parse(readFileSync(file, "utf8"));
  assert.deepEqual(after.profiles.retro.hooks.on_session_start, []);
  assert.equal(after.hooks.on_session_start[0].command, "true");
});

test("the set-up refuses a desk with no name, and gives a seat the desk's", () => {
  const wh = wheelhouse("named", ["gore"]);
  assert.equal(setUp(wh, "gore").seat, "gore");
  assert.equal(
    JSON.parse(readFileSync(manifest(harness(wh, "gore")), "utf8")).labels.wheelhouse,
    "named",
  );

  writeFileSync(manifest(wh.dir), JSON.stringify({ name: "named" }));
  const file = manifest(harness(wh, "gore"));
  const text = readFileSync(file, "utf8");
  const refused = spawnSync("bash", [setup], { cwd: harness(wh, "gore"), env, encoding: "utf8" });
  assert.equal(refused.status, 2, refused.stderr);
  assert.match(refused.stderr, /labels/);
  assert.equal(readFileSync(file, "utf8"), text, "nothing changed");
});

test("the set-up refuses a wrapped ynm hook and an old ynm, changing nothing", () => {
  const wh = wheelhouse("no", []);
  const file = manifest(wh.dir);
  const text = JSON.stringify({
    name: "no",
    labels: { wheelhouse: "no" },
    hooks: { on_session_start: [{ command: "ynm hook session-start; echo hello" }] },
  });
  writeFileSync(file, text);
  const wrapped = spawnSync("bash", [setup], { cwd: wh.dir, env, encoding: "utf8" });
  assert.equal(wrapped.status, 1, wrapped.stderr);
  assert.equal(readFileSync(file, "utf8"), text);

  const bin = join(scratch, "old-bin");
  mkdirSync(bin);
  writeFileSync(join(bin, "ynm"), "#!/bin/sh\necho '@ynm/cli/0.6.6 test'\n", { mode: 0o755 });
  const old = spawnSync("bash", [setup], {
    cwd: wh.dir,
    env: { ...env, PATH: `${bin}:${env.PATH}` },
    encoding: "utf8",
  });
  assert.equal(old.status, 3, old.stderr);
  assert.match(old.stderr, /older than 0\.8\.0/);
  assert.equal(readFileSync(file, "utf8"), text);
});

test("the set-up pins an unpinned ynm include, keeps a ref, and says so when it cannot", () => {
  const wh = wheelhouse("pins", []);
  setUp(wh, "pins");
  assert.equal(ynmInclude(wh.dir).ref, release, "the tag's commit, not the tag object");
  run("bash", [pinned], { cwd: wh.dir });
  assert.equal(setUp(wh, "pins").changed, false);

  const file = manifest(wh.dir);
  const m = JSON.parse(readFileSync(file, "utf8"));
  const kept = "1".repeat(40);
  for (const i of m.includes) i.ref = kept;
  writeFileSync(file, JSON.stringify(m));
  setUp(wh, "pins");
  assert.equal(ynmInclude(wh.dir).ref, kept);

  for (const i of m.includes) delete i.ref;
  writeFileSync(file, JSON.stringify(m));
  const offline = spawnSync("bash", [setup], {
    cwd: wh.dir,
    env: { ...env, ...redirect(join(scratch, "nowhere")) },
    encoding: "utf8",
  });
  assert.equal(offline.status, 0, offline.stderr);
  assert.equal(ynmInclude(wh.dir).ref, undefined);
  assert.match(offline.stderr, /could not be read[^\n]*"ref": "<full commit SHA/);
});

test("the doctor finds a hand-edited load list, and the set-up mends it", () => {
  const wh = wheelhouse("edited", []);
  setUp(wh, "edited");
  const file = manifest(wh.dir);
  const m = JSON.parse(readFileSync(file, "utf8"));
  m.mcp_servers.ynm.env.YNM_CONTEXT_NAMESPACES += ",team";
  writeFileSync(file, JSON.stringify(m));
  const differs = () =>
    JSON.parse(run("bash", [doctor, "--dir", wh.dir])).find(
      (c) => c.name === "memory flags and settings",
    );
  assert.equal(differs().ok, false);
  setUp(wh, "edited");
  assert.equal(differs().ok, true, differs().detail);
});

// What the plugin tells a reader or a seat to do: skills, templates, its README and the docs.
function texts(dir) {
  return readdirSync(dir, { withFileTypes: true, recursive: true })
    .filter((e) => e.isFile() && /\.(md|json)$/.test(e.name))
    .map((e) => join(e.parentPath ?? e.path, e.name))
    .filter((f) => !/(^|\/)(node_modules|evals|fixtures)\/|CHANGELOG\.md$|\/diataxis\//.test(f));
}

/** Lines that would leave a harness loading every seat's notes. */
export function unsafe(text) {
  const bare = text.split("\n").filter((l) => /ynm hook session-start(?!\s+--namespace)/.test(l));
  // `ynm client install ynh` may be named only to say not to run it.
  const install = text
    .split(/\n\s*\n/)
    .filter((p) => p.includes("ynm client install ynh") && !/\b(never|don't)\b/i.test(p));
  return [...bare, ...install];
}

test("no skill, template or doc gives a ynm start hook with no namespace", () => {
  assert.equal(unsafe("run `ynm client install ynh` in the harness").length, 1);
  assert.equal(unsafe('"command": "ynm hook session-start"').length, 1);
  const docs = join(plugin, "..", "..", "docs", "wheelhouse");
  const found = [...texts(plugin), ...texts(docs)].flatMap((f) =>
    unsafe(readFileSync(f, "utf8")).map((l) => `${relative(join(plugin, "..", ".."), f)}: ${l}`),
  );
  assert.deepEqual(found, []);
});
