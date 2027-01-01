// The rule sensors (sensors/rules/*.sh): each passes on the clean fixture and fails on its own tripping
// fixture, offline and with no ynh on the PATH, and the plugin's manifest declares each as a blocking
// command sensor whose reference is that tripping fixture. Cases past the fixtures copy the clean
// Wheelhouse into a scratch directory, break one thing and run the real script there.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  appendFileSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const rules = join(plugin, "sensors", "rules");
const fixtures = join(plugin, "sensors", "fixtures");

const SENSORS = [
  "includes-pinned",
  "references-exist",
  "roster-consistent",
  "no-forked-scripts",
  "work-in-beads",
  "seat-skills-match-role",
  "facts-single-source",
  "charter-dupes",
  "prose-budget",
  "guards-not-relaxed",
  "memory-isolation",
];

// guards-not-relaxed reports a guard left in log mode and does not block; prose-budget counts.
const TOLERANCE = { "guards-not-relaxed": "advisory" };
const RATCHET = { "prose-budget": "count" };

// A PATH that holds bash, jq and the coreutils the scripts use and nothing else, so no ynh, ynm, bd or gh.
function bareBin() {
  const bin = mkdtempSync(join(tmpdir(), "sensor-bin-"));
  for (const tool of [
    "bash",
    "jq",
    "grep",
    "sed",
    "sort",
    "tr",
    "dirname",
    "basename",
    "head",
    "cat",
    "wc",
    "awk",
    "paste",
  ]) {
    const found = spawnSync("/usr/bin/env", ["bash", "-c", `command -v ${tool}`], {
      encoding: "utf8",
    }).stdout.trim();
    if (found) symlinkSync(found, join(bin, tool));
  }
  return bin;
}
const bin = bareBin();

function run(sensor, cwd) {
  const r = spawnSync(join(rules, `${sensor}.sh`), [], {
    cwd,
    encoding: "utf8",
    // memory-isolation runs the real ynm, so it needs the whole PATH; it makes its own scratch HOME.
    env: { PATH: sensor === "memory-isolation" ? process.env.PATH : bin, HOME: tmpdir() },
  });
  return { code: r.status, out: r.stdout + r.stderr };
}

function scratch() {
  const dir = mkdtempSync(join(tmpdir(), "sensor-wheelhouse-"));
  cpSync(join(fixtures, "clean"), dir, { recursive: true });
  return dir;
}

function edit(dir, file, fn) {
  const path = join(dir, file);
  writeFileSync(path, fn(readFileSync(path, "utf8")));
}

test("the plugin declares each rule sensor as a command sensor with a tripping fixture", () => {
  const manifest = JSON.parse(
    readFileSync(join(plugin, ".agents", "harness", "plugin.json"), "utf8"),
  );
  for (const name of SENSORS) assert.ok(name in manifest.sensors, `${name} is declared`);
  for (const name of SENSORS) {
    const s = manifest.sensors[name];
    assert.equal(s.tolerance, TOLERANCE[name] ?? "blocking", name);
    assert.equal(s.ratchet, RATCHET[name], name);
    assert.equal(s.source.command, `"$YNH_HARNESS_DIR/sensors/rules/${name}.sh"`);
    assert.deepEqual(s.reference, {
      path: `sensors/fixtures/${name}`,
      expect: "fail",
    });
    assert.ok(existsSync(join(rules, `${name}.sh`)), `${name}.sh exists`);
  }
});

test("every script under sensors/rules is a declared sensor", () => {
  assert.deepEqual(
    readdirSync(rules)
      .filter((f) => f.endsWith(".sh"))
      .map((f) => f.replace(/\.sh$/, ""))
      .sort(),
    [...SENSORS].sort(),
  );
});

for (const name of SENSORS) {
  test(`${name}.sh passes on the clean fixture, with no output`, () => {
    const r = run(name, join(fixtures, "clean"));
    assert.equal(r.code, 0, r.out);
    assert.equal(r.out, "");
  });

  test(`${name}.sh fails on its tripping fixture, one line per violation`, () => {
    const r = run(name, join(fixtures, name));
    assert.equal(r.code, 1, r.out);
    assert.ok(r.out.trim().split("\n").length >= 1);
    assert.match(r.out, /Fix:/);
  });
}

