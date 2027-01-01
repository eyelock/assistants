// wheelhouse-lib.sh is the helpers every wheelhouse script shares. Each case sources the real
// library in bash and calls one helper, with stubs of bd and ynm where it calls them.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  utimesSync,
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
    env: {
      ...process.env,
      PATH: path ?? `${join(dir, "bin")}:${process.env.PATH}`,
      ...env,
    },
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

test("proxied-server mode: wl_proxied reads dolt_mode, wl_dolt_remote says server without asking bd, and there is no queue", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    // bd refuses the remote check in this mode; a call to it would leave a mark.
    stub(
      s.dir,
      "bd",
      `touch "${join(s.dir, "bd-called")}"; echo "Error: dolt remote list is not supported in proxied-server mode" >&2; exit 1`,
    );
    writeFileSync(join(s.dir, ".beads", "metadata.json"), '{"dolt_mode":"embedded"}');
    assert.equal(run(s.dir, "wl_proxied && echo yes || echo no").stdout, "no\n");
    assert.equal(run(s.dir, "wl_queue_enter; echo $?; wl_queue_leave").stdout, "0\n");
    writeFileSync(join(s.dir, ".beads", "metadata.json"), '{"dolt_mode":"proxied-server"}');
    assert.equal(run(s.dir, "wl_proxied && echo yes || echo no").stdout, "yes\n");
    assert.equal(run(s.dir, "wl_dolt_remote 5").stdout, "server\n");
    assert.equal(existsSync(join(s.dir, "bd-called")), false, "bd was not asked for its remotes");
    // The embedded step above left the queue's head (a "free" generation, kept by design).
    const gens = () =>
      readdirSync(join(s.dir, ".beads"))
        .filter((f) => f.startsWith("wl-bd.g"))
        .sort();
    const before = gens();
    assert.equal(run(s.dir, "wl_queue_enter; echo $?").stdout, "1\n");
    assert.deepEqual(gens(), before, "no queue generation was taken");
    // WL_QUEUE_DIR names another Wheelhouse: its mode counts, not the working directory's.
    const other = join(s.dir, "other");
    mkdirSync(join(other, ".beads"), { recursive: true });
    writeFileSync(join(other, ".beads", "metadata.json"), '{"dolt_mode":"embedded"}');
    assert.equal(
      run(s.dir, "wl_queue_enter; echo $?; wl_queue_leave", { env: { WL_QUEUE_DIR: other } })
        .stdout,
      "0\n",
    );
  } finally {
    s.done();
  }
});

test("wl_identity_pinned reads the seat's namespace from ynm, new name or old, and returns 1 when memory can't say", () => {
  const s = scratch();
  const pinned = (ns) =>
    stub(
      s.dir,
      "ynm",
      `case "$*" in *"--namespace ${ns} "*) echo '[{"namespace":"${ns}","pinned":true}]' ;; *) echo '[]' ;; esac`,
    );
  try {
    mkdirSync(join(s.dir, ".agents", "harness"), { recursive: true });
    const manifest = join(s.dir, ".agents", "harness", "plugin.json");
    writeFileSync(manifest, JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }));
    for (const ns of ["wheelhouse/hq/seat/gahan", "seat/gahan"]) {
      pinned(ns);
      assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").stdout, "yes\n", ns);
      assert.equal(run(s.dir, "wl_identity_pinned ynm . eno").stdout, "no\n", ns);
    }
    // Another Wheelhouse's seat of the same name is not this one.
    pinned("wheelhouse/other/seat/gahan");
    assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").stdout, "no\n");
    stub(s.dir, "ynm", "exit 1");
    assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").status, 1);
    assert.equal(run(s.dir, "wl_identity_pinned other . gahan").status, 1);
    writeFileSync(manifest, JSON.stringify({ name: "hq" }));
    stub(s.dir, "ynm", "echo '[]'");
    assert.equal(run(s.dir, "wl_identity_pinned ynm . gahan").status, 1, "no name, no answer");
  } finally {
    s.done();
  }
});

