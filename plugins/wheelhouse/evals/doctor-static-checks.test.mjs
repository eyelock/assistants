// static-checks.sh holds the doctor's checks of a Wheelhouse's own files (no forked plugin scripts, every seat
// started by its own name, one default human, no Beads agent setup, each plugin included once). check.sh adds them to its report and the
// rule sensors run all but the include-once check, so the two must report the same checks.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const doctor = join(plugin, "skills", "doctor", "scripts");
const clean = join(plugin, "sensors", "fixtures", "clean");
const NAMES = [
  "default human",
  "no Beads agent setup",
  "plugin included once",
  "plugin script copies",
  "seats wired",
  "shared skills layout",
  "wake hooks take the session hold",
];

const json = (cmd, args) => JSON.parse(spawnSync(cmd, args, { encoding: "utf8" }).stdout);

test("static-checks.sh reports the seven file checks, all ok on the clean fixture", () => {
  const checks = json("bash", [join(doctor, "static-checks.sh"), "--dir", clean]);
  assert.deepEqual(checks.map((c) => c.name).sort(), NAMES);
  assert.ok(
    checks.every((c) => c.ok),
    JSON.stringify(checks),
  );
});

test("static-checks.sh and the doctor's check.sh report the same seven checks", () => {
  const own = json("bash", [join(doctor, "static-checks.sh"), "--dir", clean]);
  const report = json("bash", [join(doctor, "check.sh"), "--dir", clean]);
  for (const c of own) {
    assert.deepEqual(
      report.checks.find((x) => x.name === c.name),
      c,
    );
  }
});

test("static-checks.sh refuses a directory that is not there", () => {
  const r = spawnSync("bash", [join(doctor, "static-checks.sh"), "--dir", join(clean, "nope")], {
    encoding: "utf8",
  });
  assert.equal(r.status, 2);
});

test("a session-start hook that runs another wake.sh is an error: it never takes the session hold (#406)", () => {
  const dir = mkdtempSync(join(tmpdir(), "static-checks-hook-"));
  try {
    cpSync(clean, dir, { recursive: true });
    const manifest = join(dir, "harnesses", "eno", ".agents", "harness", "plugin.json");
    writeFileSync(
      manifest,
      readFileSync(manifest, "utf8").replace(
        ".claude/skills/wake/scripts/wake.sh",
        "scripts/wake.sh",
      ),
    );
    const check = json("bash", [join(doctor, "static-checks.sh"), "--dir", dir]).find(
      (c) => c.name === "wake hooks take the session hold",
    );
    assert.equal(check.ok, false);
    assert.equal(check.level, "error");
    assert.match(check.detail, /eno/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("include-checks.sh flags a plugin included twice, in a profile too, and static-checks.sh carries it (#492)", () => {
  const dir = mkdtempSync(join(tmpdir(), "include-checks-"));
  try {
    cpSync(clean, dir, { recursive: true });
    const manifest = join(dir, "harnesses", "eno", ".agents", "harness", "plugin.json");
    const m = JSON.parse(readFileSync(manifest, "utf8"));
    const inc = { git: "github.com/eyelock/assistants", path: "plugins/wheelhouse", ref: "x" };
    m.includes = [...(m.includes ?? []), inc];
    m.profiles = { retro: { includes: [inc] } };
    writeFileSync(manifest, JSON.stringify(m));
    const own = json("bash", [join(doctor, "include-checks.sh"), "--dir", dir])[0];
    assert.equal(own.ok, false);
    assert.match(own.detail, /plugins\/wheelhouse in the harness and retro/);
    const viaStatic = json("bash", [join(doctor, "static-checks.sh"), "--dir", dir]).find(
      (c) => c.name === "plugin included once",
    );
    assert.deepEqual(viaStatic.ok, false);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("an old or half-moved layout fails the doctor and roster-consistent, naming the fix", () => {
  const dir = mkdtempSync(join(tmpdir(), "static-checks-layout-"));
  try {
    cpSync(clean, dir, { recursive: true });
    const layout = () =>
      json("bash", [join(doctor, "check.sh"), "--dir", dir]).checks.find(
        (c) => c.name === "shared skills layout",
      );
    const sensor = () =>
      spawnSync("bash", [join(plugin, "sensors", "rules", "roster-consistent.sh")], {
        cwd: dir,
        encoding: "utf8",
      });
    const fails = (detail) => {
      const check = layout();
      assert.equal(check.ok, false);
      assert.equal(check.level, "error");
      assert.match(check.detail, detail);
      assert.match(check.fix, /git mv/);
      assert.equal(sensor().status, 1);
    };

    mkdirSync(join(dir, "skills"));
    fails(/root skills\/ folder is left over/);

    renameSync(join(dir, ".agents", "skills", "roster"), join(dir, "skills", "roster"));
    fails(/left over.*roster\.json is missing/);

    rmSync(join(dir, "skills"), { recursive: true });
    fails(/^\.agents\/skills\/roster\/assets\/roster\.json is missing$/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