test("includes-pinned.sh names the manifest and the include, and leaves local and pinned includes alone", () => {
  const r = run("includes-pinned", join(fixtures, "includes-pinned"));
  assert.match(
    r.out,
    /^\.agents\/harness\/plugin\.json: the include https:\/\/github\.com\/example\/plugin has no ref/,
  );
  const dir = scratch();
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace("../..", "/somewhere/else"),
  );
  assert.equal(run("includes-pinned", dir).code, 0);
  rmSync(dir, { recursive: true });
});

test("includes-pinned.sh also reads a seat's delegates and the desk's own includes", () => {
  const dir = scratch();
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace(
      '"includes": [',
      '"delegates_to": [{ "git": "https://github.com/example/other" }], "includes": [',
    ),
  );
  const r = run("includes-pinned", dir);
  assert.equal(r.code, 1);
  assert.match(
    r.out,
    /harnesses\/eno\/.*the delegate https:\/\/github\.com\/example\/other has no ref/,
  );
  rmSync(dir, { recursive: true });
});

test("includes-pinned.sh reports a manifest that is not JSON", () => {
  const dir = scratch();
  writeFileSync(join(dir, "harnesses/eno/.agents/harness/plugin.json"), "{not json");
  const r = run("includes-pinned", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /not readable JSON/);
  rmSync(dir, { recursive: true });
});

test("references-exist.sh names the file, the line and the missing path", () => {
  const r = run("references-exist", join(fixtures, "references-exist"));
  assert.match(
    r.out,
    /^harnesses\/eno\/AGENTS\.md:\d+: names the path scripts\/missing-script\.sh/,
  );
});

test("references-exist.sh flags a missing skill and a seat that is not in the roster", () => {
  const dir = scratch();
  appendFileSync(
    join(dir, "harnesses/eno/AGENTS.md"),
    "\nRun the ghost-town skill, then `bd update --actor nobody`.\n",
  );
  const r = run("references-exist", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /names the skill ghost-town/);
  assert.match(r.out, /names the seat or human nobody/);
  rmSync(dir, { recursive: true });
});

test("references-exist.sh accepts a skill of the plugin, a placeholder, another checkout and a fenced block", () => {
  const dir = scratch();
  appendFileSync(
    join(dir, "harnesses/eno/AGENTS.md"),
    [
      "",
      "Use the wake skill and the work-graph skill; keep notes in `seat/eno`.",
      "Open `harnesses/<command>/AGENTS.md`, see `../ynh/docs/x.md` and `/Users/someone/open-pr.sh`.",
      "```",
      "`scripts/not-read-inside-a-fence.sh`",
      "```",
      "",
    ].join("\n"),
  );
  const r = run("references-exist", dir);
  assert.equal(r.code, 0, r.out);
  rmSync(dir, { recursive: true });
});

test("references-exist.sh accepts a skill picked by a manifest and a skill folder of the Wheelhouse", () => {
  const dir = scratch();
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace('"skills/seat-conduct"]', '"skills/seat-conduct", "skills/ynm-memory"]'),
  );
  appendFileSync(join(dir, "AGENTS.md"), "\nSee the ynm-memory skill and the roster skill.\n");
  assert.equal(run("references-exist", dir).code, 0);
  rmSync(dir, { recursive: true });
});

test("roster-consistent.sh names the folder with no roster entry", () => {
  const r = run("roster-consistent", join(fixtures, "roster-consistent"));
  assert.match(r.out, /^harnesses\/wick: no seat in the roster has this harness/m);
});

test("roster-consistent.sh flags a roster seat with no folder, a stray delegate and a seat not started by its name", () => {
  const dir = scratch();
  edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
    t.replace(
      '{ "name": "Eno"',
      '{ "name": "Ghost", "group": "crew", "command": "ghost", "harness": "harnesses/ghost" },\n    { "name": "Eno"',
    ),
  );
  edit(dir, ".agents/harness/plugin.json", (t) =>
    t.replace(
      '"path": "harnesses/eno" }',
      '"path": "harnesses/eno" }, { "git": ".", "path": "harnesses/lost" }',
    ),
  );
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace("--seat eno ", "--seat someone-else "),
  );
  const r = run("roster-consistent", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /seat ghost names harness harnesses\/ghost/);
  assert.match(r.out, /delegate harnesses\/lost is no roster seat's harness/);
  assert.match(r.out, /seats wired: .*eno/);
  rmSync(dir, { recursive: true });
});

