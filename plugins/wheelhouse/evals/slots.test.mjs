// slots.sh prints how many more sessions may start, from one `ynh ps`. Each case runs the real script against
// a stand-in ynh, and every failed read must give no free slot.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const scripts = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "work-graph",
  "scripts",
);
const script = join(scripts, "slots.sh");

const ynhStub = `#!/usr/bin/env bash
echo "$*" >>"$YNH_LOG"
if [ -n "\${YNH_FAIL:-}" ]; then echo "ynh: broken" >&2; exit 1; fi
cat "$YNH_DATA"
`;

const session = (harness, status = "live") => ({ harness, status });
const many = (n, harness, status) => Array.from({ length: n }, () => session(harness, status));

function withWheelhouse(name, fn) {
  test(name, () => {
    const dir = mkdtempSync(join(tmpdir(), "wheelhouse-slots-"));
    const wh = join(dir, "wh");
    const roster = join(wh, ".agents/skills/roster/assets");
    mkdirSync(roster, { recursive: true });
    mkdirSync(join(dir, "bin"));
    writeFileSync(
      join(roster, "roster.json"),
      JSON.stringify({ seats: [{ command: "desk" }, { command: "weller" }] }),
    );
    writeFileSync(join(dir, "bin", "ynh"), ynhStub);
    chmodSync(join(dir, "bin", "ynh"), 0o755);
    const data = join(dir, "ps.json");
    const set = (sessions) => writeFileSync(data, JSON.stringify({ sessions }));
    const config = (value) =>
      writeFileSync(
        join(wh, "wheelhouse.json"),
        typeof value === "string" ? value : JSON.stringify(value),
      );
    const run = (env = {}, args = ["--dir", wh]) => {
      const r = spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}${delimiter}${process.env.PATH}`,
          YNH_DATA: data,
          YNH_LOG: join(dir, "ynh.log"),
          YNH_DELEGATION_MAX_LIVE: "",
          ...env,
        },
      });
      return { status: r.status, stderr: r.stderr, out: r.stdout ? JSON.parse(r.stdout) : null };
    };
    try {
      set([]);
      fn({ dir, wh, set, config, run });
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
}

const counts = (wl, wlimit, m, mlimit, free) => ({
  wheelhouse: { live: wl, limit: wlimit },
  machine: { live: m, limit: mlimit },
  free,
});

withWheelhouse("nothing live: the defaults, 9 for the Wheelhouse and 16 for the machine", (h) => {
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(r.out, counts(0, 9, 0, 16, 9));
  assert.equal(readFileSync(join(h.dir, "ynh.log"), "utf8"), "ps --json\n");
});

withWheelhouse(
  "its own seats count for the Wheelhouse, every live process for the machine",
  (h) => {
    h.set([
      session("local--desk"),
      session("local--weller", "orphaned"),
      session("eyelock--weller"),
      session("weller"),
      session("local--gaffer"),
      session("local--wellers"),
      session("local--weller", "idle"),
      session("local--weller", "dead"),
      session("local--weller", "unreachable"),
    ]);
    assert.deepEqual(h.run().out, counts(4, 9, 6, 16, 5));
  },
);

withWheelhouse("a seat on trial counts, from its harness on the branch", (h) => {
  mkdirSync(join(h.wh, "harnesses/newbie"), { recursive: true });
  writeFileSync(join(h.wh, "harnesses/newbie/AGENTS.md"), "# Newbie\n");
  h.set([session("local--newbie")]);
  assert.deepEqual(h.run().out, counts(1, 9, 1, 16, 8));
});

withWheelhouse("limits.sessions sets the Wheelhouse limit", (h) => {
  h.config({ limits: { sessions: 3, reviewers: 1 } });
  h.set(many(2, "local--weller"));
  assert.deepEqual(h.run().out, counts(2, 3, 2, 16, 1));
});

withWheelhouse("limits with only reviewers keeps the default sessions", (h) => {
  h.config({ limits: { reviewers: 1 } });
  assert.deepEqual(h.run().out, counts(0, 9, 0, 16, 9));
});

withWheelhouse(
  "free is the smaller remainder: the machine's, from YNH_DELEGATION_MAX_LIVE",
  (h) => {
    h.set([...many(1, "local--weller"), ...many(4, "local--gaffer")]);
    assert.deepEqual(h.run({ YNH_DELEGATION_MAX_LIVE: "6" }).out, counts(1, 9, 5, 6, 1));
  },
);

withWheelhouse("free is never below 0", (h) => {
  h.config({ limits: { sessions: 1 } });
  h.set(many(3, "local--weller"));
  assert.deepEqual(h.run().out, counts(3, 1, 3, 16, 0));
});

function noSlot(r, status, why) {
  assert.equal(r.status, status, r.stderr);
  assert.equal(r.out.free, 0);
  assert.equal(r.out.wheelhouse.live, null);
  assert.equal(r.out.machine.live, null);
  assert.match(r.stderr, why);
}

withWheelhouse("a failed ynh ps gives no free slot", (h) => {
  noSlot(h.run({ YNH_FAIL: "1" }), 3, /ynh ps failed \(exit 1\): ynh: broken/);
});

withWheelhouse("an unreadable listing gives no free slot", (h) => {
  for (const text of ["", "not json", "{}", '{"sessions":null}']) {
    writeFileSync(join(h.dir, "ps.json"), text);
    noSlot(h.run(), 3, /could not read the listing from ynh ps/);
  }
});

withWheelhouse("a bad limit gives no free slot", (h) => {
  for (const bad of [
    '{"limits":{"sessions":0}}',
    '{"limits":{"sessions":"9"}}',
    '{"limits":3}',
    "nope",
  ]) {
    h.config(bad);
    noSlot(h.run(), 3, /limits\.sessions/);
  }
});

withWheelhouse("a bad YNH_DELEGATION_MAX_LIVE gives no free slot", (h) => {
  for (const bad of ["0", "-1", "many"]) {
    noSlot(h.run({ YNH_DELEGATION_MAX_LIVE: bad }), 3, /want a whole number above 0/);
  }
});

withWheelhouse("outside a Wheelhouse there is no free slot", (h) => {
  noSlot(h.run({}, ["--dir", h.dir]), 2, /not a Wheelhouse/);
});

withWheelhouse("an unknown argument is refused", (h) => {
  const r = h.run({}, ["--nope"]);
  assert.equal(r.status, 1);
  assert.equal(r.out, null);
});

test("wheelhouse.json limits are checked like the other keys", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-slots-"));
  const problems = (limits) => {
    writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify({ limits }));
    return spawnSync(
      "bash",
      ["-c", '. "$1"; wl_conf_problems "$2"', "_", join(scripts, "wheelhouse-lib.sh"), dir],
      { encoding: "utf8" },
    );
  };
  try {
    assert.equal(problems({ sessions: 9, reviewers: 3 }).status, 0);
    assert.equal(problems({ reviewers: 1 }).status, 0);
    for (const bad of [{ sessions: 0 }, { sessions: 1.5 }, { reviewers: "3" }, { workers: 6 }, 9]) {
      const r = problems(bad);
      assert.equal(r.status, 1, JSON.stringify(bad));
      assert.match(r.stdout, /^limits: must be an object/);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
