// wheelhouse-lib.sh is the helpers every wheelhouse script shares. Each case sources the real
// library in bash and calls one helper, with stubs of bd and ynm where it calls them.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  cpSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const lib = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "work-graph",
  "scripts",
  "wheelhouse-lib.sh",
);

function scratch() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-lib-"));
  mkdirSync(join(dir, "bin"));
  return { dir, done: () => rmSync(dir, { recursive: true, force: true }) };
}
const stub = (dir, name, body) => {
  writeFileSync(join(dir, "bin", name), `#!/bin/sh\n${body}\n`);
  chmodSync(join(dir, "bin", name), 0o755);
};
// Runs a bash snippet after sourcing the library, with the stubs first on PATH.
const run = (dir, snippet, { path, input, env } = {}) =>
  spawnSync("/bin/bash", ["-c", `. "${lib}"; ${snippet}`], {
    cwd: dir,
    input,
    encoding: "utf8",
    env: { ...process.env, PATH: path ?? `${join(dir, "bin")}:${process.env.PATH}`, ...env },
  });

test("limited passes the command's output and exit code through", () => {
  const s = scratch();
  try {
    const ok = run(s.dir, "limited 5 echo hi");
    assert.equal(ok.stdout, "hi\n");
    assert.equal(run(s.dir, "limited 5 sh -c 'exit 7'").status, 7);
  } finally {
    s.done();
  }
});

test("limited gives up with 142 and kills the command's whole process group", () => {
  const s = scratch();
  try {
    // The child sleeps in a grandchild that holds the output pipe: without the group kill the
    // read would last the whole sleep.
    const began = Date.now();
    const r = run(s.dir, `limited 1 sh -c 'sleep 30 & wait' | cat`);
    assert.ok(Date.now() - began < 10000, "the pipe closed soon after the limit");
    const rc = run(s.dir, "limited 1 sh -c 'sleep 30 & wait'").status;
    assert.equal(rc, 142);
    assert.equal(r.status, 0);
  } finally {
    s.done();
  }
});

test("limited sends SIGKILL to a command that ignores SIGTERM, leaving no orphan", () => {
  const s = scratch();
  try {
    const pidfile = join(s.dir, "pid");
    const began = Date.now();
    const r = run(
      s.dir,
      `limited 1 sh -c 'trap "" TERM; (trap "" TERM; echo $$ > "${pidfile}"; while :; do sleep 1; done) & wait'`,
      { env: { WL_KILL_GRACE: "1" } },
    );
    assert.equal(r.status, 142);
    assert.ok(Date.now() - began < 10000, "gave up soon after the limit and the grace");
    const pid = Number(readFileSync(pidfile, "utf8").trim());
    const alive = spawnSync("kill", ["-0", String(pid)]).status === 0;
    if (alive) spawnSync("kill", ["-9", String(pid)]);
    assert.equal(alive, false, "the TERM-ignoring grandchild was killed");
  } finally {
    s.done();
  }
});

test("limited still reaps the command at its limit when the caller's process group is killed", () => {
  const s = scratch();
  try {
    const pidfile = join(s.dir, "pid");
    // The caller runs as a job of its own (set -m), so TERM to its group is a TERM to the caller
    // and its children, as the session-end hook's timeout is. The timer is outside that group
    // and must still kill the TERM-ignoring command at the limit (3 s) plus the grace (1 s).
    const r = run(
      s.dir,
      `set -m
      ( limited 3 sh -c 'trap "" TERM; echo $$ > "${pidfile}"; while :; do sleep 1; done' ) >/dev/null 2>&1 &
      caller=$!
      sleep 1
      kill -TERM -- -$caller 2>/dev/null
      wait $caller 2>/dev/null
      sleep 5`,
      { env: { WL_KILL_GRACE: "1" } },
    );
    assert.equal(r.status, 0, r.stderr);
    const pid = Number(readFileSync(pidfile, "utf8").trim());
    const alive = spawnSync("kill", ["-0", String(pid)]).status === 0;
    if (alive) spawnSync("kill", ["-9", String(pid)]);
    assert.equal(alive, false, "the command did not outlive its limit after the caller was killed");
  } finally {
    s.done();
  }
});