test("wl_namespace builds every memory name from the Wheelhouse's label, and refuses to guess one", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".agents", "harness"), { recursive: true });
    const manifest = join(s.dir, ".agents", "harness", "plugin.json");
    writeFileSync(
      manifest,
      JSON.stringify({ name: "gaffer", labels: { wheelhouse: "collective" } }),
    );
    assert.equal(run(s.dir, "wl_wheelhouse .").stdout, "collective\n");
    const names = run(
      s.dir,
      "wl_namespace hq seat eno; wl_namespace hq human pat; wl_namespace hq shared; wl_namespace hq roadmap",
    ).stdout;
    assert.equal(
      names,
      "wheelhouse/hq/seat/eno\nwheelhouse/hq/human/pat\nwheelhouse/hq/shared\nwheelhouse/hq/roadmap\n",
    );
    for (const labels of [undefined, {}, { wheelhouse: "Two Words" }, { wheelhouse: "a/b" }]) {
      writeFileSync(manifest, JSON.stringify({ name: "gaffer", labels }));
      const r = run(s.dir, "wl_wheelhouse .");
      assert.equal(r.status, 1, JSON.stringify(labels));
      assert.equal(r.stdout, "", "never the manifest's name");
      assert.match(r.stderr, /labels/);
    }
  } finally {
    s.done();
  }
});

