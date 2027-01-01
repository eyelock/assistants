// One live session per seat: the hold is a local file, .wheelhouse/sessions/<seat>.json (assistants #458; it was
// a session bead, #179). wake.sh takes it, a second wake is refused with the holder named, --force takes it over
// and logs the takeover, --end releases it, and a crashed holder stays held until forced, unless its ynh session
// is gone or its end marked it. None of that calls bd on the machine of the seat's last start; a start from
// another machine makes exactly one bd write. The cases run the real wake.sh and session.sh from the layout ynh
// installs, with bd and ynm stubbed (bd reads answer an empty graph and every write fails, so no case needs a working bd; it logs every call).
// A session is told apart by WAKE_SESSION_TOKEN, or by CLAUDE_CODE_SESSION_ID, the variable Claude Code sets.
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const roster = {
  seats: [
    {
      name: "Hynde",
      group: "workers",
      command: "hynde",
      harness: "harnesses/hynde",
      mandate: "Build.",
    },
    { name: "Hq", group: "desk", command: "hq", harness: ".", mandate: "Talk with the human." },
  ],
  humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
};

function wheelhouse() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-session-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  spawnSync("git", ["init", "-q", "-b", "main", "."], { cwd: dir });
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify(roster),
  );
  mkdirSync(join(dir, "harnesses", "hynde"), { recursive: true });
  writeFileSync(
    join(dir, "harnesses", "hynde", "AGENTS.md"),
    "**Mandate:** Build one bead at a time.\n",
  );
  // The layout ynh installs: the wake skill's scripts beside the work-graph skill's.
  for (const [skill, files] of [
    ["wake", ["wake.sh", "session.sh", "sync.sh", "render-wake.jq", "limit-wake.jq"]],
    ["work-graph", ["memory.sh", "wheelhouse-lib.sh"]],
  ]) {
    mkdirSync(join(dir, "plugin", "skills", skill, "scripts"), { recursive: true });
    for (const f of files)
      copyFileSync(
        join(plugin, "skills", skill, "scripts", f),
        join(dir, "plugin", "skills", skill, "scripts", f),
      );
  }
  mkdirSync(join(dir, "bin"));
  // ynm records what it is asked to remember; bd logs every call and answers `list` from bd-list.json.
  writeFileSync(
    join(dir, "bin", "ynm"),
    `#!/bin/sh\necho "$@" >> "${dir}/ynm.log"\ncase "$1" in remember) echo '{"memoryId":"01ABCDEFGHJKMNPQRSTVWXYZ01"}' ;; *) echo '[]' ;; esac\n`,
  );
  writeFileSync(
    join(dir, "bin", "bd"),
    `#!/bin/sh\necho "$@" >> "${dir}/bd.log"\ncase "$1" in list | ready) if [ -f "${dir}/bd-list.json" ]; then cat "${dir}/bd-list.json"; else echo '[]'; fi; exit 0 ;; esac\nexit 1\n`,
  );
  // A ynh that lists no session: fast, and a hold records no ynh id ("cannot tell") unless a case stubs one.
  writeFileSync(join(dir, "bin", "ynh"), `#!/bin/sh\necho '{"sessions":[]}'\n`);
  for (const f of ["ynm", "bd", "ynh"]) chmodSync(join(dir, "bin", f), 0o755);
  return dir;
}
const bdCalls = (dir) =>
  existsSync(join(dir, "bd.log"))
    ? readFileSync(join(dir, "bd.log"), "utf8").split("\n").filter(Boolean)
    : [];
const bdWrites = (dir) => bdCalls(dir).filter((c) => /^(create|comments|update|close)\b/.test(c));
const sessionCalls = (dir) => bdCalls(dir).filter((c) => /^list .*--label session:hynde/.test(c));
const holdPath = (dir) => join(dir, ".wheelhouse", "sessions", "hynde.json");
const hold = (dir) => JSON.parse(readFileSync(holdPath(dir), "utf8"));
const env = (dir, token, extra = {}) => ({
  ...process.env,
  PATH: `${join(dir, "bin")}:${process.env.PATH}`,
  BEADS_ACTOR: "",
  CLAUDE_CODE_SESSION_ID: "",
  YNH_DELEGATION_RECORD: "",
  WAKE_HEADLESS: "",
  YNH_SESSION_ID: "",
  TMPDIR: dir,
  WAKE_SESSION_TOKEN: token,
  WAKE_MACHINE: "laptop",
  WL_RETRIES: "1",
  ...extra,
});

