// The doctor's checks of a seat that wakes with ynm's prepared brief (brief-checks.sh): its session-start
// hook names its own and the shared namespace, ynm's config gives the brief, and ynm is new enough.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const script = join(plugin, "skills", "doctor", "scripts", "brief-checks.sh");

const CONFIG = {
  context: {
    tags: [
      { tag: "handoff", limit: 1 },
      { tag: "kudos", limit: "since-start" },
    ],
  },
  dream: { brief: { qualifyTags: ["lesson", "feedback"] } },
};
const HOOK = "ynm hook session-start --namespace seat/eno --namespace common=15%";

function doctor({
  conf = { wake: "brief" },
  hook = HOOK,
  config = CONFIG,
  version = "0.6.7",
} = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-doctor-brief-"));
  try {
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify({ seats: [{ command: "eno", group: "crew", harness: "harnesses/eno" }] }),
    );
    writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify(conf));
    mkdirSync(join(dir, "harnesses", "eno", ".agents", "harness"), { recursive: true });
    writeFileSync(
      join(dir, "harnesses", "eno", ".agents", "harness", "plugin.json"),
      JSON.stringify({ hooks: { on_session_start: [{ command: hook }] } }),
    );
    mkdirSync(join(dir, ".ynm"));
    writeFileSync(join(dir, ".ynm", "config.json"), JSON.stringify(config));
    mkdirSync(join(dir, "bin"));
    writeFileSync(join(dir, "bin", "ynm"), `#!/bin/sh\necho "@ynm/cli/${version} darwin-arm64"\n`);
    chmodSync(join(dir, "bin", "ynm"), 0o755);
    const r = spawnSync("bash", [script, "--dir", dir], {
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        YNM_HOME: join(dir, "home"),
      },
    });
    assert.equal(r.status, 0, r.stderr);
    return JSON.parse(r.stdout);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}
const failed = (checks) => checks.filter((c) => !c.ok).map((c) => `${c.level}:${c.name}`);

test("nothing is checked when no seat has the brief on", () => {
  assert.deepEqual(doctor({ conf: {} }), []);
  assert.deepEqual(doctor({ conf: { memory: "beads", wake: "brief" } }), []);
  assert.deepEqual(doctor({ conf: { wake: "brief", seat_wake: { eno: "full" } } }), []);
});

test("a seat set up as add-seat says passes", () => {
  assert.deepEqual(failed(doctor()), []);
});

test("a seat with the brief on and no namespace is reported", () => {
  for (const hook of [
    "ynm hook session-start",
    "ynm hook session-start --namespace common=15%",
    "ynm hook session-start --namespace seat/enos",
  ]) {
    const checks = doctor({ hook });
    assert.deepEqual(failed(checks), ["error:brief namespace"]);
    assert.match(checks[0].detail, / eno$/);
  }
});

test("a missing shared namespace, ynm config or version is reported", () => {
  assert.deepEqual(failed(doctor({ hook: "ynm hook session-start --namespace seat/eno" })), [
    "warn:brief shared namespace",
  ]);
  assert.deepEqual(failed(doctor({ config: {} })), ["error:brief config"]);
  assert.deepEqual(failed(doctor({ version: "0.6.6" })), ["error:brief ynm version"]);
});
