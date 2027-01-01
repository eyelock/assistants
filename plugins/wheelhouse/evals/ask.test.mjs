// ask.sh, the seat-to-seat ask: open (each kind), answer, return and show, run against a small
// Wheelhouse with a stateful bd stand-in (files/ask-bd-stub.sh, beads kept in a JSON file).
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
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

const here = dirname(fileURLToPath(import.meta.url));
const askSh = join(here, "..", "skills", "work-graph", "scripts", "ask.sh");
const bdStub = join(here, "files", "ask-bd-stub.sh");
const ynmStub = join(here, "files", "ask-ynm-stub.js");

const roster = {
  seats: [
    {
      name: "Hq",
      group: "desk",
      command: "hq",
      harness: ".",
      mandate: "Talk with the human.",
    },
    {
      name: "Dalglish",
      group: "workers",
      command: "dalglish",
      harness: "harnesses/dalglish",
      mandate: "Build.",
    },
    {
      name: "Gore",
      group: "crew",
      command: "gore",
      harness: "harnesses/gore",
      mandate: "Review.",
    },
  ],
  humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
};

const seed = (id, over = {}) => ({
  id,
  title: `bead ${id}`,
  description: "",
  status: "open",
  priority: 2,
  created_by: "gore",
  assignee: "",
  labels: [],
  created_at: "2026-11-10T12:00:00Z",
  comments: [],
  ...over,
});

