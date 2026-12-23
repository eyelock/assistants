// Every folder in factories/ is a whole factory: what ynf reads (.agents/factory/) and the harness
// its lanes run (.agents/harness/), side by side. A lane may work on this repository only where it
// cannot change its own rules: skills, the record of lessons, and changesets.
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const SAFE_PATHS = new Set(["skills/**", "plugins/*/skills/**", "lessons/**", ".changeset/*.md"]);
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

  test(`factories/${name} cannot change its own rules`, () => {
    const read = (file) =>
      readFileSync(join(dir, ".agents", "factory", file), "utf8").replace(/^\s*#.*$/gm, "");
    const enrolled = /eyelock\/assistants\b/i.test(read("factory.yaml"));
    const lanes = read("lanes.yaml")
      .split(/^lanes:\s*$/m)[1]
      .split(/^ {2}(?=[\w-]+:\s*$)/m)
      .filter((lane) => lane.trim());
    for (const lane of lanes) {
      const search = lane.match(/github\.search:\s*(.*)/)?.[1] ?? "";
      // Every lane applies to every enrolled repository, so once this one is enrolled a lane must
      // name the repository it searches.
      if (enrolled) assert.match(search, /\brepo:/, "the search names no repository");
      if (!/eyelock\/assistants\b/i.test(lane)) continue;
      const allowed = lane.match(/^\s*allowed_paths:\s*\[(.+)\]/m)?.[1];
      assert.ok(allowed, "a lane on this repository needs allowed_paths, on one line");
      for (const path of allowed.split(",").map((p) => p.trim().replace(/^['"]|['"]$/g, "")))
        assert.ok(SAFE_PATHS.has(path), `allowed_paths may not hold ${path}`);
    }
  });
}