// One session of a seat, told apart from another by its token.
function run(dir, token, args, extra = {}) {
  return spawnSync(
    "bash",
    [
      join(dir, "plugin", "skills", "wake", "scripts", "wake.sh"),
      "--seat",
      "hynde",
      "--no-sync",
      ...args,
    ],
    { cwd: dir, encoding: "utf8", env: env(dir, token, extra) },
  );
}
const wake = (dir, token, extra = [], e = {}) => run(dir, token, ["--format", "json", ...extra], e);
const end = (dir, token, e = {}) => run(dir, token, ["--end"], e);
const session = (dir, token, e = {}) => JSON.parse(wake(dir, token, [], e).stdout).session;
// session.sh by itself.
const sess = (dir, token, args, extra = {}) =>
  spawnSync(
    "bash",
    [
      join(dir, "plugin", "skills", "wake", "scripts", "session.sh"),
      ...args,
      "--seat",
      "hynde",
      "--dir",
      dir,
    ],
    { cwd: dir, encoding: "utf8", env: env(dir, token, extra) },
  );
const out = (r) => JSON.parse(r.stdout);

// `ynh ps --json` with the given live sessions (null: ps fails). A session is listed by the pid of the process
// the wake runs under, so its id is the one the run lives in.
function stubYnh(dir, ids, { pid = process.pid } = {}) {
  const body =
    ids === null
      ? "exit 1"
      : `echo '${JSON.stringify({ sessions: ids.map((id) => (typeof id === "string" ? { session_id: id, status: "live", vendor_pid: pid, wrapper_pid: pid } : { session_id: id.id, status: "live", vendor_pid: id.pid, wrapper_pid: id.pid })) })}'`;
  writeFileSync(join(dir, "bin", "ynh"), `#!/bin/sh\n${body}\n`);
  chmodSync(join(dir, "bin", "ynh"), 0o755);
}
const cleanup = (dir) => rmSync(dir, { recursive: true, force: true });

test("start, a second start refused, end and restart all work with every bd write failing", () => {
  const dir = wheelhouse();
  try {
    const first = wake(dir, "aaa");
    assert.equal(first.status, 0, first.stderr);
    const s = JSON.parse(first.stdout).session;
    assert.equal(s.state, "held");
    assert.equal(hold(dir).token, "aaa");
    // A second start is refused, names the holder, and changes nothing.
    const second = wake(dir, "bbb");
    assert.equal(second.status, 4);
    const refused = JSON.parse(second.stdout).session;
    assert.equal(refused.state, "refused");
    assert.match(refused.holder.label, /session aaa/);
    assert.ok(refused.holder.started);
    assert.equal(hold(dir).token, "aaa");
    assert.match(
      run(dir, "bbb", ["--format", "text"]).stdout,
      /Another session of hynde holds the seat/,
    );
    // Only the holder releases it.
    assert.equal(JSON.parse(end(dir, "bbb").stdout).session, "not-yours");
    assert.equal(hold(dir).token, "aaa");
    assert.equal(JSON.parse(end(dir, "aaa").stdout).session, "released");
    assert.equal(existsSync(holdPath(dir)), false, "release deletes the file");
    assert.equal(session(dir, "bbb").state, "held");
    assert.equal(hold(dir).token, "bbb");
  } finally {
    cleanup(dir);
  }
});

test("the sessions folder is git-ignored, so a hold never shows in git status", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(
      spawnSync("git", ["check-ignore", "-q", ".wheelhouse/sessions/hynde.json"], { cwd: dir })
        .status,
      0,
    );
    const status = spawnSync("git", ["status", "--short", "--untracked-files=all"], {
      cwd: dir,
      encoding: "utf8",
    }).stdout;
    assert.doesNotMatch(status, /sessions/);
  } finally {
    cleanup(dir);
  }
});

