// The Copilot index must hold only source types every supported Copilot version accepts: Copilot
// rejects the whole index over one unsupported entry. See
// plugins/vendor-harness/skills/vendor-adapters/references/copilot.md.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");

// A relative path, `github` or `url`; so never git-subdir, npm, archive or command.
const accepted = (source) =>
  typeof source === "string" ? source.startsWith("./") : ["github", "url"].includes(source?.source);

test("the source-type rule rejects what the Copilot index can't hold", () => {
  for (const source of ["git-subdir", "npm", "archive", "command"]) {
    assert.equal(accepted({ source }), false, source);
  }
  for (const source of ["./plugins/x", { source: "github" }, { source: "url" }]) {
    assert.equal(accepted(source), true, JSON.stringify(source));
  }
});

test("every entry of the Copilot index has a source Copilot accepts", () => {
  const index = JSON.parse(readFileSync(join(ROOT, ".github/plugin/marketplace.json"), "utf8"));
  assert.ok(index.plugins.length > 0);
  const refused = index.plugins.filter((p) => !accepted(p.source)).map((p) => p.name);
  assert.deepEqual(refused, []);
});
