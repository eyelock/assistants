// Every folder in factories/ is a whole factory: what ynf reads (.agents/factory/) and the harness
// its lanes run (.agents/harness/), side by side. None may work on this repository, because it
// could then propose changes to its own rules.
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const factories = join(dirname(fileURLToPath(import.meta.url)), "..", "factories");

for (const { name } of readdirSync(factories, { withFileTypes: true }).filter((e) =>
  e.isDirectory(),
)) {
  const dir = join(factories, name);
  test(`factories/${name} has its factory, lanes and harness`, () => {
    for (const file of [
      ".agents/factory/factory.yaml",
      ".agents/factory/lanes.yaml",
      ".agents/harness/plugin.json",
    ])
      assert.ok(existsSync(join(dir, file)), `factories/${name}/${file} is missing`);
  });

  test(`factories/${name} does not work on this repository`, () => {
    for (const file of ["factory.yaml", "lanes.yaml"]) {
      const text = readFileSync(join(dir, ".agents", "factory", file), "utf8");
      assert.doesNotMatch(text.replace(/^\s*#.*$/gm, ""), /eyelock\/assistants\b/i);
    }
  });
}