test("a start on the same machine as the last start makes no bd call; a start on a different one makes exactly one write", () => {
  const dir = wheelhouse();
  try {
    // No marker bead yet: the one write is its creation.
    writeFileSync(join(dir, "bd-list.json"), "[]");
    const a = session(dir, "aaa");
    assert.equal(a.state, "held");
    assert.deepEqual(
      a.machineChanged,
      { from: null, to: "laptop", bd: "failed" },
      "the stub's create fails",
    );
    assert.equal(bdWrites(dir).length, 1);
    assert.match(bdWrites(dir)[0], /^create Session: hynde .*--labels session:hynde/);
    // Same machine, again and again: no bd call at all.
    assert.equal(JSON.parse(end(dir, "aaa").stdout).session, "released");
    assert.equal(session(dir, "bbb").machineChanged, undefined);
    assert.equal(JSON.parse(end(dir, "bbb").stdout).session, "released");
    assert.equal(
      sessionCalls(dir).length,
      1,
      "only the first start asked bd about the session marker",
    );
    // A different machine, with the seat's marker bead in place: one comment on it, and nothing else written.
    writeFileSync(
      join(dir, "bd-list.json"),
      JSON.stringify([{ id: "ss-1", status: "open", created_at: "2026-12-01T00:00:00Z" }]),
    );
    const before = bdWrites(dir).length;
    const c = session(dir, "ccc", { WAKE_MACHINE: "desktop" });
    assert.equal(c.state, "held");
    assert.equal(c.machineChanged.from, "laptop");
    assert.equal(c.machineChanged.to, "desktop");
    const writes = bdWrites(dir).slice(before);
    assert.equal(writes.length, 1);
    assert.match(writes[0], /^comments add ss-1 Start at .* on desktop/);
    // Back on the first machine's name: the machine file says desktop now, so that is one write again.
    assert.equal(
      JSON.parse(end(dir, "ccc", { WAKE_MACHINE: "desktop" }).stdout).session,
      "released",
    );
    assert.equal(session(dir, "ddd", { WAKE_MACHINE: "desktop" }).machineChanged, undefined);
  } finally {
    cleanup(dir);
  }
});

test("a successful machine-change write is reported as written, and the wake says the start was elsewhere", () => {
  const dir = wheelhouse();
  try {
    writeFileSync(
      join(dir, "bd-list.json"),
      JSON.stringify([{ id: "ss-1", status: "open", created_at: "2026-12-01T00:00:00Z" }]),
    );
    writeFileSync(
      join(dir, "bin", "bd"),
      `#!/bin/sh\necho "$@" >> "${dir}/bd.log"\ncase "$1" in list | ready) cat "${dir}/bd-list.json"; exit 0 ;; comments) exit 0 ;; esac\nexit 1\n`,
    );
    writeFileSync(join(dir, ".wheelhouse-machine-seed"), "");
    mkdirSync(join(dir, ".wheelhouse", "sessions"), { recursive: true });
    writeFileSync(join(dir, ".wheelhouse", "sessions", "hynde.machine"), "other\n");
    const r = run(dir, "aaa", ["--format", "text"]);
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /Started on a different machine/);
    assert.match(r.stdout, /on other/);
    assert.equal(
      readFileSync(join(dir, ".wheelhouse", "sessions", "hynde.machine"), "utf8").trim(),
      "laptop",
    );
    assert.equal(bdWrites(dir).length, 1);
  } finally {
    cleanup(dir);
  }
});

test("headless delegate runs take no hold: two run at once, and an interactive session is unaffected", () => {
  const dir = wheelhouse();
  const headless = { YNH_DELEGATION_RECORD: "/tmp/record.json" };
  try {
    const a = run(dir, "aaa", ["--format", "json"], headless);
    const b = run(dir, "bbb", ["--format", "json"], headless);
    assert.equal(JSON.parse(a.stdout).session.state, "headless");
    assert.equal(JSON.parse(b.stdout).session.state, "headless");
    assert.equal(existsSync(holdPath(dir)), false);
    assert.equal(session(dir, "ccc").state, "held");
    assert.equal(wake(dir, "ddd").status, 4);
    assert.equal(JSON.parse(run(dir, "eee", ["--end"], headless).stdout).session, "headless");
    assert.equal(hold(dir).token, "ccc", "the interactive hold is still held");
    assert.equal(JSON.parse(end(dir, "ccc").stdout).session, "released");
  } finally {
    cleanup(dir);
  }
});