test("WL_JQ_MODELS names a seat's model as its tier word, group default or per-vendor override", () => {
  const s = scratch();
  try {
    const roster = {
      models: {
        groups: { workers: "balanced" },
      },
      seats: [
        { command: "a", group: "workers" },
        { command: "b", group: "crew", model: "deep" },
        {
          command: "c",
          group: "crew",
          model: "deep",
          models: { claude: "haiku" },
        },
        { command: "d", group: "crew" },
      ],
    };
    const r = run(s.dir, `jq -c "$WL_JQ_MODELS"'[wl_model("claude") | [.seat, .model]]'`, {
      input: JSON.stringify(roster),
    });
    assert.deepEqual(JSON.parse(r.stdout), [
      ["a", "balanced"],
      ["b", "deep"],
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
      const r = spawnSync("/bin/bash", [script, "--help"], {
        cwd: dir,
        encoding: "utf8",
      });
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

test("wl_conf reads merge_labels, with a default, and wl_conf_problems checks its shape", () => {
  withConf({}, (dir) => {
    const r = conf(dir, "merge_labels");
    assert.equal(r.status, 0);
    assert.equal(JSON.parse(r.stdout).squash, "merge: squash");
  });
  withConf({ merge_labels: { rebase: "land: rebase" } }, (dir) => {
    assert.deepEqual(JSON.parse(conf(dir, "merge_labels").stdout), {
      rebase: "land: rebase",
    });
    assert.equal(run(dir, `wl_conf_problems "${dir}"`).status, 0);
  });
  for (const bad of [{}, { squash: "" }, { squash: 1 }, ["squash"]]) {
    withConf({ merge_labels: bad }, (dir) => {
      const r = run(dir, `wl_conf_problems "${dir}"`);
      assert.equal(r.status, 1, JSON.stringify(bad));
      assert.match(r.stdout, /^merge_labels: .*Fix: /m);
    });
  }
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
// same with a gate folder: a call that cannot get in within 10s, as bd's own wait, fails. It holds
// the gate for $HOLD seconds (1.5 by default) or, with $RELEASE set, until that file exists. Only
// the call that made the gate removes it, and it removes it however it ends (a call cut off by its limit is sent TERM).
// Every step goes to $GATELOG with the stand-in's pid and the time, so a failure can show who held
// the gate and when.
const gateBd = `if [ "$GATE_FAILS" = 1 ]; then echo "Error: database is busy" >&2; exit 1; fi
L() { [ -z "$GATELOG" ] || echo "$$ $(date +%s.%N) $1" >>"$GATELOG"; }
i=0; got=0
while [ "$i" -lt 100 ]; do mkdir "$GATE" 2>/dev/null && { got=1; break; }; i=$((i+1)); sleep 0.1; done
[ "$got" = 1 ] || { L busy; echo "Error: database is busy" >&2; exit 1; }
L gate-taken
trap 'L cut-off; rmdir "$GATE" 2>/dev/null; exit 143' TERM
if [ -n "$RELEASE" ]; then while [ ! -e "$RELEASE" ]; do sleep 0.1; done
else sleep "\${HOLD:-1.5}" & wait $!; fi
trap - TERM
if rmdir "$GATE"; then L gate-released; else L GATE-MISSING-AT-RELEASE; fi
echo ok`;

// The lock is a ledger of generation files in .beads (wl-bd.g<n>.lock): the highest holds "held PID" or "free".
const gens = (dir) =>
  readdirSync(join(dir, ".beads"))
    .filter((f) => f.startsWith("wl-bd."))
    .sort();
const headText = (dir) => {
  const g = gens(dir).filter((f) => f.startsWith("wl-bd.g"));
  return g.length ? readFileSync(join(dir, ".beads", g[g.length - 1]), "utf8").trim() : "none";
};
const gen = (dir, n, text) =>
  writeFileSync(join(dir, ".beads", `wl-bd.g${String(n).padStart(12, "0")}.lock`), text);

test("wl_retry: seats calling together each get their turn before the limit starts", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    stub(s.dir, "bd", gateBd);
    const env = {
      GATE: join(s.dir, "gate"),
      GATELOG: join(s.dir, "gatelog"),
      HOLD: "2",
      WL_QUEUE_SECS: "30",
    };
    // Four calls of 2s each against a limit of 5s: the later ones wait longer than that for their
    // turn, so they finish only if the limit starts after it. A call has 3s to spare on a slow runner.
    const snippet = `for i in 1 2 3 4; do (wl_retry 5 bd read >"out$i"; echo $? >"rc$i") & done; wait`;
    const results = () =>
      [1, 2, 3, 4].map((i) => {
        const f = join(s.dir, `rc${i}`);
        return existsSync(f) ? readFileSync(f, "utf8").trim() : "missing";
      });
    const gateLog = () => {
      const f = join(s.dir, "gatelog");
      return existsSync(f) ? readFileSync(f, "utf8") : "(no gate log)";
    };
    const r = run(s.dir, snippet, { env });
    assert.equal(r.status, 0, r.stderr);
    for (const i of [1, 2, 3, 4]) {
      assert.equal(
        readFileSync(join(s.dir, `rc${i}`), "utf8").trim(),
        "0",
        `queued half: call ${i}; exit codes ${results()}\n${gateLog()}${r.stderr}`,
      );
      assert.equal(readFileSync(join(s.dir, `out${i}`), "utf8").trim(), "ok");
    }
    assert.equal(headText(s.dir), "free", "the lock is released");
    assert.equal(gens(s.dir).length, 1, "only the head is left, no private files");
  } finally {
    s.done();
  }
});

// The control for the queue: the same two calls, once with the queue on and once off. The first call
// takes the stand-in's gate and keeps it until the test releases it; only once it has the gate does
// the second start, with a 4s limit and a bd that needs no time once it is in. Queue off, the gate is
// released only after the second call has ended, so it was cut off (142) however slow the runner.
// Queue on, it is released after 6s, longer than the second's limit: that call waited in the queue
// before its limit started, so it runs and finishes (0). A broken queue makes the "on" half return 142.
test("wl_retry: the queue is what lets a late call outlast a held bd (control)", () => {
  // The release waits for the second call's exit code for at most this many tenths of a second.
  const half = (queue, tenths) => {
    const s = scratch();
    try {
      mkdirSync(join(s.dir, ".beads"));
      stub(s.dir, "bd", gateBd);
      const gate = join(s.dir, "gate");
      const env = { GATE: gate, WL_QUEUE: queue, WL_QUEUE_SECS: "30" };
      const snippet = `(RELEASE=go wl_retry 30 bd read >out1; echo $? >rc1) &
i=0; while [ ! -d "${gate}" ] && [ "$i" -lt 100 ]; do i=$((i+1)); sleep 0.1; done
[ -d "${gate}" ] || { echo "first call never took the gate" >&2; exit 3; }
(HOLD=0 wl_retry 4 bd read >out2; echo $? >rc2) &
i=0; while [ ! -s rc2 ] && [ "$i" -lt ${tenths} ]; do i=$((i+1)); sleep 0.1; done
: >go
wait`;
      const r = run(s.dir, snippet, { env });
      assert.equal(r.status, 0, r.stderr);
      return [1, 2].map((i) => readFileSync(join(s.dir, `rc${i}`), "utf8").trim());
    } finally {
      s.done();
    }
  };
  assert.deepEqual(
    half("1", 60),
    ["0", "0"],
    "queue on: the late call waits its turn and finishes",
  );
  assert.deepEqual(
    half("0", 250),
    ["0", "142"],
    "queue off: the late call is cut off by its limit",
  );
});

// A stand-in bd that fails the test's mutual-exclusion check if two calls are inside at once.
const exclusiveBd = `if mkdir "$IN" 2>/dev/null; then sleep 0.2; rmdir "$IN"; else echo overlap >>"$LOG"; fi; echo ok`;

test("wl_retry: waiters that all judge a dead holder gone take the lock one at a time", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    stub(s.dir, "bd", exclusiveBd);
    const env = {
      IN: join(s.dir, "in"),
      LOG: join(s.dir, "log"),
      WL_QUEUE_SECS: "60",
    };
    // Each round starts with a lock whose holder has gone and eight callers all finding it so.
    for (let round = 0; round < 4; round++) {
      gen(s.dir, 1 + round * 100, "held 999999\n");
      const snippet = `for i in 1 2 3 4 5 6 7 8; do (wl_retry 10 bd read >"out$i"; echo $? >"rc$i") & done; wait`;
      const r = run(s.dir, snippet, { env });
      assert.equal(r.status, 0, r.stderr);
      for (let i = 1; i <= 8; i++) {
        assert.equal(
          readFileSync(join(s.dir, `rc${i}`), "utf8").trim(),
          "0",
          `round ${round} call ${i}`,
        );
      }
      assert.equal(headText(s.dir), "free", `round ${round}: released`);
    }
    assert.equal(readdirSync(s.dir).includes("log"), false, "no two calls were inside at once");
  } finally {
    s.done();
  }
});

test("wl_queue_link: a generation is taken by exactly one caller, and whole", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    const r = run(
      s.dir,
      `wl_queue_link .beads 5 "held 1"; echo $?; wl_queue_link .beads 5 "held 2"; echo $?; wl_queue_top .beads; echo $WL_QUEUE_TOP`,
    );
    assert.equal(r.stdout.trim().split("\n").join(" "), "0 1 5");
    assert.equal(headText(s.dir), "held 1", "the second caller did not change it");
    assert.deepEqual(gens(s.dir), ["wl-bd.g000000000005.lock"], "no private files are left");
  } finally {
    s.done();
  }
});

test("wl_retry: a release never removes a lock someone else has taken since", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    // The holder is judged gone and outvoted by a higher generation; its own release must not undo that.
    const r = run(
      s.dir,
      `wl_queue_enter && wl_queue_link .beads $((WL_QUEUE_GEN + 1)) "held 424242"; wl_queue_leave`,
    );
    assert.equal(r.status, 0, r.stderr);
    assert.equal(headText(s.dir), "held 424242");
  } finally {
    s.done();
  }
});