// A Wheelhouse in a temp folder with the bd stand-in on PATH; beads seeds the store.
function world(beads = []) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-ask-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify(roster),
  );
  mkdirSync(join(dir, "bin"));
  copyFileSync(bdStub, join(dir, "bin", "bd"));
  chmodSync(join(dir, "bin", "bd"), 0o755);
  // ynh ps unavailable unless a test says otherwise: session_of falls back to <wheelhouse>-<command>.
  const ynhPath = join(dir, "bin", "ynh");
  writeFileSync(ynhPath, "#!/usr/bin/env bash\nexit 1\n");
  chmodSync(ynhPath, 0o755);
  // ynm holds the desk's reports (memory.sh kind report): a stateful stand-in on PATH.
  copyFileSync(ynmStub, join(dir, "bin", "ynm"));
  chmodSync(join(dir, "bin", "ynm"), 0o755);
  const store = join(dir, "store.json");
  writeFileSync(store, JSON.stringify({ beads, edges: [] }));
  const env = {
    ...process.env,
    // Set when the tests are run by a delegate, which would change the nudge line.
    YNH_DELEGATION_RECORD: "",
    PATH: `${join(dir, "bin")}:${process.env.PATH}`,
    BD_STORE: store,
    BD_LOG: join(dir, "bd.log"),
    BD_NOW: "2026-11-10T12:00:00Z",
    STUB_DIR: dir,
    BEADS_ACTOR: "",
  };
  const ask = (args, extra = {}) =>
    spawnSync("bash", [askSh, ...args], {
      cwd: dir,
      encoding: "utf8",
      env: { ...env, ...extra },
    });
  const state = () => JSON.parse(readFileSync(store, "utf8"));
  const bead = (id) => state().beads.find((b) => b.id === id);
  return {
    dir,
    // A ynh whose `ps --json` prints these sessions.
    ynhPs: (sessions) => {
      writeFileSync(join(dir, "ps.json"), JSON.stringify({ sessions }));
      writeFileSync(ynhPath, `#!/usr/bin/env bash\ncat "${join(dir, "ps.json")}"\n`);
    },
    ask,
    state,
    bead,
    log: () => readFileSync(join(dir, "bd.log"), "utf8"),
    // The ynm stand-in's live (not forgotten) memories.
    memories: () => {
      try {
        return JSON.parse(readFileSync(join(dir, "ynm.json"), "utf8")).filter((m) => !m.tombstoned);
      } catch {
        return [];
      }
    },
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

const json = (r) => {
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(r.stdout);
};

test("open a question: assigned to the answering seat, as the asker, blocking the asker's bead", () => {
  const w = world([
    seed("hq-1", {
      labels: ["repo:assistants"],
      assignee: "dalglish",
      status: "in_progress",
    }),
  ]);
  try {
    const out = json(
      w.ask([
        "open",
        "--to",
        "gore",
        "--kind",
        "question",
        "--title",
        "Is the rule right?",
        "--from",
        "dalglish",
        "--blocks",
        "hq-1",
      ]),
    );
    assert.equal(out.to, "gore");
    assert.equal(out.askedBy, "dalglish");
    assert.equal(out.kind, "question");
    assert.equal(out.blocks, "hq-1");
    assert.equal(out.repo, "assistants");
    assert.equal(out.session, "hq-gore");
    assert.match(out.nudge, /hq-gore/);
    const b = w.bead(out.id);
    assert.equal(b.created_by, "dalglish");
    assert.equal(b.assignee, "gore");
    assert.deepEqual(b.labels.sort(), ["ask", "ask:question", "repo:assistants"]);
    assert.deepEqual(w.state().edges, [{ from: out.id, to: "hq-1" }]);
  } finally {
    w.done();
  }
});

test("open a request to the desk by its alias: the desk's session address is the Wheelhouse's name", () => {
  const w = world();
  try {
    const out = json(
      w.ask([
        "open",
        "--to",
        "desk",
        "--kind",
        "request",
        "--title",
        "Wake May",
        "--from",
        "dalglish",
        "--repo",
        "ynw",
      ]),
    );
    assert.equal(out.to, "hq");
    assert.equal(out.session, "hq");
    assert.equal(out.repo, "ynw");
    assert.deepEqual(w.bead(out.id).labels.sort(), ["ask", "ask:request", "repo:ynw"]);
    assert.equal(w.bead(out.id).assignee, "hq");
  } finally {
    w.done();
  }
});

test("open a report: a ynm memory for the desk, tagged with its bead, and no bead at all", () => {
  const w = world([seed("hq-1")]);
  try {
    const out = json(
      w.ask(
        [
          "open",
          "--kind",
          "report",
          "--title",
          "hq-1: PR 12 opened",
          "--description",
          "head abc1234",
          "--bead",
          "hq-1",
          "--repo",
          "assistants",
          "--from",
          "gore",
        ],
        { BD_FAIL_CREATE: "1" },
      ),
    );
    assert.equal(out.to, "hq");
    assert.equal(out.kind, "report");
    assert.equal(out.store, "memory");
    assert.equal(out.bead, "hq-1");
    assert.equal(out.blocks, null);
    assert.equal(w.state().beads.length, 1, "no bead was made");
    const [m] = w.memories();
    assert.equal(m.memoryId, out.id);
    assert.equal(m.namespace, "wheelhouse/hq/seat/hq");
    assert.ok(m.tags.includes("report"));
    assert.equal(m.data.bead, "hq-1");
    assert.equal(m.data.by, "gore");
    assert.match(m.content, /^hq-1: PR 12 opened\n\nhead abc1234/);
  } finally {
    w.done();
  }
});

test("open a report refuses --blocks, --priority, another seat and a stray --bead on a question; ynm failing is exit 3", () => {
  const w = world([seed("hq-1")]);
  try {
    const refused = (args, pattern, extra = {}) => {
      const r = w.ask(args, extra);
      assert.notEqual(r.status, 0, args.join(" "));
      assert.match(r.stderr, pattern);
      return r;
    };
    const base = ["open", "--kind", "report", "--title", "x", "--from", "gore"];
    refused([...base, "--blocks", "hq-1"], /blocks nothing/);
    refused([...base, "--priority", "1"], /no priority/);
    refused([...base, "--to", "dalglish"], /goes to the desk/);
    refused(
      [
        "open",
        "--to",
        "gore",
        "--kind",
        "question",
        "--title",
        "x",
        "--from",
        "dalglish",
        "--bead",
        "hq-1",
      ],
      /--bead tags a report/,
    );
    const down = refused(base, /memory\.sh remember failed/, { STUB_FAIL: "ynm" });
    assert.equal(down.status, 3);
    assert.equal(w.memories().length, 0);
  } finally {
    w.done();
  }
});

test("show lists the desk's reports beside the asks, for --all and the desk's own --seat, and not for another seat", () => {
  const w = showWorld();
  try {
    json(
      w.ask([
        "open",
        "--kind",
        "report",
        "--title",
        "hq-1 done",
        "--bead",
        "hq-1",
        "--from",
        "gore",
      ]),
    );
    const all = json(w.ask(["show", "--all"], { ASK_NOW: NOW }));
    assert.equal(all.reports.length, 1);
    assert.equal(all.reports[0].title, "hq-1 done");
    assert.equal(all.reports[0].bead, "hq-1");
    assert.equal(all.reports[0].askedBy, "gore");
    assert.deepEqual(
      all.asks.map((a) => a.id),
      ["hq-4", "hq-1", "hq-3", "hq-2"],
      "the old report bead is still an ask",
    );
    const desk = json(w.ask(["show", "--seat", "hq"], { ASK_NOW: NOW }));
    assert.equal(desk.reports.length, 1);
    const other = json(w.ask(["show", "--seat", "gore"], { ASK_NOW: NOW }));
    assert.deepEqual(other.reports, []);
    // Retired with memory.sh forget, as the wake says: it is gone from show.
    const forget = spawnSync(
      "bash",
      [
        join(dirname(askSh), "memory.sh"),
        "forget",
        "--id",
        all.reports[0].id,
        "--reason",
        "relayed",
      ],
      {
        cwd: w.dir,
        encoding: "utf8",
        env: { ...process.env, PATH: `${join(w.dir, "bin")}:${process.env.PATH}`, STUB_DIR: w.dir },
      },
    );
    assert.equal(forget.status, 0, forget.stderr);
    assert.deepEqual(json(w.ask(["show", "--all"], { ASK_NOW: NOW })).reports, []);
  } finally {
    w.done();
  }
});

test("show with no report present still works, and a ynm that fails is named in errors with exit 3", () => {
  const w = showWorld();
  try {
    assert.deepEqual(json(w.ask(["show", "--all"], { ASK_NOW: NOW })).reports, []);
    const r = w.ask(["show", "--all"], { ASK_NOW: NOW, STUB_FAIL: "ynm" });
    assert.equal(r.status, 3);
    const out = JSON.parse(r.stdout);
    assert.equal(out.count, 4, "the asks that could be read are still printed");
    assert.match(out.errors.join(" "), /reports/);
  } finally {
    w.done();
  }
});

test("open refuses what is not an ask: no --to for a question, a human, itself, an unknown seat, a bad kind", () => {
  const w = world();
  try {
    const refused = (args, pattern) => {
      const r = w.ask(args);
      assert.equal(r.status, 1, `${args.join(" ")}: ${r.stderr}`);
      assert.match(r.stderr, pattern);
    };
    refused(["open", "--kind", "question", "--title", "t", "--from", "gore"], /needs --to/);
    refused(
      ["open", "--to", "rook", "--kind", "question", "--title", "t", "--from", "gore"],
      /human/,
    );
    refused(
      ["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "gore"],
      /yourself/,
    );
    refused(
      ["open", "--to", "nobody", "--kind", "question", "--title", "t", "--from", "gore"],
      /not a seat/,
    );
    refused(
      ["open", "--to", "gore", "--kind", "return", "--title", "t", "--from", "dalglish"],
      /--kind question, request or report/,
    );
    refused(
      ["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "stranger"],
      /not a seat/,
    );
    refused(["open", "--to", "gore", "--kind", "question", "--title", "t"], /--from/);
    refused(["open", "--to", "gore", "--kind", "question", "--from", "dalglish"], /--title/);
    assert.deepEqual(w.state().beads, []);
  } finally {
    w.done();
  }
});

test("a seat on trial (a harness on the branch, no roster entry) may ask and be asked", () => {
  const w = world();
  try {
    mkdirSync(join(w.dir, "harnesses", "mccoist"), { recursive: true });
    writeFileSync(join(w.dir, "harnesses", "mccoist", "AGENTS.md"), "**Mandate:** Build.\n");
    const out = json(
      w.ask(["open", "--to", "mccoist", "--kind", "request", "--title", "t", "--from", "gore"]),
    );
    assert.equal(out.session, "hq-mccoist");
    json(
      w.ask(["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "mccoist"]),
    );
  } finally {
    w.done();
  }
});

test("answer comments the answer and re-assigns the ask to its asker; the asker then closes it", () => {
  const w = world();
  try {
    const opened = json(
      w.ask([
        "open",
        "--to",
        "gore",
        "--kind",
        "question",
        "--title",
        "Which?",
        "--from",
        "dalglish",
      ]),
    );
    const out = json(w.ask(["answer", opened.id, "--text", "The first.", "--from", "gore"]));
    assert.deepEqual(out, {
      id: opened.id,
      answeredBy: "gore",
      to: "dalglish",
    });
    const b = w.bead(opened.id);
    assert.equal(b.assignee, "dalglish");
    assert.deepEqual(b.comments, ["The first."]);
    assert.equal(b.status, "open");
    // Answered once: the same seat can't answer it again, it is the asker's now.
    const again = w.ask(["answer", opened.id, "--text", "Again.", "--from", "gore"]);
    assert.equal(again.status, 1);
    assert.match(again.stderr, /only the seat an ask is assigned to/);
  } finally {
    w.done();
  }
});

test("answer refuses a non-ask, a report, a return, a closed ask and a seat it isn't assigned to", () => {
  const w = world([
    seed("hq-1", { assignee: "gore" }),
    seed("hq-2", {
      assignee: "hq",
      labels: ["ask", "ask:report"],
      created_by: "gore",
    }),
    seed("hq-3", {
      assignee: "hq",
      labels: ["ask", "ask:return"],
      created_by: "gore",
    }),
    seed("hq-4", {
      assignee: "gore",
      status: "closed",
      labels: ["ask", "ask:question"],
      created_by: "dalglish",
    }),
    seed("hq-5", {
      assignee: "gore",
      labels: ["ask", "ask:question"],
      created_by: "dalglish",
    }),
  ]);
  try {
    const refused = (id, from, pattern) => {
      const r = w.ask(["answer", id, "--text", "x", "--from", from]);
      assert.equal(r.status, 1, `${id}: ${r.stderr}`);
      assert.match(r.stderr, pattern);
    };
    refused("hq-1", "gore", /not an ask/);
    refused("hq-2", "hq", /report/);
    refused("hq-3", "hq", /returned bead/);
    refused("hq-4", "gore", /already closed/);
    refused("hq-5", "dalglish", /not to dalglish/);
    refused("hq-9", "gore", /no bead/);
    assert.equal(w.ask(["answer", "hq-5", "--from", "gore"]).status, 1);
    assert.equal(w.bead("hq-5").assignee, "gore");
    assert.deepEqual(w.bead("hq-5").comments, []);
  } finally {
    w.done();
  }
});

test("return comments why, releases the claim and re-assigns the same bead to the desk: no new bead", () => {
  const w = world([
    seed("hq-1", {
      assignee: "dalglish",
      status: "in_progress",
      labels: ["repo:ynh"],
    }),
  ]);
  try {
    const out = json(
      w.ask(["return", "hq-1", "--reason", "outside my charter", "--from", "dalglish"]),
    );
    assert.deepEqual(out, { id: "hq-1", returnedBy: "dalglish", to: "hq" });
    const st = w.state();
    assert.equal(st.beads.length, 1);
    const b = w.bead("hq-1");
    assert.equal(b.assignee, "hq");
    assert.equal(b.status, "open");
    assert.deepEqual(b.labels.sort(), ["ask", "ask:return", "repo:ynh"]);
    assert.match(b.comments[0], /outside my charter/);
    assert.doesNotMatch(w.log(), /^bd create/m);
  } finally {
    w.done();
  }
});

test("return refuses a bead the seat doesn't hold, a report, a closed bead, the desk, and a missing reason", () => {
  const w = world([
    seed("hq-1", { assignee: "gore", status: "in_progress" }),
    seed("hq-2", { assignee: "dalglish", labels: ["ask", "ask:report"] }),
    seed("hq-3", { assignee: "dalglish", status: "closed" }),
  ]);
  try {
    const refused = (args, pattern) => {
      const r = w.ask(["return", ...args]);
      assert.equal(r.status, 1, `${args.join(" ")}: ${r.stderr}`);
      assert.match(r.stderr, pattern);
    };
    refused(["hq-1", "--reason", "x", "--from", "dalglish"], /not to dalglish/);
    refused(["hq-2", "--reason", "x", "--from", "dalglish"], /report/);
    refused(["hq-3", "--reason", "x", "--from", "dalglish"], /already closed/);
    refused(["hq-1", "--reason", "x", "--from", "hq"], /the desk/);
    refused(["hq-1", "--from", "gore"], /--reason/);
    assert.equal(w.bead("hq-1").assignee, "gore");
  } finally {
    w.done();
  }
});

// Four asks of different ages and kinds, for show.
const NOW = String(Date.parse("2026-11-10T12:00:00Z") / 1000);
function showWorld() {
  return world([
    seed("hq-1", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      created_by: "dalglish",
      created_at: "2026-11-08T12:00:00Z",
    }),
    seed("hq-2", {
      labels: ["ask", "ask:request"],
      assignee: "gore",
      created_by: "dalglish",
      created_at: "2026-11-10T11:30:00Z",
    }),
    seed("hq-3", {
      labels: ["ask", "ask:question"],
      assignee: "dalglish",
      created_by: "dalglish",
      created_at: "2026-11-09T12:00:00Z",
    }),
    seed("hq-4", {
      labels: ["ask", "ask:report"],
      assignee: "hq",
      created_by: "gore",
      created_at: "2026-11-08T00:00:00Z",
    }),
    seed("hq-5", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      created_by: "dalglish",
      status: "closed",
    }),
    seed("hq-6", { labels: [], assignee: "gore" }),
  ]);
}

test("show lists a seat's open asks, oldest first, with age, kind, asker and what each blocks", () => {
  const w = showWorld();
  try {
    const st = w.state();
    st.edges.push({ from: "hq-1", to: "hq-9" });
    writeFileSync(join(w.dir, "store.json"), JSON.stringify(st));
    const out = json(w.ask(["show", "--seat", "gore"], { ASK_NOW: NOW }));
    assert.equal(out.seat, "gore");
    assert.equal(out.all, false);
    assert.equal(out.count, 2);
    assert.deepEqual(
      out.asks.map((a) => [a.id, a.kind, a.askedBy, a.age, a.ageSeconds, a.blocks]),
      [
        ["hq-1", "question", "dalglish", "2d", 172800, ["hq-9"]],
        ["hq-2", "request", "dalglish", "30m", 1800, []],
      ],
    );
    assert.deepEqual(out.errors, []);
  } finally {
    w.done();
  }
});

test("show defaults to $BEADS_ACTOR, marks an answered ask for its asker, and --all lists every seat's", () => {
  const w = showWorld();
  try {
    const mine = json(w.ask(["show"], { BEADS_ACTOR: "dalglish", ASK_NOW: NOW }));
    assert.deepEqual(
      mine.asks.map((a) => [a.id, a.answered]),
      [["hq-3", true]],
    );
    const all = json(w.ask(["show", "--all"], { ASK_NOW: NOW }));
    assert.equal(all.seat, null);
    assert.equal(all.all, true);
    assert.deepEqual(
      all.asks.map((a) => a.id),
      ["hq-4", "hq-1", "hq-3", "hq-2"],
    );
    const report = all.asks.find((a) => a.id === "hq-4");
    assert.equal(report.kind, "report");
    assert.equal(report.assignee, "hq");
  } finally {
    w.done();
  }
});

test("show --older-than keeps only the asks at least that old", () => {
  const w = showWorld();
  try {
    const day = json(w.ask(["show", "--all", "--older-than", "24h"], { ASK_NOW: NOW }));
    assert.equal(day.olderThanSeconds, 86400);
    assert.deepEqual(
      day.asks.map((a) => a.id),
      ["hq-4", "hq-1", "hq-3"],
    );
    const minutes = json(w.ask(["show", "--all", "--older-than", "20m"], { ASK_NOW: NOW }));
    assert.equal(minutes.count, 4);
    const none = json(w.ask(["show", "--all", "--older-than", "9d"], { ASK_NOW: NOW }));
    assert.deepEqual(none.asks, []);
    assert.equal(w.ask(["show", "--all", "--older-than", "soon"]).status, 1);
  } finally {
    w.done();
  }
});

test("show with nothing open is an empty list, not an error; with bd failing it exits 3 and says so", () => {
  const w = world();
  try {
    const out = json(w.ask(["show", "--seat", "gore"]));
    assert.deepEqual([out.count, out.asks, out.errors], [0, [], []]);
    writeFileSync(join(w.dir, "bin", "bd"), "#!/bin/sh\necho 'dolt is down' >&2\nexit 1\n");
    const broken = w.ask(["show", "--seat", "gore"]);
    assert.equal(broken.status, 3);
    assert.match(broken.stderr, /bd list failed/);
    const printed = JSON.parse(broken.stdout);
    assert.equal(printed.errors.length, 1);
    assert.equal(printed.count, 0);
  } finally {
    w.done();
  }
});

test("every bd call is bounded: the whole process group is killed, so a child holding the pipe doesn't outlast the limit", () => {
  const w = world();
  try {
    // bd starts a child that keeps the output pipe open, then hangs itself.
    writeFileSync(join(w.dir, "bin", "bd"), "#!/bin/sh\nsleep 30 &\nsleep 30\n");
    const started = Date.now();
    const r = w.ask(["show", "--seat", "gore"], { ASK_BD_TIMEOUT: "1" });
    assert.equal(r.status, 3);
    assert.match(r.stderr, /bd list timed out after 1s/);
    assert.ok(Date.now() - started < 8000, `show waited ${Date.now() - started}ms on a hung bd`);
  } finally {
    w.done();
  }
});

test("after bd fails, show asks for nothing new: the failing list is tried 3 times and not again, and so is a failing dep list", () => {
  const log = (w) => readFileSync(join(w.dir, "calls.log"), "utf8").trim().split("\n");
  // A failing list is tried again (3 tries in all, as the wake's reads are), not once more for its message.
  let w = world();
  try {
    writeFileSync(
      join(w.dir, "bin", "bd"),
      `#!/bin/sh\necho "$@" >> "${join(w.dir, "calls.log")}"\necho 'dolt is down' >&2\nexit 1\n`,
    );
    const r = w.ask(["show", "--all"]);
    assert.equal(r.status, 3);
    assert.match(r.stderr, /bd list failed: dolt is down/);
    assert.equal(log(w).length, 3);
  } finally {
    w.done();
  }
  // A list that works and a dep list that fails: the remaining asks are not looked up.
  w = world([
    seed("hq-1", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      created_by: "dalglish",
    }),
    seed("hq-2", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      created_by: "dalglish",
    }),
    seed("hq-3", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      created_by: "dalglish",
    }),
  ]);
  try {
    const st = w.state();
    for (const id of ["hq-1", "hq-2", "hq-3"]) st.edges.push({ from: id, to: "hq-9" });
    writeFileSync(join(w.dir, "store.json"), JSON.stringify(st));
    const real = join(w.dir, "bin", "bd");
    copyFileSync(real, join(w.dir, "bd-real"));
    writeFileSync(
      real,
      `#!/bin/bash\necho "$@" >> "${join(w.dir, "calls.log")}"\n[ "$1" = dep ] && { echo 'no db' >&2; exit 1; }\nexec "${join(w.dir, "bd-real")}" "$@"\n`,
    );
    chmodSync(real, 0o755);
    const r = w.ask(["show", "--all"]);
    assert.equal(r.status, 3);
    const out = JSON.parse(r.stdout);
    assert.equal(out.count, 3);
    assert.deepEqual(
      out.asks.map((a) => a.blocks),
      [null, null, null],
    );
    assert.equal(out.errors.length, 1);
    assert.equal(log(w).filter((l) => l.startsWith("dep")).length, 3);
  } finally {
    w.done();
  }
});