test("roster-consistent.sh requires exactly one default human", () => {
  for (const [humans, expected] of [
    ['[{ "name": "A", "command": "a" }]', /default human: the roster has no default human/],
    [
      '[{ "name": "A", "command": "a", "default": true }, { "name": "B", "command": "b", "default": true }]',
      /default human: the roster has 2 default humans/,
    ],
  ]) {
    const dir = scratch();
    edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
      t.replace(/"humans": \[.*\]/, `"humans": ${humans}`),
    );
    const r = run("roster-consistent", dir);
    assert.equal(r.code, 1);
    assert.match(r.out, expected);
    rmSync(dir, { recursive: true });
  }
});

test("roster-consistent.sh flags a charter whose heading, identity line or byline names another seat", () => {
  const dir = scratch();
  edit(dir, "harnesses/eno/AGENTS.md", (t) =>
    t
      .replace("# Eno", "# Enoch")
      .replace("You are Eno, the eno seat", "You are Eno, the enoch seat"),
  );
  appendFileSync(join(dir, "harnesses/eno/AGENTS.md"), "\nSign `**Hq** · fixture seat`.\n");
  appendFileSync(join(dir, "AGENTS.md"), "\nSign `**Nobody** · fixture seat`.\n");
  const r = run("roster-consistent", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /heading is "Enoch", but the roster names this seat Eno/);
  assert.match(r.out, /says "You are Eno, the enoch seat", but the roster has Eno, command eno/);
  assert.match(r.out, /byline names Hq, but this is Eno's charter/);
  assert.match(r.out, /AGENTS\.md: byline names Nobody, who is no seat in the roster/);
  rmSync(dir, { recursive: true });
});

test("roster-consistent.sh says so when there is no roster", () => {
  const dir = scratch();
  rmSync(join(dir, ".agents/skills/roster/assets/roster.json"));
  const r = run("roster-consistent", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /no readable roster/);
  rmSync(dir, { recursive: true });
});

test("no-forked-scripts.sh lists each copy of a plugin script", () => {
  const dir = scratch();
  mkdirSync(join(dir, "scripts"));
  for (const f of ["wake.sh", "memory.sh", "own-script.sh"])
    writeFileSync(join(dir, "scripts", f), "#!/bin/sh\n");
  const r = run("no-forked-scripts", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /scripts\/wake\.sh/);
  assert.match(r.out, /scripts\/memory\.sh/);
  assert.doesNotMatch(r.out, /own-script/);
  rmSync(dir, { recursive: true });
});

test("work-in-beads.sh fails with no work graph, and on each piece of Beads' own agent setup", () => {
  const none = scratch();
  rmSync(join(none, ".beads"), { recursive: true });
  const r = run("work-in-beads", none);
  assert.equal(r.code, 1);
  assert.match(r.out, /no \.beads\//);
  rmSync(none, { recursive: true });

  for (const [file, text] of [
    [".claude/settings.json", '{"hooks": "bd prime"}'],
    [".cursor/rules/beads.mdc", "beads"],
  ]) {
    const dir = scratch();
    mkdirSync(dirname(join(dir, file)), { recursive: true });
    writeFileSync(join(dir, file), text);
    const t = run("work-in-beads", dir);
    assert.equal(t.code, 1, file);
    assert.match(t.out, /Beads' own agent setup is present/);
    rmSync(dir, { recursive: true });
  }
});

test("seat-skills-match-role.sh names the seat, its group and the skill, and reads only a pick", () => {
  const r = run("seat-skills-match-role", join(fixtures, "seat-skills-match-role"));
  assert.match(
    r.out,
    /^harnesses\/wren\/\.agents\/harness\/plugin\.json: wren \(workers\) picks the skill add-seat/,
  );
  assert.equal(r.out.trim().split("\n").length, 1, "work-graph is on the workers' list");
  const dir = scratch();
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace('"pick": ["skills/roster"]', '"pick": []'),
  );
  assert.equal(run("seat-skills-match-role", dir).code, 0);
  rmSync(dir, { recursive: true });
});

test("seat-skills-match-role.sh takes a seat's own skills, skips a group with no list and a roster with none", () => {
  const dir = scratch();
  edit(dir, "harnesses/eno/.agents/harness/plugin.json", (t) =>
    t.replace('"skills/seat-conduct"]', '"skills/seat-conduct", "skills/vet-skill"]'),
  );
  assert.equal(run("seat-skills-match-role", dir).code, 1);
  edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
    t.replace('"command": "eno",', '"command": "eno", "skills": ["vet-skill"],'),
  );
  assert.equal(run("seat-skills-match-role", dir).code, 0);
  edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
    t
      .replace('"skills": ["vet-skill"],', "")
      .replace('"crew": ["roster", "seat-conduct", "wake"],', ""),
  );
  assert.equal(run("seat-skills-match-role", dir).code, 0, "no list for crew, so not checked");
  edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
    t.replace(/,\s*"skills": \{[\s\S]*\}\s*\}\s*$/, "}"),
  );
  assert.equal(run("seat-skills-match-role", dir).code, 0, "no skills in the roster");
  rmSync(dir, { recursive: true });
});