test("wl_retry: an unreadable or empty lock (what an interrupted holder used to leave) is not waited on", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    stub(s.dir, "bd", "echo ok");
    for (const text of ["", "garbage\n", "held\n", "held abc\n", "held -1\n"]) {
      gen(s.dir, 1, text);
      const t0 = Date.now();
      const r = run(s.dir, "wl_retry 5 bd read", {
        env: { WL_QUEUE_SECS: "30" },
      });
      assert.equal(r.stdout.trim(), "ok", JSON.stringify(text));
      assert.ok(Date.now() - t0 < 3000, `did not wait out the queue for ${JSON.stringify(text)}`);
      assert.equal(headText(s.dir), "free");
      rmSync(join(s.dir, ".beads"), { recursive: true });
      mkdirSync(join(s.dir, ".beads"));
    }
  } finally {
    s.done();
  }
});

test("wl_retry: a lock left by a holder that has gone is cleared, not waited on", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    gen(s.dir, 3, "held 999999\n");
    stub(s.dir, "bd", "echo ok");
    const t0 = Date.now();
    const r = run(s.dir, "wl_retry 5 bd read", {
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(r.stdout.trim(), "ok");
    assert.ok(Date.now() - t0 < 3000, "did not wait out the queue");
    assert.equal(gens(s.dir).join(), "wl-bd.g000000000005.lock", "taken as 4, released as 5");
  } finally {
    s.done();
  }
});