test("show reads blockers only for asks with dependents: one list, one dep list per ask that has any", () => {
  const w = showWorld();
  try {
    const st = w.state();
    st.edges.push({ from: "hq-1", to: "hq-9" });
    writeFileSync(join(w.dir, "store.json"), JSON.stringify(st));
    const real = join(w.dir, "bin", "bd");
    copyFileSync(real, join(w.dir, "bd-real"));
    writeFileSync(
      real,
      `#!/bin/bash\necho "$@" >> "${join(w.dir, "calls.log")}"\nexec "${join(w.dir, "bd-real")}" "$@"\n`,
    );
    chmodSync(real, 0o755);
    const out = json(w.ask(["show", "--all"], { ASK_NOW: NOW }));
    assert.ok(out.count > 2);
    const calls = readFileSync(join(w.dir, "calls.log"), "utf8").trim().split("\n");
    assert.deepEqual(
      calls.filter((l) => l.startsWith("dep")),
      ["dep list hq-1 --direction up --json"],
    );
    assert.equal(calls.filter((l) => l.startsWith("list")).length, 1);
    assert.deepEqual(out.asks.find((a) => a.id === "hq-1").blocks, ["hq-9"]);
    assert.deepEqual(out.asks.find((a) => a.id === "hq-2").blocks, []);
    assert.equal("dependents" in out.asks[0], false);
  } finally {
    w.done();
  }
});