test("limited without perl runs the command unbounded and says so once", () => {
  const s = scratch();
  try {
    for (const tool of ["sleep", "sh"])
      symlinkSync(
        spawnSync("which", [tool], { encoding: "utf8" }).stdout.trim(),
        join(s.dir, "bin", tool),
      );
    const r = run(s.dir, "limited 5 sleep 0; limited 5 sleep 0; echo done", {
      path: join(s.dir, "bin"),
    });
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /done/);
    assert.match(r.stderr, /perl is not installed, so 'sleep' runs with no time limit/);
    assert.equal(r.stderr.match(/perl is not installed/g).length, 1);
  } finally {
    s.done();
  }
});

test("die prints the prefixed message and exits with the code; need dies 3 for a missing tool", () => {
  const s = scratch();
  try {
    const d = run(s.dir, 'WL_PREFIX="x: "; die 4 "went wrong"');
    assert.equal(d.status, 4);
    assert.equal(d.stderr, "x: went wrong\n");
    const n = run(s.dir, "need no-such-tool-here");
    assert.equal(n.status, 3);
    assert.match(n.stderr, /no-such-tool-here is not installed/);
    assert.equal(run(s.dir, "need sh; echo fine").stdout, "fine\n");
  } finally {
    s.done();
  }
});

test("bd_data and bd_first read a bare result and a {data} envelope the same way", () => {
  const s = scratch();
  try {
    for (const json of ['[{"id":"a"},{"id":"b"}]', '{"data":[{"id":"a"},{"id":"b"}]}']) {
      assert.equal(run(s.dir, "bd_data", { input: json }).stdout.trim(), '[{"id":"a"},{"id":"b"}]');
      assert.equal(run(s.dir, "bd_first", { input: json }).stdout.trim(), '{"id":"a"}');
    }
    assert.equal(
      run(s.dir, "bd_first", { input: '{"data":{"id":"c"}}' }).stdout.trim(),
      '{"id":"c"}',
    );
  } finally {
    s.done();
  }
});

test("wl_valid_command takes lower-case letters, digits and hyphens, and nothing else", () => {
  const s = scratch();
  try {
    for (const ok of ["gahan", "a1", "x-y"])
      assert.equal(run(s.dir, `wl_valid_command '${ok}'`).status, 0, ok);
    for (const bad of ["", "-x", "Gahan", "a b", "a.b", "a_b", "../x"])
      assert.notEqual(run(s.dir, `wl_valid_command '${bad}'`).status, 0, bad);
  } finally {
    s.done();
  }
});

test("wl_backend is ynm by default, reads wheelhouse.json, and refuses anything else with 2", () => {
  const s = scratch();
  try {
    assert.equal(run(s.dir, "wl_backend .").stdout, "ynm\n");
    writeFileSync(join(s.dir, "wheelhouse.json"), '{"memory":"beads"}');
    assert.equal(run(s.dir, "wl_backend .").stdout, "beads\n");
    writeFileSync(join(s.dir, "wheelhouse.json"), '{"memory":"other"}');
    const r = run(s.dir, "wl_backend .");
    assert.equal(r.status, 2);
    assert.equal(r.stdout, "other\n");
  } finally {
    s.done();
  }
});

test("roster helpers: seat, trial seat, default humans, who births a seat", () => {
  const s = scratch();
  try {
    const roster = join(s.dir, "roster.json");
    writeFileSync(
      roster,
      JSON.stringify({
        seats: [
          { command: "hq", group: "desk" },
          { command: "eno", group: "crew", "seated-by": "Stakker" },
          { command: "gahan", group: "workers" },
          { command: "dree", group: "crew" },
        ],
        humans: [{ command: "stakker", default: true }, { command: "other" }],
      }),
    );
    mkdirSync(join(s.dir, "harnesses", "trial"), { recursive: true });
    writeFileSync(join(s.dir, "harnesses", "trial", "AGENTS.md"), "# trial\n");
    assert.equal(run(s.dir, `wl_is_seat "${roster}" . gahan`).status, 0);
    assert.equal(run(s.dir, `wl_is_seat "${roster}" . trial`).status, 0);
    assert.equal(run(s.dir, `wl_is_trial_seat . gahan`).status, 1);
    assert.equal(run(s.dir, `wl_is_seat "${roster}" . nobody`).status, 1);
    assert.equal(run(s.dir, `wl_default_humans "${roster}"`).stdout, "1\n");
    assert.equal(run(s.dir, `wl_born_by "${roster}" gahan`).stdout, "the dispatcher\n");
    assert.equal(run(s.dir, `wl_born_by "${roster}" eno`).stdout, "Stakker\n");
    assert.equal(run(s.dir, `wl_born_by "${roster}" dree`).stdout, "the human\n");
  } finally {
    s.done();
  }
});

