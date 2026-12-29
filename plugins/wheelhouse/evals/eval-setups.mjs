// Every output eval's setup script builds its case's world. One that fails leaves the eval grading
// nothing (assistants #558), so each setup and baseline_setup is run here as skill-evals.mjs runs
// it: in an empty folder, with $EVAL_FIXTURES, $EVAL_BIN (first on PATH, holding the case's
// recorder stubs) and $EVAL_STUB_LOG, and git cut off from the machine's config.
//
// The setups build real Beads graphs and take minutes, so this is not a *.test.mjs file: `pnpm test`
// leaves it out, and the CI job "Eval setups", which installs bd, runs it. Run it with
// `node --test plugins/wheelhouse/evals/eval-setups.mjs`.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { availableParallelism, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { describe, test } from "node:test";
import { fileURLToPath } from "node:url";

const skills = join(dirname(fileURLToPath(import.meta.url)), "..", "skills");

// One run per distinct script and set of stubs: many cases share a setup.
const runs = new Map();
for (const skill of readdirSync(skills)) {
  const spec = join(skills, skill, "evals", "evals.json");
  if (!existsSync(spec)) continue;
  for (const c of JSON.parse(readFileSync(spec, "utf8")).evals) {
    const wantsShell = (c.tools ?? []).some((t) => t.startsWith("Bash"));
    const stubs = c.stubs ?? (wantsShell ? ["gh"] : []);
    for (const script of [c.setup, c.baseline_setup].filter(Boolean)) {
      const path = resolve(skills, skill, script);
      runs.set(`${path} ${stubs.join(",")}`, {
        name: `${skill} case ${c.id}: ${script.split("/").pop()}`,
        path,
        fixtures: join(skills, skill, "..", "..", "evals", "files"),
        stubs,
      });
    }
  }
}

function runSetup({ path, fixtures, stubs }) {
  const work = mkdtempSync(join(tmpdir(), "eval-setup-"));
  const bin = join(work, ".eval", "bin");
  const log = join(work, ".eval", "stub-calls.log");
  mkdirSync(bin, { recursive: true });
  writeFileSync(log, "");
  for (const name of stubs) {
    const stub = join(bin, name);
    writeFileSync(stub, `#!/bin/sh\nprintf '%s\\n' "${name} $*" >> "${log}"\n`);
    chmodSync(stub, 0o755);
  }
  const gitConfig = join(work, ".eval", "gitconfig");
  writeFileSync(gitConfig, "[user]\n\tname = Eval User\n\temail = eval@example.invalid\n");
  const env = {
    ...process.env,
    PATH: `${bin}:${process.env.PATH}`,
    EVAL_BIN: bin,
    EVAL_STUB_LOG: log,
    EVAL_FIXTURES: fixtures,
    GIT_CONFIG_GLOBAL: gitConfig,
    GIT_CONFIG_NOSYSTEM: "1",
    GIT_TERMINAL_PROMPT: "0",
    GH_TOKEN: "eval-stub",
    GH_HOST: "stub.invalid",
  };
  return new Promise((done) => {
    const child = spawn("bash", ["-x", path], {
      cwd: work,
      env,
      stdio: ["ignore", "ignore", "pipe"],
    });
    let stderr = "";
    child.stderr.on("data", (d) => {
      stderr = (stderr + d).slice(-2000);
    });
    child.on("close", (code) => {
      // A background process of bd's can still be writing as the folder goes.
      rmSync(work, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
      done({ code, stderr });
    });
  });
}

describe("eval setups", { concurrency: availableParallelism() }, () => {
  for (const run of runs.values()) {
    test(run.name, async () => {
      const { code, stderr } = await runSetup(run);
      assert.equal(code, 0, `${run.path} exited ${code}:\n${stderr}`);
    });
  }
});