test("a forced start takes the hold over, appends one line to forced.log and writes a report note to the desk", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    const forced = wake(dir, "bbb", ["--force"]);
    assert.equal(forced.status, 0, forced.stderr);
    const s = JSON.parse(forced.stdout).session;
    assert.equal(s.state, "forced");
    assert.match(s.replaced.label, /session aaa/);
    assert.equal(hold(dir).token, "bbb");
    const log = readFileSync(join(dir, ".wheelhouse", "sessions", "forced.log"), "utf8")
      .trim()
      .split("\n");
    assert.equal(log.length, 1);
    assert.match(log[0], /hynde\tforced by hynde session bbb\ttook over from hynde session aaa/);
    const note = readFileSync(join(dir, "ynm.log"), "utf8");
    assert.match(note, /remember .*--namespace wheelhouse\/hq\/seat\/hq .*--tags report/);
    assert.match(note, /Forced start at .*took the hold of seat hynde from hynde session aaa/);
    assert.match(run(dir, "ccc", ["--format", "text", "--force"]).stdout, /Forced start/);
    assert.equal(
      readFileSync(join(dir, ".wheelhouse", "sessions", "forced.log"), "utf8")
        .trim()
        .split("\n").length,
      2,
    );
  } finally {
    cleanup(dir);
  }
});

test("a crashed holder stays held until a start is forced", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    // No end ever runs: nothing lapses, nothing reclaims it.
    assert.equal(wake(dir, "bbb").status, 4);
    assert.equal(wake(dir, "bbb").status, 4);
    assert.equal(wake(dir, "bbb", ["--force"]).status, 0);
    assert.equal(hold(dir).token, "bbb");
  } finally {
    cleanup(dir);
  }
});

test("the token comes from CLAUDE_CODE_SESSION_ID, so a refused session's end leaves the live hold alone", () => {
  const dir = wheelhouse();
  try {
    const live = { CLAUDE_CODE_SESSION_ID: "11111111-live" };
    const other = { CLAUDE_CODE_SESSION_ID: "22222222-other" };
    assert.equal(wake(dir, "", [], live).status, 0);
    assert.equal(wake(dir, "", [], other).status, 4);
    assert.equal(JSON.parse(end(dir, "", other).stdout).session, "not-yours");
    assert.equal(existsSync(holdPath(dir)), true);
    assert.equal(JSON.parse(end(dir, "", live).stdout).session, "released");
  } finally {
    cleanup(dir);
  }
});

test("with no session id at all, a refused session's end releases nothing, and the live one's end still does", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "").status, 0);
    assert.equal(wake(dir, "").status, 4);
    assert.equal(JSON.parse(end(dir, "").stdout).session, "not-yours");
    assert.equal(existsSync(holdPath(dir)), true);
    assert.equal(JSON.parse(end(dir, "").stdout).session, "released");
    assert.equal(existsSync(holdPath(dir)), false);
  } finally {
    cleanup(dir);
  }
});

test("with no session id, two refused sessions ending in any order leave the live hold intact", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "").status, 0);
    assert.equal(wake(dir, "").status, 4);
    assert.equal(wake(dir, "").status, 4);
    assert.equal(JSON.parse(end(dir, "").stdout).session, "not-yours");
    assert.equal(JSON.parse(end(dir, "").stdout).session, "not-yours");
    assert.equal(existsSync(holdPath(dir)), true, "still held");
    assert.equal(JSON.parse(end(dir, "").stdout).session, "released");
  } finally {
    cleanup(dir);
  }
});

test("three starts at once: exactly one holds the seat, the others are refused naming it", async () => {
  const dir = wheelhouse();
  try {
    const go = (token) =>
      new Promise((resolve) => {
        const p = spawn(
          "bash",
          [
            join(dir, "plugin", "skills", "wake", "scripts", "session.sh"),
            "take",
            "--seat",
            "hynde",
            "--dir",
            dir,
          ],
          { cwd: dir, env: env(dir, token) },
        );
        let buf = "";
        p.stdout.on("data", (d) => {
          buf += d;
        });
        p.on("close", () => resolve(JSON.parse(buf)));
      });
    const results = await Promise.all(["a1", "b2", "c3"].map(go));
    const held = results.filter((r) => r.state === "held");
    const refused = results.filter((r) => r.state === "refused");
    assert.equal(held.length, 1, JSON.stringify(results));
    assert.equal(refused.length, 2);
    for (const r of refused) assert.match(r.holder.label, new RegExp(`session ${hold(dir).token}`));
  } finally {
    cleanup(dir);
  }
});