test("a returned ask carries ask:return and no other kind: the desk sees a return to route, and can't answer it", () => {
  const w = world([
    seed("hq-1", {
      labels: ["ask", "ask:request"],
      assignee: "gore",
      status: "in_progress",
      created_by: "dalglish",
    }),
    seed("hq-2", {
      labels: ["ask", "ask:question"],
      assignee: "gore",
      status: "in_progress",
      created_by: "dalglish",
    }),
  ]);
  try {
    json(w.ask(["return", "hq-1", "--reason", "not mine", "--from", "gore"]));
    json(w.ask(["return", "hq-2", "--reason", "not mine either", "--from", "gore"]));
    for (const id of ["hq-1", "hq-2"]) assert.deepEqual(w.bead(id).labels, ["ask", "ask:return"]);
    const out = json(w.ask(["show", "--seat", "hq"]));
    assert.deepEqual(
      out.asks.map((a) => [a.id, a.kind, a.answered]),
      [
        ["hq-1", "return", false],
        ["hq-2", "return", false],
      ],
    );
    const refused = w.ask(["answer", "hq-1", "--text", "x", "--from", "hq"]);
    assert.equal(refused.status, 1);
    assert.match(refused.stderr, /returned bead/);
  } finally {
    w.done();
  }
});

test("show reports return when a bead carries both a kind and ask:return (one returned before the kind was dropped)", () => {
  const w = world([
    seed("hq-1", {
      labels: ["ask", "ask:request", "ask:return"],
      assignee: "hq",
      created_by: "dalglish",
    }),
  ]);
  try {
    const out = json(w.ask(["show", "--seat", "hq"]));
    assert.deepEqual(
      out.asks.map((a) => [a.kind, a.answered]),
      [["return", false]],
    );
  } finally {
    w.done();
  }
});

