// The retro skill's scripted health check (skills/retro/scripts/health.sh, and health-beads.sh, which it calls): its own shell test, with stand-ins
// for bd, ynm, ynh and gh and a throwaway Wheelhouse, run here so `node --test` covers it.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");

test("retro/scripts/health.test.sh passes", () => {
  const r = spawnSync("bash", [join(plugin, "skills/retro/scripts/health.test.sh")], {
    encoding: "utf8",
  });
  assert.equal(r.status, 0, `${r.stdout}\n${r.stderr}`);
  assert.match(r.stdout, /all passed/);
});
