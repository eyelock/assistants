// watch.sh runs the patrol on a timer and prints only news, one line per change, plus a push line
// when the scheduled push times out or fails. Each case runs the real watch.sh with stand-in patrol
// and push scripts (PATROL_SH, BD_PUSH_SH) in a scratch Wheelhouse.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const watch = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "patrol-watch",
  "scripts",
  "watch.sh",
);

const patrolStub = `#!/usr/bin/env bash
echo "args: $*" >>"$PATROL_LOG"
case "\${PATROL_MODE:-quiet}" in
  quiet) echo '[]' ;;
  news) echo '[{"kind":"pr-merged","repo":"eyelock/ynw","number":1},{"kind":"ci-red","repo":"eyelock/ynh"}]' ;;
  fail) echo "boom" >&2; exit 1 ;;
  failnews) echo '[{"kind":"pr-merged","repo":"eyelock/ynw","number":7}]'; echo "close-merged: step failed" >&2; exit 3 ;;
  silent-error) echo '[{"kind":"pr-merged","repo":"eyelock/ynw","number":8},{"kind":"error","repo":"eyelock/ynh","detail":"gh pr list failed"}]'; exit 3 ;;
  silent-nolist) echo '[{"kind":"pr-merged","repo":"eyelock/ynw","number":9}]'; exit 3 ;;
  silent-text) echo "patrol: no repositories"; exit 3 ;;
esac
`;
const pushStub = `#!/usr/bin/env bash
echo "push args: $*" >>"$PUSH_LOG"
echo "gc every: \${BD_PUSH_GC_EVERY:-unset}" >>"$PUSH_LOG.gc"
case "\${PUSH_MODE:-pushed}" in
  pushed) echo '{"push":"pushed","detail":"ok"}' ;;
  timeout) echo '{"push":"timeout","detail":"slow"}'; exit 3 ;;
  fail) echo "garbage"; exit 3 ;;
  flip) n=$(cat "$FLIP_N" 2>/dev/null || echo 0); n=$((n+1)); echo $n >"$FLIP_N"
    case $n in 1|2|4) echo '{"push":"timeout","detail":"slow"}'; exit 3 ;; *) echo '{"push":"pushed","detail":"ok"}' ;; esac ;;
esac
`;

const readyStub = `#!/usr/bin/env bash
echo "ready args: $*" >>"$READY_LOG"
case "\${READY_MODE:-quiet}" in
  quiet) ;;
  news) echo '{"kind":"ready-for-review","bead":"w-1","url":"https://github.com/eyelock/ynh/pull/1"}' ;;
  fail) echo "no graph" >&2; exit 3 ;;
esac
`;

const delegateStub = `#!/usr/bin/env bash
echo "delegate args: $*" >>"$DELEGATE_LOG"
case "\${DELEGATE_MODE:-quiet}" in
  quiet) ;;
  news) echo '{"kind":"delegate-ended","session_id":"d-1"}' ;;
  fail) echo "delegate-runs: ynh ps failed (exit 1): no session" >&2; exit 3 ;;
esac
`;