test("seat-skills-match-role.sh rejects a malformed skills key and a manifest that is not JSON", () => {
  const dir = scratch();
  edit(dir, ".agents/skills/roster/assets/roster.json", (t) =>
    t.replace('"groups": {', '"groups": ["x"], "other": {'),
  );
  const r = run("seat-skills-match-role", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /skills must be an object with groups/);
  rmSync(dir, { recursive: true });
  const bad = scratch();
  writeFileSync(join(bad, "harnesses/eno/.agents/harness/plugin.json"), "{not json");
  const b = run("seat-skills-match-role", bad);
  assert.equal(b.code, 1);
  assert.match(b.out, /not readable JSON/);
  rmSync(bad, { recursive: true });
});

test("facts-single-source.sh names the file and line, and catches a count however it is worded", () => {
  const r = run("facts-single-source", join(fixtures, "facts-single-source"));
  assert.match(
    r.out,
    /^harnesses\/eno\/AGENTS\.md:5: states a count of the sanctioned --force cases/,
  );
  for (const text of [
    "Exactly four sanctioned uses of `--force`.",
    "There are 3 sanctioned cases.",
    "One of the two sanctioned exceptions.",
  ]) {
    const dir = scratch();
    appendFileSync(join(dir, "AGENTS.md"), `\n${text}\n`);
    const t = run("facts-single-source", dir);
    assert.equal(t.code, 1, text);
    assert.match(t.out, /^AGENTS\.md:\d+: states a count/, text);
    rmSync(dir, { recursive: true });
  }
});

test("facts-single-source.sh catches a case's wording, leaves a pointer and a fenced block alone, and holds nothing without sanctioned_force", () => {
  const dir = scratch();
  appendFileSync(
    join(dir, "AGENTS.md"),
    "\nThe Review-Fix bead held by its author is closed by force.\n",
  );
  const r = run("facts-single-source", dir);
  assert.equal(r.code, 1);
  assert.match(r.out, /restates the sanctioned --force case "review-fix bead held by its author"/);
  rmSync(dir, { recursive: true });

  const ok = scratch();
  appendFileSync(
    join(ok, "AGENTS.md"),
    "\nThe `--force` cases are listed in `sanctioned_force`; sanctioned by the roster.\n```\none of the two sanctioned uses\n```\n",
  );
  assert.equal(run("facts-single-source", ok).code, 0);
  rmSync(join(ok, "wheelhouse.json"));
  appendFileSync(join(ok, "AGENTS.md"), "\nOne of the two sanctioned uses.\n");
  assert.equal(run("facts-single-source", ok).code, 0, "nothing held, nothing restated");
  rmSync(ok, { recursive: true });
});

