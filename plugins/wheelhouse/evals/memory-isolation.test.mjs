// The memory-isolation rule sensor (assistants #619), run for real against a real ynm in a copy of the
// clean rule fixture: it passes on namespaced start hooks and fails on the old bare line, on another
// seat's namespace, on a hook that misses a note, and with no ynm. It never skips.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { dirname, join } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const sensor = join(plugin, "sensors", "rules", "memory-isolation.sh");
const scratch = mkdtempSync(join(tmpdir(), "memory-isolation-test-"));
after(() => rmSync(scratch, { recursive: true, force: true }));

const loadList = (seat) => [
  `wheelhouse/hq/seat/${seat}`,
  "common=15%",
  "wheelhouse/hq/shared=10%",
  "@me=10%",
];
const flags = (list) => list.map((n) => `--namespace ${n}`).join(" ");
const line = (seat) => `ynm hook session-start ${flags(loadList(seat))}`;

// A copy of the clean Wheelhouse, the desk hq and the seat eno, with each one's ynm hook replaced.
function wheelhouse(hooks = {}) {
  const dir = mkdtempSync(join(scratch, "wh-"));
  cpSync(join(plugin, "sensors", "fixtures", "clean"), dir, { recursive: true });
  for (const [seat, commands] of Object.entries(hooks)) {
    const file = join(dir, seat === "hq" ? "" : `harnesses/${seat}`, ".agents/harness/plugin.json");
    const m = JSON.parse(readFileSync(file, "utf8"));
    m.hooks = { on_session_start: commands.map((command) => ({ command })) };
    writeFileSync(file, JSON.stringify(m));
  }
  return dir;
}

function run(cwd, env = {}) {
  const r = spawnSync("bash", [sensor], {
    cwd,
    encoding: "utf8",
    env: { ...process.env, TMPDIR: scratch, ...env },
    timeout: 300_000,
  });
  return { code: r.status, out: r.stdout, err: r.stderr };
}

test("namespaced hooks pass, and nothing is left behind or changed", () => {
  const dir = wheelhouse();
  const listing = () => readdirSync(dir, { recursive: true }).sort();
  const before = [listing(), readdirSync(scratch).sort()];
  const r = run(dir);
  assert.equal(r.code, 0, r.out + r.err);
  assert.equal(r.out, "");
  assert.deepEqual([listing(), readdirSync(scratch).sort()], before);
});

test("the old bare line loads the other seat's notes, at every size", () => {
  const r = run(wheelhouse({ eno: ["ynm hook session-start"] }));
  assert.equal(r.code, 1, r.out + r.err);
  for (const size of ["small", "medium", "large"]) {
    assert.match(
      r.out,
      new RegExp(`eno/.agents/harness/plugin.json \\(${size}\\): eno loads notes .*seat/hq:`),
    );
  }
  assert.doesNotMatch(r.out, /^\.agents/m, "the desk's own hook is right");
});

test("a bare line beside the right one is reported", () => {
  const r = run(wheelhouse({ eno: [line("eno"), "ynm hook session-start"] }));
  assert.equal(r.code, 1, r.out + r.err);
  assert.match(
    r.out,
    /eno loads notes that are not its own: .*\(hook: ynm hook session-start\)\. Fix: /m,
  );
});

test("another seat's namespace, a missing one and no hook are each reported", () => {
  const other = run(wheelhouse({ eno: [`${line("eno")} --namespace wheelhouse/hq/seat/hq`] }));
  assert.equal(other.code, 1, other.out + other.err);
  assert.match(other.out, /not its own: codeword:wheelhouse\/hq\/seat\/hq:distributed\./);

  const short = run(
    wheelhouse({ eno: ["ynm hook session-start --namespace wheelhouse/hq/seat/eno"] }),
  );
  assert.equal(short.code, 1, short.out + short.err);
  assert.match(
    short.out,
    /eno does not load: codeword:common:distributed\. codeword:wheelhouse\/hq\/shared:distributed\. codeword:user\//,
  );

  const none = run(wheelhouse({ hq: ["true"] }));
  assert.equal(none.code, 1, none.out + none.err);
  assert.match(none.out, /no 'ynm hook session-start', so hq starts with none/);
});

test("a shared namespace a hook names is planted and expected, and the caller's settings stay out", () => {
  const dir = wheelhouse({
    eno: [`${line("eno")} --namespace="team=10%"`, `${line("eno")} --namespace 'extra'`],
  });
  const r = run(dir, { YNM_HOME: join(scratch, "real"), AGENT_MEMORY_SIZE: "large" });
  assert.equal(r.code, 0, r.out + r.err);
  assert.ok(!readdirSync(scratch).includes("real"));
});

test("a missing or old ynm fails, and Beads memory has nothing to check", () => {
  const bin = mkdtempSync(join(scratch, "bin-"));
  for (const tool of ["bash", "jq", "git", "dirname", "head", "grep"]) {
    const found = spawnSync("bash", ["-c", `command -v ${tool}`], {
      encoding: "utf8",
    }).stdout.trim();
    symlinkSync(found, join(bin, tool));
  }
  const missing = run(wheelhouse(), { PATH: bin });
  assert.equal(missing.code, 3, missing.out + missing.err);
  assert.match(missing.err, /ynm/);

  writeFileSync(join(bin, "ynm"), "#!/bin/sh\necho '@ynm/cli/0.8.0 test'\n", { mode: 0o755 });
  const old = run(wheelhouse(), { PATH: `${bin}:${process.env.PATH}` });
  assert.equal(old.code, 3, old.err);
  assert.match(old.err, /older than 0\.8\.1/);

  const beads = wheelhouse({ eno: ["ynm hook session-start"] });
  writeFileSync(join(beads, "wheelhouse.json"), '{ "memory": "beads" }\n');
  assert.equal(run(beads).code, 0);
});

test("the old names, another Wheelhouse's seat and another person's notes are never loaded", () => {
  const cases = [
    ["seat", /not its own: .*codeword:seat\/eno:personal\./],
    [
      "wheelhouse/other-hq/seat/eno",
      /not its own: .*codeword:wheelhouse\/other-hq\/seat\/eno:personal\./,
    ],
    [
      `user/other-${userInfo().username}`,
      /not its own: .*codeword:user\/other-[^:]+:distributed\./,
    ],
  ];
  for (const [namespace, want] of cases) {
    const r = run(wheelhouse({ eno: [`${line("eno")} --namespace ${namespace}`] }));
    assert.equal(r.code, 1, r.out + r.err);
    assert.match(r.out, want);
  }
});

test("a ynm server that does not save in the seat's namespace, and a desk with no name, fail", () => {
  const dir = wheelhouse();
  const file = join(dir, "harnesses/eno/.agents/harness/plugin.json");
  const m = JSON.parse(readFileSync(file, "utf8"));
  delete m.mcp_servers.ynm.env.YNM_NAMESPACE;
  writeFileSync(file, JSON.stringify(m));
  const r = run(dir);
  assert.equal(r.code, 1, r.out + r.err);
  assert.match(
    r.out,
    /a note eno saves with no namespace goes to .*, not wheelhouse\/hq\/seat\/eno/,
  );

  const desk = join(dir, ".agents/harness/plugin.json");
  const d = JSON.parse(readFileSync(desk, "utf8"));
  delete d.labels;
  writeFileSync(desk, JSON.stringify(d));
  const unnamed = run(dir);
  assert.equal(unnamed.code, 1, unnamed.out + unnamed.err);
  assert.match(unnamed.out, /no usable name/);
});