test("wl_retry: a lock held for over two minutes is cleared even when its pid is alive", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    gen(s.dir, 1, `held ${process.pid}\n`);
    const old = new Date(Date.now() - 5 * 60 * 1000);
    utimesSync(join(s.dir, ".beads", "wl-bd.g000000000001.lock"), old, old);
    stub(s.dir, "bd", "echo ok");
    const t0 = Date.now();
    const r = run(s.dir, "wl_retry 5 bd read", {
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(r.stdout.trim(), "ok");
    assert.ok(Date.now() - t0 < 3000, "did not wait out the queue");
  } finally {
    s.done();
  }
});

test("wl_retry: a lock held past WL_QUEUE_SECS is gone around, and left alone", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    gen(s.dir, 1, `held ${process.pid}\n`);
    stub(s.dir, "bd", "echo ok");
    const r = run(s.dir, "wl_retry 5 bd read", { env: { WL_QUEUE_SECS: "1" } });
    assert.equal(r.stdout.trim(), "ok");
    assert.equal(headText(s.dir), `held ${process.pid}`, "the holder's lock stays");
  } finally {
    s.done();
  }
});

test("wl_queue_enter: a take removes temp files a killed caller left over two minutes ago, and keeps a fresh one", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    const old = join(s.dir, ".beads", "wl-bd.t111.1.lock");
    const fresh = join(s.dir, ".beads", "wl-bd.t222.2.lock");
    writeFileSync(old, "held 111\n");
    writeFileSync(fresh, "held 222\n");
    const past = new Date(Date.now() - 5 * 60 * 1000);
    utimesSync(old, past, past);
    stub(s.dir, "bd", "echo ok");
    const r = run(s.dir, "wl_retry 5 bd read", {
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(r.stdout.trim(), "ok", r.stderr);
    assert.deepEqual(
      readdirSync(join(s.dir, ".beads")).filter((f) => f.startsWith("wl-bd.t")),
      ["wl-bd.t222.2.lock"],
    );
  } finally {
    s.done();
  }
});

test("wl_retry: the queue's wait ends at WL_QUEUE_UNTIL, and a spent budget goes without the queue at once", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    gen(s.dir, 1, `held ${process.pid}\n`);
    stub(s.dir, "bd", "echo ok");
    const until = (secs) => `export WL_QUEUE_UNTIL=$(( $(date +%s) + ${secs} )); `;
    const t0 = Date.now();
    const spent = run(s.dir, `${until(-5)}wl_retry 5 bd read`, {
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(spent.stdout.trim(), "ok");
    assert.ok(Date.now() - t0 < 1500, "a spent budget did not wait");
    const t1 = Date.now();
    const short = run(s.dir, `${until(2)}wl_retry 5 bd read`, {
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(short.stdout.trim(), "ok");
    assert.ok(Date.now() - t1 < 6000, "waited past the budget");
    assert.equal(headText(s.dir), `held ${process.pid}`, "the holder's lock stays");
  } finally {
    s.done();
  }
});

test("wl_retry: a call holding the queue is held to WL_QUEUE_HOLD_MAX (100s), so a raised limit cannot outlast the stale age", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    // limited is replaced to report the limit it is given.
    const snippet = (n) => `limited() { echo "limit=$1"; }; wl_retry ${n} bd read`;
    assert.equal(run(s.dir, snippet(500)).stdout.trim(), "limit=100");
    assert.equal(run(s.dir, snippet(45)).stdout.trim(), "limit=45");
    // Without the queue (WL_QUEUE=0) there is no lock to outlast, so the limit stands.
    assert.equal(run(s.dir, snippet(500), { env: { WL_QUEUE: "0" } }).stdout.trim(), "limit=500");
  } finally {
    s.done();
  }
});