test("a release that could not finish is owed, and the same session's next start takes the hold back", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    // The earlier release failed: it left its note, which names this machine's folder and the seat.
    const hash = spawnSync("sh", ["-c", `printf %s "$PWD" | shasum -a 256 | cut -c1-8`], {
      cwd: dir,
      encoding: "utf8",
    }).stdout.trim();
    writeFileSync(join(dir, `wheelhouse-session-release-owed.${hash}.hynde`), "aaa\n");
    const r = JSON.parse(wake(dir, "aaa").stdout).session;
    assert.equal(r.state, "held");
    assert.equal(r.resumed, true);
    assert.match(
      run(dir, "aaa", ["--format", "text"]).stdout,
      /Another session|Hold taken back|hynde/,
    );
    // Without the note the same token is still refused: another subagent of the seat may be live.
    assert.equal(wake(dir, "aaa").status, 4);
  } finally {
    cleanup(dir);
  }
});

test("a hold whose ynh session is gone is taken back with nobody forcing it; a live holder is still refused (assistants #440)", () => {
  const dir = wheelhouse();
  try {
    stubYnh(dir, ["live-1"]);
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(hold(dir).ynh, "live-1");
    assert.equal(wake(dir, "bbb").status, 4, "the holder is listed by ynh ps");
    stubYnh(dir, ["new-2"]);
    const r = wake(dir, "bbb");
    assert.equal(r.status, 0, r.stderr);
    const s = JSON.parse(r.stdout).session;
    assert.equal(s.state, "held");
    assert.match(s.recovered.label, /session aaa/);
    assert.equal(hold(dir).token, "bbb");
  } finally {
    cleanup(dir);
  }
});

test("when liveness cannot be told, the hold is refused and --force stays", () => {
  const dir = wheelhouse();
  try {
    stubYnh(dir, []);
    // A hold with no ynh id (taken outside ynh): cannot tell.
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(wake(dir, "bbb").status, 4);
    assert.equal(wake(dir, "bbb", ["--force"]).status, 0);
    // A hold with an ynh id but ynh ps failing: cannot tell.
    assert.equal(end(dir, "bbb").status, 0);
    stubYnh(dir, ["live-1"]);
    assert.equal(wake(dir, "ddd").status, 0);
    stubYnh(dir, null);
    assert.equal(wake(dir, "eee").status, 4);
  } finally {
    cleanup(dir);
  }
});

test("a delegate records its own session, the nearest listed ancestor, not the parent's inherited id (assistants #445)", () => {
  const dir = wheelhouse();
  try {
    stubYnh(dir, [
      { id: "desk-1", pid: process.ppid },
      { id: "delegate-2", pid: process.pid },
    ]);
    assert.equal(wake(dir, "aaa", [], { YNH_SESSION_ID: "desk-1" }).status, 0);
    assert.equal(hold(dir).ynh, "delegate-2");
    // The delegate ends while the desk lives: its hold is dead and the next start takes it back unforced.
    stubYnh(dir, [{ id: "desk-1", pid: process.ppid }]);
    assert.equal(
      JSON.parse(wake(dir, "bbb", [], { YNH_SESSION_ID: "desk-1" }).stdout).session.state,
      "held",
    );
    assert.equal(hold(dir).token, "bbb");
    // A delegate that is still listed holds live: never taken.
    assert.equal(end(dir, "bbb").status, 0);
    stubYnh(dir, [
      { id: "desk-1", pid: process.ppid },
      { id: "delegate-3", pid: process.pid },
    ]);
    assert.equal(wake(dir, "ccc").status, 0);
    stubYnh(dir, [{ id: "delegate-3", pid: process.pid }]);
    assert.equal(wake(dir, "ddd").status, 4);
  } finally {
    cleanup(dir);
  }
});