function harness() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-watch-"));
  mkdirSync(join(dir, "wh", ".beads"), { recursive: true });
  mkdirSync(join(dir, "wh", "sub"));
  writeFileSync(join(dir, "patrol.sh"), patrolStub);
  writeFileSync(join(dir, "push.sh"), pushStub);
  writeFileSync(join(dir, "ready.sh"), readyStub);
  writeFileSync(join(dir, "delegates.sh"), delegateStub);
  const logs = {
    patrol: join(dir, "log"),
    push: join(dir, "pushlog"),
    ready: join(dir, "readylog"),
    delegates: join(dir, "delegatelog"),
  };
  return {
    dir,
    wh: join(dir, "wh"),
    log: (which) => {
      try {
        return readFileSync(logs[which], "utf8");
      } catch {
        return "";
      }
    },
    run: (env = {}, args = ["--dir", join(dir, "wh"), "--once"], opts = {}) => {
      const r = spawnSync("bash", [watch, ...args], {
        encoding: "utf8",
        cwd: opts.cwd,
        env: {
          ...process.env,
          PATROL_SH: join(dir, "patrol.sh"),
          BD_PUSH_SH: join(dir, "push.sh"),
          READY_SH: join(dir, "ready.sh"),
          READY_LOG: join(dir, "readylog"),
          DELEGATE_SH: join(dir, "delegates.sh"),
          DELEGATE_LOG: logs.delegates,
          PATROL_LOG: logs.patrol,
          PUSH_LOG: logs.push,
          FLIP_N: join(dir, "flipn"),
          ...env,
        },
      });
      return { ...r, lines: r.stdout.split("\n").filter(Boolean) };
    },
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

const withHarness = (name, fn) =>
  test(name, () => {
    const h = harness();
    try {
      fn(h);
    } finally {
      h.done();
    }
  });

withHarness(
  "a quiet patrol and a pushed graph print nothing; news prints one line per change",
  (h) => {
    assert.deepEqual(h.run({ PATROL_MODE: "quiet" }).lines, []);
    const news = h.run({ PATROL_MODE: "news" }).lines;
    assert.equal(news.length, 2);
    assert.equal(JSON.parse(news[0]).kind, "pr-merged");
  },
);

withHarness(
  "a failing patrol still prints its changes, then one failure line with stderr's first line",
  (h) => {
    assert.equal(h.run({ PATROL_MODE: "fail" }).lines[0], "patrol failed (exit 1): boom");
    const r = h.run({ PATROL_MODE: "failnews" });
    assert.equal(r.lines.length, 2);
    assert.equal(JSON.parse(r.lines[0]).number, 7);
    assert.equal(r.lines[1], "patrol failed (exit 3): close-merged: step failed");
  },
);

withHarness(
  "a failing patrol with empty stderr gives a short reason, not its whole JSON list again (ynw-h370u)",
  (h) => {
    const err = h.run({ PATROL_MODE: "silent-error" });
    assert.equal(err.lines.length, 3, "the change, the error item, the failure line");
    assert.equal(err.lines[2], "patrol failed (exit 3): gh pr list failed");
    const nolist = h.run({ PATROL_MODE: "silent-nolist" }).lines;
    assert.equal(nolist[1], "patrol failed (exit 3): no error given, see the lines above");
    const text = h.run({ PATROL_MODE: "silent-text" });
    assert.equal(text.lines.at(-1), "patrol failed (exit 3): patrol: no repositories");
    assert.ok(!text.lines.at(-1).includes("["));
  },
);

withHarness(
  "the Wheelhouse is found from the cwd, and a missing one or a missing patrol.sh is refused",
  (h) => {
    h.run({ PATROL_MODE: "quiet" }, ["--once"], { cwd: join(h.wh, "sub") });
    assert.equal(h.log("patrol").trim(), `args: --dir ${realpathSync(h.wh)}`);
    assert.equal(h.run({}, ["--once"], { cwd: h.dir }).status, 2);
    assert.equal(h.run({ PATROL_SH: join(h.dir, "none") }).status, 3);
  },
);

withHarness(
  "with no patrol skill beside it and no override, patrol.sh is not looked for in the Wheelhouse",
  (h) => {
    mkdirSync(join(h.wh, "scripts"));
    writeFileSync(join(h.wh, "scripts", "patrol.sh"), patrolStub);
    const r = h.run({ PATROL_SH: "" });
    assert.equal(r.status, 0, "the plugin's patrol skill sits beside this one");
    assert.equal(h.log("patrol"), "", "the Wheelhouse's own scripts/patrol.sh is never run");
  },
);

withHarness(
  "the push runs each tick on the Wheelhouse and reports only a timeout or a failure",
  (h) => {
    assert.deepEqual(h.run({ PUSH_MODE: "pushed" }).lines, []);
    assert.equal(h.log("push").trim(), `push args: --dir ${h.wh}`);
    assert.match(h.run({ PUSH_MODE: "timeout" }).lines[0], /^push timeout:/);
    assert.match(h.run({ PUSH_MODE: "fail" }).lines[0], /^push failed:/);
    assert.match(h.run({ BD_PUSH_SH: join(h.dir, "none") }).lines[0], /^push failed:/);
    const before = h.log("push").split("\n").filter(Boolean).length;
    h.run({ PATROL_MODE: "fail" });
    assert.equal(
      h.log("push").split("\n").filter(Boolean).length,
      before + 1,
      "a failed patrol does not skip the push",
    );
  },
);

withHarness(
  "a run of failed pushes prints one line; a success resets it so the next failure prints again",
  (h) => {
    const ticks = ["--dir", h.wh, "--interval", "0"];
    const count = (r, re) => r.lines.filter((l) => re.test(l)).length;
    assert.equal(
      count(h.run({ PUSH_MODE: "fail", WATCH_MAX_TICKS: "4" }, ticks), /^push failed/),
      1,
    );
    assert.equal(
      count(
        h.run({ BD_PUSH_SH: join(h.dir, "none"), WATCH_MAX_TICKS: "3" }, ticks),
        /^push failed/,
      ),
      1,
    );
    assert.equal(
      count(h.run({ PUSH_MODE: "flip", WATCH_MAX_TICKS: "4" }, ticks), /^push timeout/),
      2,
    );
  },
);

withHarness(
  "the default push is the work-graph skill's bd-push.sh beside the watch's skill",
  (h) => {
    const r = h.run({ BD_PUSH_SH: "" });
    assert.equal(r.status, 0, r.stderr);
    assert.ok(!/not found/.test(r.stdout), "bd-push.sh is found in the plugin");
  },
);

withHarness(
  "the GC interval the Wheelhouse sets in the watch's environment reaches bd-push.sh",
  (h) => {
    h.run({ BD_PUSH_GC_EVERY: "720" });
    assert.equal(readFileSync(join(h.dir, "pushlog.gc"), "utf8").trim(), "gc every: 720");
  },
);

withHarness(
  "the record sensor runs each tick, prints its lines and one failure line per run",
  (h) => {
    assert.deepEqual(h.run({ READY_MODE: "quiet" }).lines, []);
    assert.match(h.log("ready"), /ready args: --dir .*wh/);
    const news = h.run({ READY_MODE: "news" }).lines;
    assert.equal(news.length, 1);
    assert.equal(JSON.parse(news[0]).kind, "ready-for-review");
    const fail = h.run({ READY_MODE: "fail", WATCH_MAX_TICKS: "3" }, [
      "--dir",
      h.wh,
      "--interval",
      "0",
    ]);
    assert.deepEqual(fail.lines, ["ready-for-review failed (exit 3): no graph"]);
  },
);

withHarness(
  "the default sensor is ready-for-review.sh beside watch.sh, and a missing one is skipped",
  (h) => {
    const r = h.run({ READY_SH: "" });
    assert.ok(!/not found/.test(r.stdout), "ready-for-review.sh is found in the plugin");
    assert.ok(!/ready-for-review failed: .*not found/.test(r.stdout));
    assert.deepEqual(h.run({ READY_SH: join(h.dir, "none") }).lines, []);
  },
);

withHarness(
  "the delegate check runs each tick, passes --owner, and prints one failure line per run",
  (h) => {
    const news = h.run({ DELEGATE_MODE: "news" }, [
      "--dir",
      h.wh,
      "--once",
      "--owner",
      "s-1",
    ]).lines;
    assert.deepEqual(
      news.map((l) => JSON.parse(l).session_id),
      ["d-1"],
    );
    assert.equal(h.log("delegates").trim(), `delegate args: --dir ${h.wh} --owner s-1`);
    const fail = h.run({ DELEGATE_MODE: "fail", WATCH_MAX_TICKS: "3" }, [
      "--dir",
      h.wh,
      "--interval",
      "0",
    ]);
    assert.deepEqual(fail.lines, [
      "delegate-runs failed (exit 3): ynh ps failed (exit 1): no session",
    ]);
    assert.match(h.run({ DELEGATE_SH: join(h.dir, "none") }).lines[0], /^delegate-runs failed/);
  },
);

withHarness("--delegates-only runs no patrol, sensor or push", (h) => {
  const r = h.run({ DELEGATE_MODE: "news", PATROL_SH: join(h.dir, "none") }, [
    "--dir",
    h.wh,
    "--once",
    "--delegates-only",
  ]);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.lines.length, 1);
  assert.deepEqual([h.log("patrol"), h.log("ready"), h.log("push")], ["", "", ""]);
});