// The lock must not hang on a seat's tools: a PATH with only what a call itself needs.
const narrowBin = (dir, tools) => {
  const bin = join(dir, "narrow");
  mkdirSync(bin);
  for (const t of tools) {
    const found = spawnSync("/bin/bash", ["-c", `command -v ${t}`], {
      encoding: "utf8",
    }).stdout.trim();
    if (found) symlinkSync(found, join(bin, t));
  }
  writeFileSync(join(bin, "bd"), "#!/bin/sh\necho ok\n");
  chmodSync(join(bin, "bd"), 0o755);
  return bin;
};

test("wl_retry: with no rmdir, ps, find or sleep on the PATH a second call is not left waiting", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    const path = narrowBin(s.dir, ["ln", "rm", "perl", "cat", "mkdir"]);
    const snippet = "wl_retry 5 bd read; wl_retry 5 bd read; wl_retry 5 bd read";
    const t0 = Date.now();
    const r = run(s.dir, snippet, { path, env: { WL_QUEUE_SECS: "30" } });
    assert.equal(r.stdout, "ok\nok\nok\n", r.stderr);
    assert.ok(Date.now() - t0 < 5000, "no call waited on the lock");
    assert.equal(headText(s.dir), "free");
  } finally {
    s.done();
  }
});

test("wl_retry: where the lock cannot be made (no ln) a call runs without it, at once", () => {
  const s = scratch();
  try {
    mkdirSync(join(s.dir, ".beads"));
    const path = narrowBin(s.dir, ["rm", "perl"]);
    const t0 = Date.now();
    const r = run(s.dir, "wl_retry 5 bd read", {
      path,
      env: { WL_QUEUE_SECS: "30" },
    });
    assert.equal(r.stdout, "ok\n", r.stderr);
    assert.ok(Date.now() - t0 < 3000, "did not wait for a lock it cannot make");
  } finally {
    s.done();
  }
});

test("wl_retry: with no .beads folder no lock is made, and a fast failure is still tried again", () => {
  const s = scratch();
  try {
    stub(
      s.dir,
      "bd",
      `n=$(cat n 2>/dev/null || echo 0); echo $((n+1)) >n; [ "$n" -ge 1 ] && echo ok || { echo busy >&2; exit 1; }`,
    );
    const r = run(s.dir, "wl_retry 10 bd read");
    assert.equal(r.stdout.trim(), "ok");
    assert.equal(readdirSync(s.dir).includes(".beads"), false);
  } finally {
    s.done();
  }
});

// bash 3.2 (macOS /bin/bash) takes quadratic time for a ${var%pattern} that matches nothing, so a
// split that trims with one does not finish output this size with no final newline.
test("wl_capture splits 1.2 MB of output from stderr and the exit code in a few seconds", () => {
  const { dir, done } = scratch();
  try {
    const r = spawnSync(
      "/bin/bash",
      [
        "-c",
        `. "${lib}"
         big() { head -c 1200000 /dev/zero | tr '\\0' a; printf '\\né✅'; echo 'warn ✅' >&2; return 7; }
         wl_capture big; rc=$?
         printf '%s|%s|%s|%s' "$rc" "\${#WL_OUT}" "\${WL_OUT:\${#WL_OUT}-2}" "$WL_ERR"`,
      ],
      {
        cwd: dir,
        encoding: "utf8",
        timeout: 20_000,
        env: { ...process.env, LC_ALL: "en_US.UTF-8" },
      },
    );
    assert.equal(r.error, undefined, "the capture did not finish in 20s");
    const [rc, length, tail, err] = r.stdout.split("|");
    assert.deepEqual([rc, tail, err], ["7", "é✅", "warn ✅"], r.stderr);
    // Characters in a UTF-8 locale, bytes where the machine has no such locale.
    assert.ok(["1200003", "1200006"].includes(length), length);
  } finally {
    done();
  }
});

test("wl_capture keeps all but one trailing newline and the first 300 characters of stderr", () => {
  const { dir, done } = scratch();
  try {
    const r = run(
      dir,
      `noisy() { printf 'a\\n\\n'; head -c 400 /dev/zero | tr '\\0' e >&2; }
       wl_capture noisy; printf '[%s]%s' "$WL_OUT" "\${#WL_ERR}"
       wl_capture true; printf '[%s][%s]' "$WL_OUT" "$WL_ERR"`,
    );
    assert.equal(r.stdout, "[a\n]300[][]", r.stderr);
  } finally {
    done();
  }
});
