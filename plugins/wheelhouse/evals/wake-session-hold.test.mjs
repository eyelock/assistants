// One live session per seat (assistants #179): wake.sh takes the seat's session bead, a second wake is
// refused with the holder named, --force takes the hold over and comments which session it replaced,
// --end (the handoff) releases it, and a crashed holder stays held until forced. The cases run the real
// wake.sh and session.sh from the layout ynh installs, against the real `bd` in a scratch graph
// (skipped when bd is not installed), with ynm stubbed. A session is told apart by WAKE_SESSION_TOKEN,
// or by CLAUDE_CODE_SESSION_ID, the variable Claude Code sets.
//
// CI has no bd, so the cases that need the real one are skipped there: CI runs only the case with a
// stubbed bd. These cases verify take, refuse, force and release only where bd is installed (run them
// locally before a change to session.sh or wake.sh).
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const hasBd = spawnSync("bd", ["--version"]).status === 0;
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

function wheelhouse({ realBd = true } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-session-"));
  const bd = (...args) => spawnSync("bd", args, { cwd: dir, encoding: "utf8" });
  spawnSync("git", ["init", "-q", "-b", "main", "."], { cwd: dir });
  if (realBd) assert.equal(bd("init", "--skip-agents", "--prefix", "ss").status, 0);
  mkdirSync(join(dir, "skills", "roster", "assets"), { recursive: true });
  writeFileSync(join(dir, "skills", "roster", "assets", "roster.json"), JSON.stringify(roster));
  mkdirSync(join(dir, "harnesses", "hynde"), { recursive: true });
  writeFileSync(
    join(dir, "harnesses", "hynde", "AGENTS.md"),
    "**Mandate:** Build one bead at a time.\n",
  );
  // The layout ynh installs: the wake skill's scripts beside the work-graph skill's.
  for (const [skill, files] of [
    ["wake", ["wake.sh", "session.sh", "sync.sh", "render-wake.jq"]],
    ["work-graph", ["memory.sh", "wheelhouse-lib.sh"]],
  ]) {
    mkdirSync(join(dir, "plugin", "skills", skill, "scripts"), { recursive: true });
    for (const f of files) {
      try {
        copyFileSync(
          join(plugin, "skills", skill, "scripts", f),
          join(dir, "plugin", "skills", skill, "scripts", f),
        );
      } catch {
        // sync.sh and render-wake.jq exist only once the wake split lands: the script reads without them.
      }
    }
  }
  mkdirSync(join(dir, "bin"));
  writeFileSync(join(dir, "bin", "ynm"), "#!/bin/sh\necho '[]'\n");
  chmodSync(join(dir, "bin", "ynm"), 0o755);
  return { dir, bd };
}

// One session of a seat, told apart from another by its token.
function run(dir, token, args, env = {}) {
  return spawnSync(
    "bash",
    [
      join(dir, "plugin", "skills", "wake", "scripts", "wake.sh"),
      "--seat",
      "hynde",
      "--no-sync",
      ...args,
    ],
    {
      cwd: dir,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        BEADS_ACTOR: "",
        CLAUDE_CODE_SESSION_ID: "",
        YNH_DELEGATION_RECORD: "",
        WAKE_HEADLESS: "",
        YNH_SESSION_ID: "",
        TMPDIR: dir,
        WAKE_SESSION_TOKEN: token,
        ...env,
      },
    },
  );
}
const wake = (dir, token, extra = [], env = {}) =>
  run(dir, token, ["--format", "json", ...extra], env);
const end = (dir, token) => run(dir, token, ["--end"]);
// The seat's live session bead: a closed one is a surplus a lost first-use race left behind.
const sessionBead = ({ bd }) =>
  JSON.parse(bd("list", "--label", "session:hynde", "--all", "--json").stdout).find(
    (b) => b.status !== "closed",
  );

