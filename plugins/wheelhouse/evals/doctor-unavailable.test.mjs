// The doctor fails on a roster seat ynh lists as unavailable (assistants #491): ynh trust ls --format json,
// stubbed here, says which, and the check names ynh's problems. A Wheelhouse with no ynh gets no check.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const bdStub = `#!/bin/sh
case "$1" in
  version) echo "bd version 1.3.2 (stub)" ;;
  memories) echo '{"schema_version":1}' ;;
  dolt) echo '[{"name":"origin"}]' ;;
  config) echo '{"value":"true"}' ;;
  *) echo '[]' ;;
esac
`;

function run({ trust, ynhExit = 0 }) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-doctor-unavail-"));
  try {
    const wh = join(dir, "wh");
    const bin = join(dir, "bin");
    mkdirSync(bin);
    mkdirSync(join(wh, ".beads"), { recursive: true });
    mkdirSync(join(wh, ".agents", "harness"), { recursive: true });
    mkdirSync(join(wh, ".agents/skills/roster/assets"), { recursive: true });
    spawnSync("git", ["init", "-q", "-b", "main", wh]);
    for (const t of ["jq", "git"]) {
      const found = spawnSync("sh", ["-c", `command -v ${t}`], { encoding: "utf8" }).stdout.trim();
      symlinkSync(found, join(bin, t));
    }
    writeFileSync(join(bin, "bd"), bdStub);
    chmodSync(join(bin, "bd"), 0o755);
    if (trust !== undefined) {
      writeFileSync(
        join(bin, "ynh"),
        `#!/bin/sh\ncat <<'EOF'\n${JSON.stringify(trust)}\nEOF\nexit ${ynhExit}\n`,
      );
      chmodSync(join(bin, "ynh"), 0o755);
    }
    const skills = join(dir, "skills");
    for (const [skill, names] of [
      ["doctor", ["check.sh", "memory-checks.sh", "static-checks.sh"]],
      ["work-graph", ["wheelhouse-lib.sh", "inbox.sh", "memory.sh"]],
    ]) {
      mkdirSync(join(skills, skill, "scripts"), { recursive: true });
      for (const n of names)
        copyFileSync(
          join(plugin, "skills", skill, "scripts", n),
          join(skills, skill, "scripts", n),
        );
    }
    writeFileSync(
      join(wh, ".agents", "harness", "plugin.json"),
      '{"name":"testwh","version":"0.1.0"}',
    );
    writeFileSync(join(wh, "wheelhouse.json"), '{"memory":"beads"}');
    writeFileSync(
      join(wh, ".agents/skills/roster/assets/roster.json"),
      JSON.stringify({
        humans: [],
        seats: [
          { command: "alpha", harness: "harnesses/alpha", group: "crew" },
          { command: "beta", harness: "harnesses/beta", group: "workers" },
        ],
      }),
    );
    const bash = spawnSync("sh", ["-c", "command -v bash"], { encoding: "utf8" }).stdout.trim();
    const out = spawnSync(bash, [join(skills, "doctor/scripts/check.sh"), "--dir", wh], {
      encoding: "utf8",
      env: { PATH: `${bin}:/usr/bin:/bin`, HOME: dir, YNH_HOME: join(dir, "ynh-home") },
    });
    assert.equal(out.status, 0, out.stderr);
    const report = JSON.parse(out.stdout);
    return { report, c: report.checks.find((x) => x.name === "seats available to ynh") };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const h = (name, state, problems) => ({ harness: `local/${name}`, state, problems });

test("a roster seat ynh lists as unavailable is an error naming ynh's problems", () => {
  const { report, c } = run({
    trust: [
      h("alpha", "unavailable", ["include https://x/y twice", "profile retro re-includes it"]),
      h("beta", "accepted"),
    ],
  });
  assert.equal(c.ok, false);
  assert.equal(c.level, "error");
  assert.match(
    c.detail,
    /local\/alpha: include https:\/\/x\/y twice; profile retro re-includes it/,
  );
  assert.doesNotMatch(c.detail, /beta/);
  assert.equal(report.ok, false);
});

test("an unavailable harness that is no roster seat is left alone", () => {
  const { c } = run({ trust: [h("alpha", "accepted"), h("stranger", "unavailable", ["x"])] });
  assert.equal(c.ok, true);
});

test("every seat available passes", () => {
  const { c } = run({ trust: [h("alpha", "accepted"), h("beta", "changed")] });
  assert.equal(c.ok, true);
  assert.equal(c.level, "info");
});

test("ynh that gives no readable answer is a warning, not a pass", () => {
  const { c } = run({ trust: "nope", ynhExit: 1 });
  assert.equal(c.ok, false);
  assert.equal(c.level, "warn");
});

test("no ynh on the machine: no check", () => {
  const { c } = run({});
  assert.equal(c, undefined);
});