test("wl_dolt_remote says yes, no or busy, and busy when bd gives up or fails", () => {
  const s = scratch();
  try {
    stub(s.dir, "bd", 'echo \'{"data":[{"name":"origin"}]}\'');
    assert.equal(run(s.dir, "wl_dolt_remote 5").stdout, "yes\n");
    stub(s.dir, "bd", "echo '[]'");
    assert.equal(run(s.dir, "wl_dolt_remote 5").stdout, "no\n");
    stub(s.dir, "bd", "exit 1");
    assert.equal(run(s.dir, "wl_dolt_remote 5").stdout, "busy\n");
    stub(s.dir, "bd", "sleep 30");
    assert.equal(run(s.dir, "wl_dolt_remote 1").stdout, "busy\n");
  } finally {
    s.done();
  }
});

test("wl_identity_pinned reads the seat's own namespace from ynm, and returns 1 when memory can't say", () => {
  const s = scratch();
  try {
    stub(s.dir, "ynm", 'echo \'[{"namespace":"seat/gahan","pinned":true}]\'');
    assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").stdout, "yes\n");
    assert.equal(
      run(s.dir, "wl_identity_pinned ynm . eno").stdout,
      "no\n",
      "the namespace is the seat's own",
    );
    stub(s.dir, "ynm", "exit 1");
    assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").status, 1);
    assert.equal(run(s.dir, "wl_identity_pinned other . gahan").status, 1);
  } finally {
    s.done();
  }
});

test("WL_JQ_MODELS resolves a seat's model from its tier, group default or per-vendor override", () => {
  const s = scratch();
  try {
    const roster = {
      models: { groups: { workers: "fast" }, tiers: { deep: { claude: "big" } } },
      seats: [
        { command: "a", group: "workers" },
        { command: "b", group: "crew", model: "deep" },
        { command: "c", group: "crew", model: "deep", models: { claude: "haiku" } },
        { command: "d", group: "crew" },
      ],
    };
    const r = run(s.dir, `jq -c "$WL_JQ_MODELS"'[wl_model("claude") | [.seat, .model]]'`, {
      input: JSON.stringify(roster),
    });
    assert.deepEqual(JSON.parse(r.stdout), [
      ["a", "sonnet"],
      ["b", "big"],
      ["c", "haiku"],
      ["d", null],
    ]);
  } finally {
    s.done();
  }
});