test("a first wake takes the seat's session bead, and the bead is not work", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    const r = wake(w.dir, "aaa");
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.equal(out.session.state, "held");
    const bead = sessionBead(w);
    assert.equal(bead.status, "in_progress");
    assert.equal(bead.assignee, "hynde");
    assert.equal(JSON.parse(bead.notes).token, "aaa");
    assert.deepEqual(out.inProgress, [], "the hold is not the seat's work in progress");
    // Released, the bead is open and unassigned, and still not offered as work.
    assert.equal(JSON.parse(end(w.dir, "aaa").stdout).session, "released");
    assert.deepEqual(JSON.parse(wake(w.dir, "aaa").stdout).unassignedReady, []);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a second wake is refused, names the holder and when it started, and changes nothing", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    const before = sessionBead(w);
    const json = wake(w.dir, "bbb");
    assert.equal(json.status, 4, json.stderr);
    const refused = JSON.parse(json.stdout);
    assert.equal(refused.refused, true);
    assert.match(refused.session.holder.label, /session aaa/);
    assert.equal(refused.session.holder.started, JSON.parse(before.notes).started);
    const text = run(w.dir, "bbb", ["--format", "text"]);
    assert.equal(text.status, 4);
    assert.match(text.stdout, /# Not waking: hynde is already live/);
    assert.match(text.stdout, /session aaa, started \d{4}-\d\d-\d\dT/);
    assert.match(text.stdout, /do not run wake\.sh --force yourself/);
    assert.deepEqual(sessionBead(w).notes, before.notes, "the holder is still the first session");
    assert.doesNotMatch(text.stdout, /Who you are/, "a refused wake reads nothing else");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("headless delegate runs take no hold: two run at once, and an interactive session is unaffected", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  const headless = { YNH_DELEGATION_RECORD: "/tmp/record.json" };
  try {
    const a = run(w.dir, "aaa", ["--format", "json"], headless);
    const b = run(w.dir, "bbb", ["--format", "json"], headless);
    assert.equal(a.status, 0, a.stderr);
    assert.equal(b.status, 0, b.stderr);
    assert.equal(JSON.parse(a.stdout).session.state, "headless");
    assert.equal(JSON.parse(b.stdout).session.state, "headless");
    assert.equal(sessionBead(w), undefined, "a headless run makes and takes no session bead");
    // An interactive session still takes the hold and refuses a second interactive one.
    assert.equal(JSON.parse(wake(w.dir, "ccc").stdout).session.state, "held");
    assert.equal(wake(w.dir, "ddd").status, 4);
    // A headless run neither is refused by that hold nor releases it.
    assert.equal(run(w.dir, "eee", ["--format", "json"], headless).status, 0);
    assert.equal(JSON.parse(run(w.dir, "eee", ["--end"], headless).stdout).session, "headless");
    assert.equal(sessionBead(w).status, "in_progress", "the interactive hold is still held");
    assert.equal(JSON.parse(end(w.dir, "ccc").stdout).session, "released");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a forced wake takes the hold over and comments which session it replaced", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    const r = wake(w.dir, "bbb", ["--force"]);
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.equal(out.session.state, "forced");
    assert.match(out.session.replaced.label, /session aaa/);
    const bead = sessionBead(w);
    assert.equal(JSON.parse(bead.notes).token, "bbb");
    assert.equal(bead.status, "in_progress");
    const comments = w.bd("comments", bead.id).stdout.replace(/\s+/g, " ");
    assert.match(comments, /Forced start/);
    assert.match(comments, /session bbb took over this hold from hynde session aaa/);
    const text = run(w.dir, "ccc", ["--format", "text", "--force"]);
    assert.match(
      text.stdout,
      /\*\*Forced start:\*\* you took this seat over from hynde session bbb/,
    );
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a handoff releases the hold, so the next start is not refused; only the holder releases it", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    // A refused session's own session-end hook runs --end too: it must leave the live session's hold alone.
    assert.equal(JSON.parse(end(w.dir, "bbb").stdout).session, "not-yours");
    assert.equal(sessionBead(w).status, "in_progress");
    assert.equal(JSON.parse(end(w.dir, "aaa").stdout).session, "released");
    const bead = sessionBead(w);
    assert.equal(bead.status, "open");
    assert.equal(bead.assignee, undefined);
    assert.equal(wake(w.dir, "bbb").status, 0, "the seat can start again");
    assert.equal(
      JSON.parse(end(w.dir, "aaa").stdout).session,
      "not-yours",
      "the old session no longer holds it",
    );
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a crashed holder stays held, with no lease to lapse and nothing to reclaim, until a start is forced", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    // The holder crashes: no --end. The hold is a plain claim, so no lease lapses for bd's reclaim to free.
    assert.doesNotMatch(w.bd("show", sessionBead(w).id).stdout, /Lease:/);
    assert.equal(wake(w.dir, "bbb").status, 4, "still held");
    assert.equal(wake(w.dir, "bbb").status, 4, "and still");
    assert.equal(wake(w.dir, "bbb", ["--force"]).status, 0, "until a start is forced");
    assert.equal(wake(w.dir, "ccc").status, 4, "and then the forcing session holds it");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a bd that cannot be read never stops a wake: the block says the check was not made", () => {
  const w = wheelhouse({ realBd: false });
  try {
    writeFileSync(join(w.dir, "bin", "bd"), "#!/bin/sh\nexit 1\n");
    chmodSync(join(w.dir, "bin", "bd"), 0o755);
    const r = run(w.dir, "aaa", ["--format", "text"]);
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /\*\*Live-session check not made:\*\*/);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a take's bd calls each get half of WAKE_BD_SECS, so up to 4 of them stay inside twice that", () => {
  const w = wheelhouse({ realBd: false });
  try {
    // A bd that hangs and logs when each call began: with WAKE_BD_SECS=8 a call is limited to 4 seconds.
    writeFileSync(
      join(w.dir, "bin", "bd"),
      `#!/bin/sh\necho "$1 $(date +%s)" >>"${join(w.dir, "calls")}"\nexec sleep 30\n`,
    );
    chmodSync(join(w.dir, "bin", "bd"), 0o755);
    const t0 = Date.now();
    const r = spawnSync(
      "bash",
      [
        join(w.dir, "plugin", "skills", "wake", "scripts", "session.sh"),
        "take",
        "--seat",
        "hynde",
        "--dir",
        w.dir,
      ],
      {
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(w.dir, "bin")}:${process.env.PATH}`,
          TMPDIR: w.dir,
          WAKE_SESSION_TOKEN: "aaa",
          WAKE_BD_SECS: "8",
          WL_QUEUE: "0",
          WL_KILL_GRACE: "1",
        },
      },
    );
    const took = (Date.now() - t0) / 1000;
    assert.equal(JSON.parse(r.stdout).state, "unknown");
    // The read gave up at 4 seconds (plus 1 of grace), not 8: under what a whole WAKE_BD_SECS would take.
    assert.ok(took >= 4 && took < 7, `the read took ${took} seconds`);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("the token comes from CLAUDE_CODE_SESSION_ID, so a refused session's end leaves the live hold alone", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    const as = (id) => ({ CLAUDE_CODE_SESSION_ID: id });
    assert.equal(run(w.dir, "", ["--format", "json"], as("live-session")).status, 0);
    assert.equal(run(w.dir, "", ["--format", "json"], as("second-session")).status, 4);
    assert.equal(
      JSON.parse(run(w.dir, "", ["--end"], as("second-session")).stdout).session,
      "not-yours",
    );
    assert.equal(sessionBead(w).status, "in_progress", "the live session still holds it");
    assert.doesNotMatch(sessionBead(w).notes, /live-session/, "the id itself is never written");
    assert.equal(
      JSON.parse(run(w.dir, "", ["--end"], as("live-session")).stdout).session,
      "released",
    );
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("with no session id at all, a refused session's end releases nothing, and the live one's end still does", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "").status, 0);
    assert.equal(wake(w.dir, "").status, 4, "the second start is refused");
    assert.equal(
      JSON.parse(end(w.dir, "").stdout).session,
      "not-yours",
      "its own end releases nothing",
    );
    assert.equal(sessionBead(w).status, "in_progress");
    assert.equal(
      JSON.parse(end(w.dir, "").stdout).session,
      "released",
      "the live session's end does",
    );
    assert.equal(sessionBead(w).status, "open");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("with no session id, two refused sessions ending in any order leave the live hold intact", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "").status, 0);
    assert.equal(wake(w.dir, "").status, 4, "the second start is refused");
    assert.equal(wake(w.dir, "").status, 4, "and the third");
    assert.equal(JSON.parse(end(w.dir, "").stdout).session, "not-yours", "the first refused end");
    assert.equal(JSON.parse(end(w.dir, "").stdout).session, "not-yours", "the second refused end");
    assert.equal(sessionBead(w).status, "in_progress", "the live hold is still held");
    assert.equal(
      JSON.parse(end(w.dir, "").stdout).session,
      "released",
      "the live session's end frees it",
    );
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

// Three wakes of one seat started at the same moment (#406): exactly one takes the hold, the rest are refused.
function startWake(dir, token) {
  return new Promise((resolve) => {
    const child = spawn(
      "bash",
      [
        join(dir, "plugin", "skills", "wake", "scripts", "wake.sh"),
        "--seat",
        "hynde",
        "--no-sync",
        "--format",
        "json",
      ],
      {
        cwd: dir,
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
          BEADS_ACTOR: "",
          CLAUDE_CODE_SESSION_ID: "",
          YNH_DELEGATION_RECORD: "",
          WAKE_HEADLESS: "",
          YNH_SESSION_ID: "",
          TMPDIR: dir,
          WAKE_SESSION_TOKEN: token,
        },
      },
    );
    let stdout = "";
    child.stdout.on("data", (d) => {
      stdout += d;
    });
    child.on("close", (status) => resolve({ status, stdout }));
  });
}

test("three wakes of one seat started at once: exactly one proceeds, the others are refused", {
  skip: !hasBd,
}, async () => {
  const w = wheelhouse();
  try {
    for (let round = 0; round < 3; round++) {
      const results = await Promise.all(["aaa", "bbb", "ccc"].map((t) => startWake(w.dir, t)));
      const statuses = results.map((r) => r.status).sort();
      assert.deepEqual(statuses, [0, 4, 4], `round ${round}: ${JSON.stringify(statuses)}`);
      const winner = results.findIndex((r) => r.status === 0);
      const token = ["aaa", "bbb", "ccc"][winner];
      assert.equal(
        JSON.parse(sessionBead(w).notes).token,
        token,
        "the hold is the proceeding wake's",
      );
      assert.equal(JSON.parse(end(w.dir, token).stdout).session, "released");
    }
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

// A bd in front of the real one that fails while <dir>/bd-down exists, and fails the first `update`
// when <dir>/bd-fail-first-update exists (then removes it): a bd that is busy for a moment, or locked.
function flakyBd(dir) {
  const real = spawnSync("sh", ["-c", "command -v bd"], { encoding: "utf8" }).stdout.trim();
  writeFileSync(
    join(dir, "bin", "bd"),
    `#!/bin/sh
[ -e "${dir}/bd-down" ] && { echo "database is locked" >&2; exit 1; }
if [ "$1" = update ] && [ -e "${dir}/bd-fail-first-update" ]; then rm -f "${dir}/bd-fail-first-update"; echo "database is locked" >&2; exit 1; fi
exec "${real}" "$@"
`,
  );
  chmodSync(join(dir, "bin", "bd"), 0o755);
}

test("a release that cannot reach bd is owed, and the same session's next start takes the hold back", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(JSON.parse(wake(w.dir, "aaa").stdout).session.state, "held");
    // The subagent's --end finds bd locked: the release fails and the hold sticks.
    writeFileSync(join(w.dir, "bd-down"), "");
    const e = JSON.parse(end(w.dir, "aaa").stdout);
    assert.equal(e.session, "unknown");
    rmSync(join(w.dir, "bd-down"));
    assert.equal(sessionBead(w).status, "in_progress");
    // The same token, with the release owed, takes the hold back. (Another session would now take it
    // too, as the ended marker says: see "a start takes the hold of a session that ended" below.)
    const again = wake(w.dir, "aaa");
    assert.equal(again.status, 0, again.stderr);
    const out = JSON.parse(again.stdout);
    assert.equal(out.session.state, "held");
    assert.equal(out.session.resumed, true);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "aaa");
    // Taken back, the release is no longer owed: a plain second start is refused again.
    assert.equal(wake(w.dir, "aaa").status, 4);
    assert.equal(JSON.parse(end(w.dir, "aaa").stdout).session, "released");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a hold with the same token and no release owed is still refused: another run may be live", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    assert.equal(wake(w.dir, "aaa").status, 4);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("--end retries a release that bd refuses the first time", { skip: !hasBd }, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(wake(w.dir, "aaa").status, 0);
    writeFileSync(join(w.dir, "bd-fail-first-update"), "");
    assert.equal(JSON.parse(end(w.dir, "aaa").stdout).session, "released");
    assert.equal(sessionBead(w).status, "open");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

// A stub `ynh ps --json` listing the given session ids as live (or failing, with ids === null). A live
// session's vendor_pid is this test's own process (an ancestor of every script it runs) unless `pid` says
// otherwise, so its id is one the run lives in; `delay` makes ps slow, so two starts overlap.
function stubYnh(dir, ids, { pid = process.pid, delay = 0 } = {}) {
  const body =
    ids === null
      ? "exit 1"
      : `${delay ? `sleep ${delay}\n` : ""}echo '${JSON.stringify({ sessions: ids.map((id) => (typeof id === "string" ? { session_id: id, status: "live", vendor_pid: pid, wrapper_pid: pid } : { session_id: id.id, status: "live", vendor_pid: id.pid, wrapper_pid: id.pid })) })}'`;
  writeFileSync(join(dir, "bin", "ynh"), `#!/bin/sh\n${body}\n`);
  chmodSync(join(dir, "bin", "ynh"), 0o755);
}

test("a hold whose ynh session is gone is taken back with nobody forcing it; a live holder is still refused (assistants #440)", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    stubYnh(w.dir, ["live-1"]);
    assert.equal(wake(w.dir, "aaa", [], { WAKE_YNH_SESSION_ID: "live-1" }).status, 0);
    assert.equal(JSON.parse(sessionBead(w).notes).ynh, "live-1");
    // The holder is listed by ynh ps: refused.
    assert.equal(wake(w.dir, "bbb", [], { WAKE_YNH_SESSION_ID: "new-2" }).status, 4);
    // The holder ends without a handoff: its session leaves ynh ps, and the next start recovers.
    stubYnh(w.dir, []);
    const r = wake(w.dir, "bbb", [], { WAKE_YNH_SESSION_ID: "new-2" });
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.equal(out.session.state, "held");
    assert.match(out.session.recovered.label, /session aaa/);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "bbb");
    assert.match(w.bd("comments", sessionBead(w).id).stdout, /Dead hold taken back/);
    assert.match(
      run(w.dir, "ccc", ["--format", "text"], { WAKE_YNH_SESSION_ID: "x" }).stdout,
      /Dead hold taken back|already live/,
    );
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("when liveness cannot be told, the hold is refused and --force stays", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    stubYnh(w.dir, []);
    // A hold with no ynh id (taken outside ynh): cannot tell.
    assert.equal(wake(w.dir, "aaa").status, 0);
    assert.equal(wake(w.dir, "bbb", [], { WAKE_YNH_SESSION_ID: "new-2" }).status, 4);
    assert.equal(wake(w.dir, "bbb", ["--force"], { WAKE_YNH_SESSION_ID: "new-2" }).status, 0);
    // A hold with an ynh id but ynh ps failing: cannot tell.
    assert.equal(end(w.dir, "bbb").status, 0);
    stubYnh(w.dir, ["live-1"]);
    assert.equal(wake(w.dir, "ddd", [], { WAKE_YNH_SESSION_ID: "live-1" }).status, 0);
    stubYnh(w.dir, null);
    assert.equal(wake(w.dir, "eee", [], { WAKE_YNH_SESSION_ID: "new-3" }).status, 4);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a delegate records its own session, the nearest listed ancestor, not the parent's inherited id (assistants #445)", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    // The desk's process (process.ppid) and the delegate's (process.pid) are both ancestors of the wake; the
    // delegate's environment carries the desk's id.
    stubYnh(w.dir, [
      { id: "desk-1", pid: process.ppid },
      { id: "delegate-2", pid: process.pid },
    ]);
    assert.equal(wake(w.dir, "aaa", [], { YNH_SESSION_ID: "desk-1" }).status, 0);
    assert.equal(JSON.parse(sessionBead(w).notes).ynh, "delegate-2");
    // The delegate ends while the desk lives: its hold is dead and the next start takes it back unforced.
    stubYnh(w.dir, [{ id: "desk-1", pid: process.ppid }]);
    const r = wake(w.dir, "bbb", [], { YNH_SESSION_ID: "desk-1" });
    assert.equal(r.status, 0, r.stderr);
    assert.equal(JSON.parse(r.stdout).session.state, "held");
    assert.equal(JSON.parse(sessionBead(w).notes).token, "bbb");
    // The desk ends while a delegate (still listed, its own process) holds: the hold is live, never taken.
    assert.equal(end(w.dir, "bbb").status, 0);
    stubYnh(w.dir, [
      { id: "desk-1", pid: process.ppid },
      { id: "delegate-3", pid: process.pid },
    ]);
    assert.equal(wake(w.dir, "ccc", [], { YNH_SESSION_ID: "desk-1" }).status, 0);
    stubYnh(w.dir, [{ id: "delegate-3", pid: process.pid }]);
    assert.equal(wake(w.dir, "ddd", [], { YNH_SESSION_ID: "desk-1" }).status, 4);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("the hold records no ynh id that is inherited from an outer session, so a live holder is never taken (assistants #445)", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    // The outer session is live now, but no process of it is an ancestor of this run: its id is not the run's own.
    stubYnh(w.dir, ["outer-1"], { pid: 1 });
    assert.equal(wake(w.dir, "aaa", [], { YNH_SESSION_ID: "outer-1" }).status, 0);
    assert.equal(JSON.parse(sessionBead(w).notes).ynh, undefined);
    // The outer session ends while the holder lives: with no id recorded, the hold cannot be told dead.
    stubYnh(w.dir, []);
    assert.equal(wake(w.dir, "bbb", [], { WAKE_YNH_SESSION_ID: "new-2" }).status, 4);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "aaa");
    // A session whose own process is listed records its id.
    assert.equal(end(w.dir, "aaa").status, 0);
    stubYnh(w.dir, ["own-3"]);
    assert.equal(wake(w.dir, "ccc", [], { YNH_SESSION_ID: "own-3" }).status, 0);
    assert.equal(JSON.parse(sessionBead(w).notes).ynh, "own-3");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("two starts that find the same dead hold: one takes it, the other is refused (assistants #445)", {
  skip: !hasBd,
}, async () => {
  const w = wheelhouse();
  try {
    stubYnh(w.dir, ["live-1"]);
    assert.equal(wake(w.dir, "aaa", [], { WAKE_YNH_SESSION_ID: "live-1" }).status, 0);
    // The holder dies; ps is slow, so both starts read the dead hold before either writes.
    stubYnh(w.dir, [], { delay: 2 });
    const start = (token) =>
      new Promise((resolve) => {
        const c = spawn(
          "bash",
          [
            join(w.dir, "plugin", "skills", "wake", "scripts", "session.sh"),
            "take",
            "--seat",
            "hynde",
          ],
          {
            cwd: w.dir,
            env: {
              ...process.env,
              PATH: `${join(w.dir, "bin")}:${process.env.PATH}`,
              TMPDIR: w.dir,
              WAKE_SESSION_TOKEN: token,
              WAKE_YNH_SESSION_ID: "",
              YNH_SESSION_ID: "",
            },
          },
        );
        let out = "";
        c.stdout.on("data", (d) => (out += d));
        c.on("close", () => resolve(JSON.parse(out)));
      });
    const [a, b] = await Promise.all([start("bbb"), start("ccc")]);
    const states = [a.state, b.state].sort();
    assert.deepEqual(states, ["held", "refused"], JSON.stringify([a, b]));
    const winner = a.state === "held" ? "bbb" : "ccc";
    assert.equal(JSON.parse(sessionBead(w).notes).token, winner);
    assert.equal(sessionBead(w).assignee, "hynde");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

// A bd stub on a file: a first list finds nothing, and its create also makes the bead another wake made
// in the same second, held and sorting after ours (the same created_at, a higher id): the window the
// first-use re-read cannot see. Ours sorts first, so it is the oldest and every wake would pick it.
test("a first-use wake that finds another wake's bead held stands down and closes its own", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-session-race-"));
  try {
    mkdirSync(join(dir, "skills", "roster", "assets"), { recursive: true });
    writeFileSync(join(dir, "skills", "roster", "assets", "roster.json"), JSON.stringify(roster));
    mkdirSync(join(dir, "plugin", "skills", "wake", "scripts"), { recursive: true });
    mkdirSync(join(dir, "plugin", "skills", "work-graph", "scripts"), { recursive: true });
    for (const [skill, f] of [
      ["wake", "session.sh"],
      ["work-graph", "wheelhouse-lib.sh"],
    ]) {
      copyFileSync(
        join(plugin, "skills", skill, "scripts", f),
        join(dir, "plugin", "skills", skill, "scripts", f),
      );
    }
    mkdirSync(join(dir, "bin"));
    const state = join(dir, "state.json");
    writeFileSync(state, "[]");
    writeFileSync(
      join(dir, "bin", "bd"),
      `#!/bin/sh
S="${state}"
case "$1" in
  list) cat "$S" ;;
  create)
    T=2026-12-13T10:00:00Z
    jq -c --arg t "$T" '. + [{id:"ss-a1",status:"open",assignee:"",notes:"",created_at:$t},{id:"ss-b2",status:"in_progress",assignee:"hynde",notes:({token:"bbb",label:"hynde session bbb",started:$t}|tojson),created_at:$t}]' "$S" > "$S.n" && mv "$S.n" "$S"
    echo ss-a1 ;;
  update)
    id=$2; shift 2; st=""; asg=""
    while [ $# -gt 0 ]; do case "$1" in --status) st=$2; shift 2 ;; --assignee) asg=$2; shift 2 ;; --notes) shift 2 ;; --if-*|--actor) shift 2 ;; *) shift ;; esac; done
    jq -c --arg id "$id" --arg st "$st" --arg a "$asg" 'map(if .id==$id then .status=$st|.assignee=$a else . end)' "$S" > "$S.n" && mv "$S.n" "$S" ;;
  close) jq -c --arg id "$2" 'map(if .id==$id then .status="closed" else . end)' "$S" > "$S.n" && mv "$S.n" "$S" ;;
esac
`,
    );
    chmodSync(join(dir, "bin", "bd"), 0o755);
    const r = spawnSync(
      "bash",
      [join(dir, "plugin", "skills", "wake", "scripts", "session.sh"), "take", "--seat", "hynde"],
      {
        cwd: dir,
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
          TMPDIR: dir,
          WAKE_SESSION_TOKEN: "aaa",
        },
      },
    );
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.equal(out.state, "refused");
    assert.equal(out.bead, "ss-b2");
    assert.match(out.holder.label, /session bbb/);
    const beads = JSON.parse(readFileSync(state, "utf8"));
    assert.equal(
      beads.find((b) => b.id === "ss-a1").status,
      "closed",
      "the surplus bead is closed",
    );
    assert.equal(beads.find((b) => b.id === "ss-b2").status, "in_progress", "the other hold stays");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

// The ended marker (assistants #454): --end marks its session before any bd call, and the next start
// takes the hold of a marked session without --force.
const markerFile = (dir) => join(dir, ".wheelhouse", "sessions", "hynde.ended");
const sessionSh = (dir, args, env = {}) =>
  spawnSync("bash", [join(dir, "plugin", "skills", "wake", "scripts", "session.sh"), ...args], {
    cwd: dir,
    encoding: "utf8",
    env: { ...process.env, PATH: `${join(dir, "bin")}:${process.env.PATH}`, ...env },
  });

test("session.sh ended writes the token to a git-ignored marker with no bd call; a vendor with no token writes none", () => {
  const w = wheelhouse({ realBd: false });
  try {
    writeFileSync(
      join(w.dir, "bin", "bd"),
      `#!/bin/sh\necho "$@" >> "${w.dir}/bd.calls"\nexit 1\n`,
    );
    chmodSync(join(w.dir, "bin", "bd"), 0o755);
    const clean = { WAKE_SESSION_TOKEN: "", CLAUDE_CODE_SESSION_ID: "" };
    const none = sessionSh(w.dir, ["ended", "--seat", "hynde", "--dir", "."], clean);
    assert.equal(JSON.parse(none.stdout).state, "no-token");
    assert.throws(() => readFileSync(markerFile(w.dir)));
    const r = sessionSh(w.dir, ["ended", "--seat", "hynde", "--dir", "."], {
      ...clean,
      WAKE_SESSION_TOKEN: "aaa",
    });
    assert.equal(JSON.parse(r.stdout).state, "marked");
    assert.equal(readFileSync(markerFile(w.dir), "utf8"), "aaa\n");
    assert.equal(
      readFileSync(join(w.dir, ".wheelhouse", "sessions", ".gitignore"), "utf8").trim(),
      "*",
    );
    const st = spawnSync("git", ["status", "--porcelain", "--", ".wheelhouse"], {
      cwd: w.dir,
      encoding: "utf8",
    });
    assert.equal(st.stdout.trim(), "", "the marker is ignored by git");
    assert.throws(() => readFileSync(join(w.dir, "bd.calls")), "no bd call");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a start takes the hold of a session that ended without releasing it, no --force, and comments which", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(JSON.parse(wake(w.dir, "aaa").stdout).session.state, "held");
    // The end finds bd locked: the release fails, but the end was marked before it.
    writeFileSync(join(w.dir, "bd-down"), "");
    assert.equal(JSON.parse(end(w.dir, "aaa").stdout).session, "unknown");
    rmSync(join(w.dir, "bd-down"));
    assert.equal(readFileSync(markerFile(w.dir), "utf8"), "aaa\n");
    assert.equal(sessionBead(w).status, "in_progress");
    // A new session (a new token) takes it.
    const r = wake(w.dir, "bbb");
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    assert.equal(out.session.state, "held");
    assert.equal(out.session.tookEnded, true);
    assert.match(out.session.replaced.label, /aaa/);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "bbb");
    const comments = JSON.parse(w.bd("comments", sessionBead(w).id, "--json").stdout);
    assert.match(JSON.stringify(comments), /ended without releasing/);
    // It is held for real now: a third session is refused.
    assert.equal(wake(w.dir, "ccc").status, 4);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("two starts at once on an ended hold: only one takes it, the other is refused naming it", {
  skip: !hasBd,
}, async () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(JSON.parse(wake(w.dir, "aaa").stdout).session.state, "held");
    writeFileSync(join(w.dir, "bd-down"), "");
    end(w.dir, "aaa");
    rmSync(join(w.dir, "bd-down"));
    // Widen the window between a start's read and its write, as a loaded bd gate does.
    const real = spawnSync("sh", ["-c", "command -v bd"], { encoding: "utf8" }).stdout.trim();
    writeFileSync(
      join(w.dir, "bin", "bd"),
      `#!/bin/sh\n[ "$1" = update ] && sleep 4\nexec "${real}" "$@"\n`,
    );
    chmodSync(join(w.dir, "bin", "bd"), 0o755);
    const start = (token) =>
      new Promise((resolve) => {
        const c = spawn(
          "bash",
          [
            join(w.dir, "plugin", "skills", "wake", "scripts", "session.sh"),
            "take",
            "--seat",
            "hynde",
          ],
          {
            cwd: w.dir,
            env: {
              ...process.env,
              PATH: `${join(w.dir, "bin")}:${process.env.PATH}`,
              TMPDIR: w.dir,
              WAKE_SESSION_TOKEN: token,
              WAKE_YNH_SESSION_ID: "",
              YNH_SESSION_ID: "",
            },
          },
        );
        let out = "";
        c.stdout.on("data", (d) => (out += d));
        c.on("close", () => resolve(JSON.parse(out)));
      });
    const [a, b] = await Promise.all([start("bbb"), start("ccc")]);
    assert.deepEqual([a.state, b.state].sort(), ["held", "refused"], JSON.stringify([a, b]));
    const winner = a.state === "held" ? "bbb" : "ccc";
    const loser = a.state === "held" ? b : a;
    assert.equal(JSON.parse(sessionBead(w).notes).token, winner);
    assert.match(loser.holder.label, new RegExp(winner));
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a live holder is not taken: its token is not marked, so another start is refused", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    assert.equal(wake(w.dir, "aaa").status, 0);
    // Another session's end marks only its own token.
    assert.equal(JSON.parse(end(w.dir, "zzz").stdout).session, "not-yours");
    assert.equal(wake(w.dir, "bbb").status, 4);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "aaa");
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a session resumed after its end keeps its token and its new hold is not mistaken for an ended one", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(wake(w.dir, "aaa").status, 0);
    writeFileSync(join(w.dir, "bd-down"), "");
    end(w.dir, "aaa");
    rmSync(join(w.dir, "bd-down"));
    // The same token starts again (owed release: taken back), then another session must be refused.
    const again = JSON.parse(wake(w.dir, "aaa").stdout);
    assert.equal(again.session.resumed, true);
    assert.equal(readFileSync(markerFile(w.dir), "utf8"), "", "its token is no longer marked");
    assert.equal(wake(w.dir, "bbb").status, 4);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("a start with the hold's own token and an ended mark but no owed release is refused: a sibling run sharing the token may be live", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(wake(w.dir, "aaa").status, 0);
    writeFileSync(join(w.dir, "bd-down"), "");
    end(w.dir, "aaa");
    rmSync(join(w.dir, "bd-down"));
    assert.equal(readFileSync(markerFile(w.dir), "utf8"), "aaa\n");
    // Drop the owed-release note, leaving only the ended mark.
    for (const f of readdirSync(w.dir))
      if (f.startsWith("wheelhouse-session-release-owed.")) rmSync(join(w.dir, f));
    assert.equal(wake(w.dir, "aaa").status, 4);
    assert.equal(JSON.parse(sessionBead(w).notes).token, "aaa");
    // A different session still takes it.
    assert.equal(JSON.parse(wake(w.dir, "bbb").stdout).session.tookEnded, true);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("the wait for a winner's notes stops inside the take's bound when bd is slow", {
  skip: !hasBd,
}, async () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(wake(w.dir, "aaa").status, 0);
    writeFileSync(join(w.dir, "bd-down"), "");
    end(w.dir, "aaa");
    rmSync(join(w.dir, "bd-down"));
    // Reads and writes take 3 s, and the winner's second write (the one with the notes) hangs, so the
    // hold stays at <seat>.recovering and the loser waits for it. WAKE_BD_SECS=8 gives calls of 4 s and a
    // bound of 16 s: ungated, the loser's wait ran up to 4 x (1 + 3) s on top of its read and first write.
    const real = spawnSync("sh", ["-c", "command -v bd"], { encoding: "utf8" }).stdout.trim();
    writeFileSync(
      join(w.dir, "bin", "bd"),
      `#!/bin/sh\ncase "$*" in *--notes*--if-assignee*) sleep 30;; esac\n[ "$1" = update ] && sleep 3\n[ "$1" = list ] && sleep 3\nexec "${real}" "$@"\n`,
    );
    chmodSync(join(w.dir, "bin", "bd"), 0o755);
    const start = (token) =>
      new Promise((resolve) => {
        const t0 = Date.now();
        const c = spawn(
          "bash",
          [
            join(w.dir, "plugin", "skills", "wake", "scripts", "session.sh"),
            "take",
            "--seat",
            "hynde",
          ],
          {
            cwd: w.dir,
            env: {
              ...process.env,
              PATH: `${join(w.dir, "bin")}:${process.env.PATH}`,
              TMPDIR: w.dir,
              WAKE_SESSION_TOKEN: token,
              WAKE_BD_SECS: "8",
              WL_QUEUE: "0",
              WL_KILL_GRACE: "1",
              WAKE_YNH_SESSION_ID: "",
              YNH_SESSION_ID: "",
            },
          },
        );
        c.stdout.on("data", () => {});
        c.on("close", () => resolve((Date.now() - t0) / 1000));
      });
    const took = await Promise.all([start("bbb"), start("ccc")]);
    for (const t of took) assert.ok(t <= 20, `a take ran ${t} seconds, past its bound`);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});

test("with no session token, a failed release leaves a hold that still needs --force", {
  skip: !hasBd,
}, () => {
  const w = wheelhouse();
  try {
    flakyBd(w.dir);
    assert.equal(wake(w.dir, "aaa").status, 0);
    writeFileSync(join(w.dir, "bd-down"), "");
    end(w.dir, "");
    rmSync(join(w.dir, "bd-down"));
    assert.throws(() => readFileSync(markerFile(w.dir)), "no token, no marker");
    assert.equal(wake(w.dir, "bbb").status, 4);
    assert.equal(wake(w.dir, "bbb", ["--force"]).status, 0);
  } finally {
    rmSync(w.dir, { recursive: true, force: true });
  }
});
