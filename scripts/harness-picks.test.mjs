// Every ynh harness that includes a skills package from this repository must
// pick skills that exist here: a renamed or missing skill would otherwise only
// fail when someone installs the harness.
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const harnessesDir = join(root, "harnesses");

const harnesses = readdirSync(harnessesDir).filter((name) =>
  existsSync(join(harnessesDir, name, ".agents", "harness", "plugin.json")),
);

for (const name of harnesses) {
  const manifest = JSON.parse(
    readFileSync(join(harnessesDir, name, ".agents", "harness", "plugin.json"), "utf8"),
  );
  for (const include of manifest.includes ?? []) {
    if (!include.git?.includes("eyelock/assistants") || !include.path) continue;
    test(`harnesses/${name} includes ${include.path} with skills that exist`, () => {
      const skillsDir = join(root, include.path, "skills");
      assert.ok(
        existsSync(skillsDir) && statSync(skillsDir).isDirectory(),
        `${include.path} has no skills/ directory`,
      );
      for (const pick of include.pick ?? []) {
        const skill = pick.replace(/^skills\//, "");
        assert.ok(
          existsSync(join(skillsDir, skill, "SKILL.md")),
          `${include.path}/skills/${skill}/SKILL.md is missing (picked by harnesses/${name})`,
        );
      }
    });

    // Same-repository includes name a release tag, never a branch: a merge to
    // develop must not reach a persona on its next `ynh update` (assistants #295).
    test(`harnesses/${name} pins ${include.path} to a release tag of its package`, () => {
      const pkg = JSON.parse(readFileSync(join(root, include.path, "package.json"), "utf8"));
      const escaped = pkg.name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      assert.match(
        include.ref ?? "",
        new RegExp(`^${escaped}@\\d+\\.\\d+\\.\\d+$`),
        `harnesses/${name}: the include of ${include.path} needs "ref": "${pkg.name}@<release version>"`,
      );
    });
  }
}