// ynh delivers only skill folders to a seat. A seat picks wake and work-graph (the desk picks
// them all), so each skill's scripts/ is copied alone into <seat>/.claude/skills/<skill>/ and
// every script that sources the library must still find it there: no repository tree, no lib/.
test("every script finds the library from an installed seat layout of picked skill folders only", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-install-"));
  try {
    const skills = join(dirname(lib), "..", "..");
    const installed = join(dir, ".claude", "skills");
    const picked = ["wake", "work-graph", "add-seat", "doctor", "refresh", "patrol"];
    for (const name of picked)
      cpSync(join(skills, name), join(installed, name), { recursive: true });
    const scripts = readdirSync(installed)
      .flatMap((name) =>
        readdirSync(join(installed, name, "scripts"))
          .filter((f) => f.endsWith(".sh"))
          .map((f) => join(installed, name, "scripts", f)),
      )
      .filter(
        (f) =>
          readFileSync(f, "utf8").includes("wheelhouse-lib.sh") && !f.endsWith("wheelhouse-lib.sh"),
      );
    assert.ok(scripts.length >= 10, `found ${scripts.length} scripts that source the library`);
    for (const script of scripts) {
      const r = spawnSync("/bin/bash", [script, "--help"], { cwd: dir, encoding: "utf8" });
      assert.notEqual(r.status, 3, `${script} could not find the library: ${r.stderr}`);
      assert.doesNotMatch(r.stderr, /wheelhouse-lib\.sh not found/, script);
    }
    // A seat that picks only wake and work-graph still runs its own scripts.
    rmSync(join(installed, "add-seat"), { recursive: true });
    rmSync(join(installed, "doctor"), { recursive: true });
    rmSync(join(installed, "refresh"), { recursive: true });
    rmSync(join(installed, "patrol"), { recursive: true });
    const wake = spawnSync("/bin/bash", [join(installed, "wake", "scripts", "wake.sh"), "--help"], {
      encoding: "utf8",
    });
    assert.equal(wake.status, 0, wake.stderr);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

// wheelhouse.json's keys: wl_conf reads each, wl_conf_problems names what is wrong and the fix.
const withConf = (conf, fn) => {
  const s = scratch();
  try {
    if (conf !== undefined)
      writeFileSync(
        join(s.dir, "wheelhouse.json"),
        typeof conf === "string" ? conf : JSON.stringify(conf),
      );
    return fn(s.dir);
  } finally {
    s.done();
  }
};
const conf = (dir, key) => run(dir, `wl_conf ${key} "${dir}"`);

const FULL = {
  memory: "beads",
  tasks: "beads",
  shared_checkouts: ["../ynh", "../ynm"],
  protected_branches: ["main", "develop"],
  sanctioned_force: [
    { who: "reviewer", on: "review-fix bead held by its author" },
    { who: "desk", on: "inbox bead", via: "inbox.sh close" },
  ],
  budgets: { constitution_words: 2671, charter_words: 1715 },
  guards: { mode: "log", overrides: { "shared-checkout": "log" } },
};

test("wl_conf returns each key's value from the file", () => {
  withConf(FULL, (dir) => {
    for (const [key, value] of Object.entries(FULL)) {
      const r = conf(dir, key);
      assert.equal(r.status, 0, key);
      assert.deepEqual(JSON.parse(r.stdout), value, key);
    }
  });
});

test("wl_conf gives each key's default when the file is missing", () => {
  withConf(undefined, (dir) => {
    const expected = {
      memory: "ynm",
      tasks: "beads",
      shared_checkouts: [],
      protected_branches: [],
      sanctioned_force: [],
      budgets: {},
      guards: { mode: "block", overrides: {} },
    };
    for (const [key, value] of Object.entries(expected)) {
      const r = conf(dir, key);
      assert.equal(r.status, 0, key);
      assert.deepEqual(JSON.parse(r.stdout), value, key);
    }
    assert.equal(run(dir, `wl_conf_problems "${dir}"`).status, 0);
  });
});

test("wl_conf gives a key's default when the file lacks it, and guards keeps its mode with only overrides set", () => {
  withConf({ guards: { overrides: { x: "log" } } }, (dir) => {
    assert.deepEqual(JSON.parse(conf(dir, "protected_branches").stdout), []);
    assert.deepEqual(JSON.parse(conf(dir, "guards").stdout), {
      mode: "block",
      overrides: { x: "log" },
    });
  });
});

test("wl_conf returns 2 for an unknown key and 1 for a file that is not an object", () => {
  withConf(FULL, (dir) => assert.equal(conf(dir, "nope").status, 2));
  withConf("[1]", (dir) => assert.equal(conf(dir, "budgets").status, 1));
  withConf("{not json", (dir) => assert.equal(conf(dir, "budgets").status, 1));
});

test("wl_conf_problems passes a full file", () => {
  withConf(FULL, (dir) => {
    const r = run(dir, `wl_conf_problems "${dir}"`);
    assert.equal(r.status, 0, r.stdout);
    assert.equal(r.stdout, "");
  });
});

test("wl_conf_problems names each bad key with how to fix it", () => {
  const bad = {
    colour: 1,
    memory: "redis",
    tasks: "jira",
    shared_checkouts: [""],
    protected_branches: "main",
    sanctioned_force: [{ who: "desk" }],
    budgets: { charter_words: -1 },
    guards: { mode: "warn" },
  };
  withConf(bad, (dir) => {
    const r = run(dir, `wl_conf_problems "${dir}"`);
    assert.equal(r.status, 1);
    const lines = r.stdout.trim().split("\n");
    for (const key of [
      "colour",
      "memory",
      "tasks",
      "shared_checkouts",
      "protected_branches",
      "sanctioned_force",
      "budgets",
      "guards.mode",
    ]) {
      const line = lines.find((l) => l.startsWith(`${key}:`));
      assert.ok(line, `a line for ${key}`);
      assert.match(line, /Fix: /, key);
    }
  });
});

test("wl_conf_problems catches the other bad shapes", () => {
  const cases = [
    [{ budgets: { a: 1.5 } }, /^budgets:/],
    [{ guards: { mode: "block", extra: 1 } }, /^guards:/],
    [{ guards: { overrides: { x: "block" } } }, /^guards\.overrides:/],
    [{ guards: { overrides: [] } }, /^guards\.overrides:/],
    [{ sanctioned_force: [{ who: "a", on: "b", why: "c" }] }, /^sanctioned_force:/],
    [{ sanctioned_force: "all" }, /^sanctioned_force:/],
    ["[1]", /not a JSON object/],
    ["{broken", /not a JSON object/],
  ];
  for (const [file, pattern] of cases) {
    withConf(file, (dir) => {
      const r = run(dir, `wl_conf_problems "${dir}"`);
      assert.equal(r.status, 1, JSON.stringify(file));
      assert.match(r.stdout, pattern, JSON.stringify(file));
    });
  }
});

// bd lets one process in at a time and makes the rest wait inside the call. This stand-in does the
// same with a gate folder: a call that cannot get in within 10s, as bd's own wait, fails.
const gateBd = `if [ "$GATE_FAILS" = 1 ]; then echo "Error: database is busy" >&2; exit 1; fi
for i in $(seq 100); do mkdir "$GATE" 2>/dev/null && break; sleep 0.1; done
[ -d "$GATE" ] || exit 1
sleep 1; rmdir "$GATE"; echo ok`;

test("wl_retry: seats calling together each get their turn before the limit starts", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    stub(s.dir, "bd", gateBd);
    const env = { GATE: join(s.dir, "gate"), WL_QUEUE_SECS: "30" };
    // Four calls of 1s each against a limit of 2s: the last waits 3s on bd, so unqueued it is cut off.
    const snippet = `for i in 1 2 3 4; do (wl_retry 2 bd read >"out$i"; echo $? >"rc$i") & done; wait`;
    const r = run(s.dir, snippet, { env });
    assert.equal(r.status, 0, r.stderr);
    for (const i of [1, 2, 3, 4]) {
      assert.equal(readFileSync(join(s.dir, `rc${i}`), "utf8").trim(), "0", `call ${i}`);
      assert.equal(readFileSync(join(s.dir, `out${i}`), "utf8").trim(), "ok");
    }
    assert.equal(readdirSync(join(s.dir, ".beads")).includes("wl-bd.lock"), false, "lock released");
    // The control: with the queue off the same calls run against the limit and the late ones give up.
    const off = run(s.dir, snippet, { env: { ...env, WL_QUEUE: "0" } });
    const rcs = [1, 2, 3, 4].map((i) => readFileSync(join(s.dir, `rc${i}`), "utf8").trim());
    assert.ok(rcs.includes("142"), `without the queue some call gives up: ${rcs} ${off.stderr}`);
  } finally {
    s.done();
  }
});