test("session.sh ended writes the token to the git-ignored marker with no bd call; a vendor with no token writes none", () => {
  const dir = wheelhouse();
  try {
    assert.deepEqual(out(sess(dir, "aaa", ["ended"])), { state: "marked" });
    const marker = join(dir, ".wheelhouse", "sessions", "hynde.ended");
    assert.equal(readFileSync(marker, "utf8").trim(), "aaa");
    assert.equal(
      spawnSync("git", ["check-ignore", "-q", ".wheelhouse/sessions/hynde.ended"], { cwd: dir })
        .status,
      0,
    );
    assert.deepEqual(out(sess(dir, "", ["ended"])), { state: "no-token" });
    assert.equal(bdCalls(dir).length, 0, "ended makes no bd call");
    assert.equal(sess(dir, "aaa", ["take"]).status, 0);
    assert.equal(
      sessionCalls(dir).length,
      1,
      "the first take on a machine asks bd once, for the marker",
    );
  } finally {
    cleanup(dir);
  }
});

test("a start takes the hold of a session that ended without releasing it, no --force", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    // The end marked the session, then its release did not finish.
    assert.equal(out(sess(dir, "aaa", ["ended"])).state, "marked");
    const r = wake(dir, "bbb");
    assert.equal(r.status, 0, r.stderr);
    const s = JSON.parse(r.stdout).session;
    assert.equal(s.state, "held");
    assert.equal(s.tookEnded, true);
    assert.match(s.replaced.label, /session aaa/);
    assert.equal(hold(dir).token, "bbb");
    assert.match(run(dir, "ccc", ["--format", "text"]).stdout, /Another session of hynde/);
  } finally {
    cleanup(dir);
  }
});

test("a live holder is not taken: its token is not marked, so another start is refused", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(out(sess(dir, "zzz", ["ended"])).state, "marked");
    assert.equal(wake(dir, "bbb").status, 4);
    assert.equal(hold(dir).token, "aaa");
  } finally {
    cleanup(dir);
  }
});

test("a session resumed after its end keeps its token and its new hold is not mistaken for an ended one", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(JSON.parse(end(dir, "aaa").stdout).session, "released");
    assert.equal(wake(dir, "aaa").status, 0, "the resumed session holds again");
    assert.equal(wake(dir, "bbb").status, 4, "its new hold is live, so it is not taken");
  } finally {
    cleanup(dir);
  }
});

test("a start with the hold's own token and an ended mark but no owed release is refused: a sibling run sharing the token may be live", () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(out(sess(dir, "aaa", ["ended"])).state, "marked");
    assert.equal(wake(dir, "aaa").status, 4);
    assert.equal(hold(dir).token, "aaa");
  } finally {
    cleanup(dir);
  }
});

test("two starts at once on an ended hold: only one takes it, the other is refused naming it", async () => {
  const dir = wheelhouse();
  try {
    assert.equal(wake(dir, "aaa").status, 0);
    assert.equal(out(sess(dir, "aaa", ["ended"])).state, "marked");
    const go = (token) =>
      new Promise((resolve) => {
        const p = spawn(
          "bash",
          [
            join(dir, "plugin", "skills", "wake", "scripts", "session.sh"),
            "take",
            "--seat",
            "hynde",
            "--dir",
            dir,
          ],
          { cwd: dir, env: env(dir, token) },
        );
        let buf = "";
        p.stdout.on("data", (d) => {
          buf += d;
        });
        p.on("close", () => resolve(JSON.parse(buf)));
      });
    const results = await Promise.all(["b1", "c2"].map(go));
    assert.equal(results.filter((r) => r.state === "held").length, 1, JSON.stringify(results));
    const refused = results.find((r) => r.state === "refused");
    assert.ok(refused, JSON.stringify(results));
    assert.match(refused.holder.label, new RegExp(`session ${hold(dir).token}`));
  } finally {
    cleanup(dir);
  }
});

test("with no session token, a release that finds no hold says so, and an unreadable hold file still names the holder", () => {
  const dir = wheelhouse();
  try {
    assert.equal(out(sess(dir, "aaa", ["release"])).state, "not-held");
    mkdirSync(join(dir, ".wheelhouse", "sessions"), { recursive: true });
    writeFileSync(holdPath(dir), "not json");
    const r = out(sess(dir, "bbb", ["take"]));
    assert.equal(r.state, "refused");
    assert.equal(r.holder.label, "an earlier session");
  } finally {
    cleanup(dir);
  }
});