test("prose-budget.sh counts the constitution and each charter, passes at the budget and skips an unset one", () => {
  const r = run("prose-budget", join(fixtures, "prose-budget"));
  assert.match(r.out, /^harnesses\/eno\/AGENTS\.md: 36 words, over its budget of 35/);
  const dir = scratch();
  appendFileSync(join(dir, "AGENTS.md"), "\nOne more word.\n");
  const t = run("prose-budget", dir);
  assert.equal(t.code, 1);
  assert.match(t.out, /^AGENTS\.md: 35 words, over its budget of 32 \(constitution_words/);
  edit(dir, "wheelhouse.json", (x) => x.replace('"constitution_words": 32, ', ""));
  assert.equal(run("prose-budget", dir).code, 0, "no budget set, not checked");
  rmSync(join(dir, "wheelhouse.json"));
  assert.equal(run("prose-budget", dir).code, 0, "no wheelhouse.json, nothing to check against");
  rmSync(dir, { recursive: true });
});

test("guards-not-relaxed.sh reports guards.mode log and each override in log mode", () => {
  const r = run("guards-not-relaxed", join(fixtures, "guards-not-relaxed"));
  assert.match(r.out, /^wheelhouse\.json: the force guard is in log mode/);
  const dir = scratch();
  edit(dir, "wheelhouse.json", (t) =>
    t.replace(
      '"mode": "block", "overrides": {}',
      '"mode": "log", "overrides": { "outward": "log", "pr": "log" }',
    ),
  );
  const t = run("guards-not-relaxed", dir);
  assert.equal(t.code, 1);
  assert.equal(t.out.trim().split("\n").length, 3);
  assert.match(t.out, /guards\.mode is "log"/);
  rmSync(join(dir, "wheelhouse.json"));
  assert.equal(run("guards-not-relaxed", dir).code, 0, "no wheelhouse.json means block");
  rmSync(dir, { recursive: true });
});

// The starter wheelhouse.json that create-wheelhouse writes (step 3.6 of its SKILL.md): a new Wheelhouse
// passes every blocking rule sensor with it, and the guards it leaves in log mode are only reported.
test("the starter manifest, roster and wheelhouse.json from create-wheelhouse pass every blocking sensor", () => {
  const skill = readFileSync(join(plugin, "skills", "create-wheelhouse", "SKILL.md"), "utf8");
  const starter = skill.match(/`(\{ "tasks": "beads", "memory": "ynm", [^`]*\})`/);
  assert.ok(starter, "SKILL.md shows the starter wheelhouse.json for ynm memory");
  const conf = JSON.parse(starter[1]);
  assert.equal(conf.guards.mode, "log");
  assert.deepEqual(conf.protected_branches, ["main"]);
  // Only what the skill writes: its desk manifest (step 4), roster (step 3), wheelhouse.json (step 3.6) and the
  // desk's ynm set-up (add-seat's ynm-setup.sh).
  const block = (heading) => {
    const fence = "`".repeat(3);
    const m = skill
      .slice(skill.indexOf(heading))
      .match(new RegExp(`${fence}json\\n([\\s\\S]*?)\\n\\s*${fence}`));
    assert.ok(m, `SKILL.md shows ${heading}`);
    return m[1]
      .replace(/<version>/g, "1.0.0")
      .replace(/<ynh version>/g, "0.18.2")
      .replace(/<[^>]*>/g, "x");
  };
  const dir = mkdtempSync(join(tmpdir(), "sensor-starter-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify(conf));
  mkdirSync(join(dir, ".beads")); // step 1's `bd init`
  writeFileSync(join(dir, ".agents", "harness", "plugin.json"), block("4. The desk"));
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    block(".agents/skills/roster/assets/roster.json`:"),
  );
  mkdirSync(join(dir, ".ynm")); // `ynm init`
  writeFileSync(join(dir, ".ynm", "config.json"), "{}");
  // ynm's repository is stood in for by a local one tagged for the installed ynm, so the set-up can pin
  // its include without the network.
  const releases = join(dir, "ynm-releases");
  const version = spawnSync("ynm", ["--version"], { encoding: "utf8" }).stdout.match(
    /\/(\d+\.\d+\.\d+) /,
  )[1];
  const git = (...args) => {
    const r = spawnSync(
      "git",
      ["-c", "user.name=t", "-c", "user.email=t@example.invalid", ...args],
      {
        encoding: "utf8",
      },
    );
    assert.equal(r.status, 0, r.stderr);
    return r.stdout.trim();
  };
  git("init", "-q", releases);
  git("-C", releases, "commit", "-q", "--allow-empty", "-m", "release");
  git("-C", releases, "tag", `v${version}`);
  const setup = join(plugin, "skills", "add-seat", "scripts", "ynm-setup.sh");
  const s = spawnSync("bash", [setup, "--harness", "."], {
    cwd: dir,
    encoding: "utf8",
    env: {
      ...process.env,
      HOME: join(dir, "home"),
      YNM_HOME: join(dir, "ynm-home"),
      YNH_HOME: join(dir, "ynh-home"),
      GIT_CONFIG_COUNT: "1",
      GIT_CONFIG_KEY_0: `url.${releases}.insteadOf`,
      GIT_CONFIG_VALUE_0: "https://github.com/eyelock/ynm",
    },
  });
  assert.equal(s.status, 0, s.stderr);
  for (const name of SENSORS) {
    const r = run(name, dir);
    if (name === "guards-not-relaxed") assert.equal(r.code, 1, "reports the guards left in log");
    else assert.equal(r.code, 0, `${name}: ${r.out}`);
  }
  rmSync(dir, { recursive: true });
});

