// wheelhouse-scripts rule 5: a plugin script makes no temp file or folder in TMPDIR or /tmp. The
// two scripts that did (wake's sync.sh and work-graph's ask.sh) are checked by name, and
// wl_capture, which replaced their scratch files, is run for real.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const skills = join(dirname(fileURLToPath(import.meta.url)), "..", "skills");
const lib = join(skills, "work-graph", "scripts", "wheelhouse-lib.sh");

for (const script of [
  join(skills, "wake", "scripts", "sync.sh"),
  join(skills, "work-graph", "scripts", "ask.sh"),
]) {
  test(`${script.split("/").slice(-1)[0]} makes no temp file in the system temp folder`, () => {
    const hits = readFileSync(script, "utf8")
      .split("\n")
      .filter((l) => !l.trim().startsWith("#") && /mktemp|\/tmp\b|\bTMPDIR\b/.test(l));
    assert.deepEqual(hits, []);
  });
}

test("wl_capture keeps stdout, stderr and the exit code apart", () => {
  const r = spawnSync(
    "bash",
    [
      "-c",
      `. "${lib}"
       f() { echo out1; echo out2; echo err1 >&2; return 7; }
       wl_capture f; rc=$?
       printf 'rc=%s out=%s err=%s' "$rc" "$(printf %s "$WL_OUT" | tr '\\n' '+')" "$WL_ERR"`,
    ],
    { encoding: "utf8" },
  );
  assert.equal(r.stdout, "rc=7 out=out1+out2 err=err1");
});