test("wl_retry: a lock left by a holder that has gone is cleared, not waited on", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads", "wl-bd.lock"), { recursive: true });
    writeFileSync(join(s.dir, ".beads", "wl-bd.lock", "pid"), "999999\n");
    stub(s.dir, "bd", "echo ok");
    const t0 = Date.now();
    const r = run(s.dir, "wl_retry 5 bd read", { env: { WL_QUEUE_SECS: "30" } });
    assert.equal(r.stdout.trim(), "ok");
    assert.ok(Date.now() - t0 < 3000, "did not wait out the queue");
  } finally {
    s.done();
  }
});

test("wl_retry: a lock held past WL_QUEUE_SECS is gone around, and left alone", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads", "wl-bd.lock"), { recursive: true });
    writeFileSync(join(s.dir, ".beads", "wl-bd.lock", "pid"), `${process.pid}\n`);
    stub(s.dir, "bd", "echo ok");
    const r = run(s.dir, "wl_retry 5 bd read", { env: { WL_QUEUE_SECS: "1" } });
    assert.equal(r.stdout.trim(), "ok");
    assert.equal(readdirSync(join(s.dir, ".beads")).includes("wl-bd.lock"), true, "the holder's lock stays");
  } finally {
    s.done();
  }
});

test("wl_retry: with no .beads folder no lock is made, and a fast failure is still tried again", () => {
  const s = scratch();
  try {
    stub(s.dir, "bd", `n=$(cat n 2>/dev/null || echo 0); echo $((n+1)) >n; [ "$n" -ge 1 ] && echo ok || { echo busy >&2; exit 1; }`);
    const r = run(s.dir, "wl_retry 10 bd read");
    assert.equal(r.stdout.trim(), "ok");
    assert.equal(readdirSync(s.dir).includes(".beads"), false);
  } finally {
    s.done();
  }
});