test("every sensor answers --help without a Wheelhouse", () => {
  for (const name of SENSORS) {
    const r = spawnSync(join(rules, `${name}.sh`), ["--help"], {
      encoding: "utf8",
      env: { PATH: bin },
    });
    assert.equal(r.status, 0, name);
    assert.match(r.stdout, new RegExp(`Usage: ${name}\\.sh`));
  }
});

test("charter-dupes.sh names both charters sharing a rule sentence, and the skill a charter copied from", () => {
  const r = run("charter-dupes", join(fixtures, "charter-dupes"));
  assert.equal(r.code, 1, r.out);
  assert.match(
    r.out,
    /harnesses\/eno\/AGENTS\.md, harnesses\/hynde\/AGENTS\.md: repeats the rule sentence "Always close a bead/,
  );
  assert.match(
    r.out,
    /harnesses\/hynde\/AGENTS\.md, skill:seat-conduct: repeats the rule sentence "Never switch branches/,
  );
  assert.equal(r.out.trim().split("\n").length, 2, "the pointer lines are not counted");
});

test("charter-dupes.sh reads the conduct skills' names from wheelhouse.json", () => {
  const dir = scratch();
  mkdirSync(join(dir, "harnesses", "hynde"), { recursive: true });
  for (const seat of ["eno", "hynde"]) {
    writeFileSync(
      join(dir, "harnesses", seat, "AGENTS.md"),
      `# ${seat}\n\n**Conduct.** You act as \`${seat}\`. Shared conduct is in the \`house-rules\` skill, which covers every seat's habits here.\n`,
    );
  }
  assert.equal(run("charter-dupes", dir).code, 1, "an unnamed skill's pointer sentence repeats");
  writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify({ conduct_skills: ["house-rules"] }));
  const r = run("charter-dupes", dir);
  assert.equal(r.code, 0, r.out);
  rmSync(dir, { recursive: true });
});

test("seat-skills-match-role.sh passes a seat of each group picking add-seat's template pick under its skills.groups example", () => {
  const doc = readFileSync(join(plugin, "skills", "add-seat", "SKILL.md"), "utf8");
  const example = JSON.parse(`{${doc.match(/```json\n("skills": \{[\s\S]*?\n\})\n```/)[1]}}`).skills
    .groups;
  const template = JSON.parse(doc.match(/"pick": (\["skills\/add-seat"[^\]]*\])/)[1]).map((s) =>
    s.replace("skills/", ""),
  );
  const dir = scratch();
  const groups = ["desk", "crew", "standing", "workers"];
  for (const group of groups) {
    for (const s of [...template, "roster"]) {
      assert.ok(example[group].includes(s), `${group} list names ${s}, which the template picks`);
    }
  }
  writeFileSync(
    join(dir, ".agents/skills/roster/assets/roster.json"),
    JSON.stringify({
      seats: groups.map((g) => ({
        name: g,
        group: g,
        command: g,
        harness: g === "desk" ? "." : `harnesses/${g}`,
      })),
      humans: [{ name: "Stakker", command: "stakker", default: true }],
      skills: { groups: example },
    }),
  );
  for (const g of groups) {
    const manifest = {
      name: g,
      version: "0.1.0",
      includes: [
        {
          git: "https://github.com/eyelock/assistants",
          path: "plugins/wheelhouse",
          pick: template.map((s) => `skills/${s}`),
        },
        { git: "../..", path: ".agents", hooks: false, pick: ["skills/roster"] },
      ],
    };
    const home = g === "desk" ? dir : join(dir, "harnesses", g);
    mkdirSync(join(home, ".agents", "harness"), { recursive: true });
    writeFileSync(join(home, ".agents", "harness", "plugin.json"), JSON.stringify(manifest));
  }
  const r = run("seat-skills-match-role", dir);
  assert.equal(r.code, 0, r.out);
  rmSync(dir, { recursive: true });
});