test("not a Wheelhouse is exit 2; no command, an unknown command and --help are handled", () => {
  const w = world();
  try {
    const empty = mkdtempSync(join(tmpdir(), "wheelhouse-ask-empty-"));
    try {
      const r = spawnSync("bash", [askSh, "show", "--dir", empty, "--all"], {
        encoding: "utf8",
      });
      assert.equal(r.status, 2);
    } finally {
      rmSync(empty, { recursive: true, force: true });
    }
    assert.equal(w.ask([]).status, 1);
    assert.equal(w.ask(["nope"]).status, 1);
    const help = w.ask(["--help"]);
    assert.equal(help.status, 0);
    assert.match(help.stdout, /ask\.sh open/);
  } finally {
    w.done();
  }
});

const live = (harness, mode, id) => ({
  harness,
  mode,
  status: "live",
  session_id: id,
  address: `ynh:${id}`,
});

test("session address: the live interactive session's ynh address, ahead of a delegate, whatever the source", () => {
  const w = world();
  try {
    w.ynhPs([
      live("local--gore", "delegate", "d-1"),
      live("local--hq", "interactive", "h-1"),
      live("other--gore", "interactive", "i-1"),
      live("local--notgore", "interactive", "n-1"),
      { ...live("local--gore", "interactive", "x-1"), status: "dead" },
    ]);
    const out = json(
      w.ask(["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "dalglish"]),
    );
    assert.equal(out.session, "ynh:i-1");
    assert.match(out.nudge, /^Nudge interactive sessions only:.*send ynh:i-1 one line/);
    assert.match(out.nudge, /delegate_to_<seat> task is not a nudge.*starts a headless run/);
    const desk = json(
      w.ask(["open", "--to", "desk", "--kind", "request", "--title", "t", "--from", "gore"]),
    );
    assert.equal(desk.session, "ynh:h-1");
  } finally {
    w.done();
  }
});

test("a delegated run is told to send no message and to name the ask in its report", () => {
  const w = world();
  try {
    w.ynhPs([live("local--gore", "interactive", "i-1")]);
    const out = json(
      w.ask(["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "dalglish"], {
        YNH_DELEGATION_RECORD: join(w.dir, "delegation.json"),
      }),
    );
    assert.match(out.nudge, /send no message.*name it in your final report/);
    assert.ok(out.nudge.includes(out.id));
    assert.doesNotMatch(out.nudge, /ynh:i-1|SendMessage|send \S+ one line/);
  } finally {
    w.done();
  }
});

test("session address: only headless runs are live, so no address and the line says not to message", () => {
  const w = world();
  try {
    w.ynhPs([
      live("local--gore", "delegate", "d-1"),
      live("local--gore", "one-shot", "o-1"),
      live("local--hq", "interactive", "h-1"),
    ]);
    const out = json(
      w.ask(["open", "--to", "gore", "--kind", "request", "--title", "t", "--from", "dalglish"]),
    );
    assert.equal(out.session, "");
    assert.match(out.nudge, /only a headless run live.*held for approval.*don't send one/);
    assert.match(out.nudge, /delegate_to_<seat> task is not a nudge/);
    assert.doesNotMatch(out.nudge, /ynh:d-1|ynh:o-1/);
  } finally {
    w.done();
  }
});

test("session address: none live is said so, not an address that goes nowhere", () => {
  const w = world();
  try {
    w.ynhPs([live("local--hq", "interactive", "h-1")]);
    const out = json(
      w.ask(["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "dalglish"]),
    );
    assert.equal(out.session, "");
    assert.match(out.nudge, /gore has no live session/);
    assert.doesNotMatch(out.nudge, /headless run live/);
    assert.match(out.nudge, /delegate_to_<seat> task is not a nudge/);
    assert.doesNotMatch(out.nudge, /hq-gore/);
  } finally {
    w.done();
  }
});

test("session address: ynh ps unreadable falls back to <wheelhouse>-<command>", () => {
  const w = world();
  try {
    writeFileSync(join(w.dir, "bin", "ynh"), "#!/usr/bin/env bash\necho 'not json'\n");
    const out = json(
      w.ask(["open", "--to", "gore", "--kind", "question", "--title", "t", "--from", "dalglish"]),
    );
    assert.equal(out.session, "hq-gore");
  } finally {
    w.done();
  }
});
