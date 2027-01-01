// A merge item is the human's only while its pull request is open, out of draft and free of
// conflicts. inbox.sh show asks gh (stubbed here) and holds back an item whose pull request went
// back to draft or conflicts is listed in held with why (it returns by itself when ready); a merged
// one is listed as done, for the desk to close; a closed one is listed for the desk to route. None
// is in beads. All pull requests are asked of gh in one bounded call. An unreadable state never hides an item.
// inbox.sh assign also tells the merge bead's reader what happens when the pull request re-enters draft.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const inboxSh = join(plugin, "skills", "work-graph", "scripts", "inbox.sh");

const roster = {
  seats: [
    { name: "Hq", group: "desk", command: "hq", harness: ".", mandate: "Talk with the human." },
  ],
  humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
};
const pr = (n) => `https://github.com/example/widget/pull/${n}`;
const merge = (id, n) => ({
  id,
  title: `Merge widget #${n}`,
  issue_type: "task",
  priority: 1,
  created_by: "hannett",
  labels: ["inbox", "inbox:merge"],
  external_ref: pr(n),
  dependent_count: 1,
});
const ready = [
  merge("hq-1", 1), // ready
  merge("hq-2", 2), // back in draft
  merge("hq-3", 3), // closed
  merge("hq-4", 4), // conflicting
  merge("hq-5", 5), // merged
  merge("hq-6", 6), // gh cannot tell
  {
    id: "hq-7",
    title: "Decide the date",
    issue_type: "task",
    priority: 2,
    created_by: "hannett",
    labels: ["inbox", "inbox:decision"],
    external_ref: pr(2), // not a merge: never asked of gh
    dependent_count: 0,
  },
];
const bdStub = `#!/bin/sh
if [ "$1" = ready ]; then echo '${JSON.stringify(ready)}'; exit 0; fi
if [ "$1" = create ]; then echo "$@" >"$CREATE_LOG"; echo '{"id":"hq-9"}'; exit 0; fi
echo '[]'
`;
const ynmStub = "#!/bin/sh\necho '[]'\n";
// One gh call answers for every pull request: a graphql reply with an alias per pull request.
const states = {
  1: ["OPEN", false, "MERGEABLE"],
  2: ["OPEN", true, "MERGEABLE"],
  3: ["CLOSED", false, "UNKNOWN"],
  4: ["OPEN", false, "CONFLICTING"],
  5: ["MERGED", false, "UNKNOWN"],
  // 6: absent, so gh cannot tell
};
const reply = (st) => ({
  data: Object.fromEntries(
    Object.entries(st).map(([n, [state, isDraft, mergeable]]) => [
      `p${n}`,
      { pullRequest: { url: pr(n), state, isDraft, mergeable } },
    ]),
  ),
});
const ghStub = (body = JSON.stringify(reply(states))) => `#!/bin/sh
echo "$@" >>"$GH_LOG"
cat <<'JSON'
${body}
JSON
`;

const withWheelhouse = (fn, { gh = true } = {}) => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-inbox-held-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  try {
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify(roster),
    );
    mkdirSync(join(dir, "bin"));
    for (const [name, body] of [
      ["bd", bdStub],
      ["ynm", ynmStub],
      ...(gh ? [["gh", ghStub()]] : []),
    ]) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    const env = {
      ...process.env,
      PATH: `${join(dir, "bin")}:${process.env.PATH}`,
      GH_LOG: join(dir, "gh.log"),
      CREATE_LOG: join(dir, "create.log"),
    };
    return fn(dir, env);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
};

test("show lists a merge whose pull request is not ready apart, each with its next action", () => {
  withWheelhouse((dir, env) => {
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    const h = out.humans[0];
    // Ready, unreadable (kept, never hidden on a guess) and the non-merge stay.
    assert.deepEqual(h.beads.map((b) => b.id).sort(), ["hq-1", "hq-6", "hq-7"]);
    // Only draft and conflicting are held.
    assert.deepEqual(Object.fromEntries(h.held.map((b) => [b.id, b.why])), {
      "hq-2": "its pull request is back in draft",
      "hq-4": "its pull request conflicts with its base",
    });
    assert.deepEqual(
      h.merged.map((b) => b.id),
      ["hq-5"],
    );
    assert.deepEqual(
      h.closed.map((b) => b.id),
      ["hq-3"],
    );
    assert.equal(out.empty, false);
    assert.match(out.relay, /held/);
    assert.match(out.relay, /inbox\.sh close <id>/);
    assert.match(out.relay, /closed without merging/);
  });
});

test("six merge items cost one gh call", () => {
  withWheelhouse((dir, env) => {
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    const asked = readFileSync(env.GH_LOG, "utf8").trim().split("\n");
    assert.equal(asked.length, 1);
    // The query names all six pull requests, and not the non-merge item twice over.
    assert.equal((asked[0].match(/pullRequest\(number: /g) || []).length, 6);
  });
});

test("a hanging gh costs one bounded wait, and every item is kept", () => {
  withWheelhouse((dir, env) => {
    writeFileSync(join(dir, "bin", "gh"), '#!/bin/sh\necho "$@" >>"$GH_LOG"\nsleep 60\n');
    const t = Date.now();
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], {
      encoding: "utf8",
      env: { ...env, WL_INBOX_GH_SECS: "2", WL_KILL_GRACE: "1" },
      timeout: 20000,
    });
    assert.equal(r.status, 0, r.stderr);
    // Well inside the wake's 30 s bound, whatever the number of merge items.
    assert.ok(Date.now() - t < 10000, `took ${Date.now() - t} ms`);
    const out = JSON.parse(r.stdout);
    const h = out.humans[0];
    assert.equal(h.beads.length, 7);
    assert.deepEqual([h.held, h.merged, h.closed], [[], [], []]);
    assert.equal(readFileSync(env.GH_LOG, "utf8").trim().split("\n").length, 1);
  });
});

test("the wake shows held, merged and closed items and is not empty for them", () => {
  withWheelhouse((dir, env) => {
    const out = spawnSync("bash", [inboxSh, "show", "--dir", dir], {
      encoding: "utf8",
      env,
    }).stdout;
    const wake = { seat: "hq", inbox: JSON.parse(out), sync: {}, session: {} };
    const jq = join(plugin, "skills", "wake", "scripts", "render-wake.jq");
    const run = (w) =>
      spawnSync("jq", ["-r", "--arg", "memsh", "memory.sh", "-f", jq], {
        input: JSON.stringify(w),
        encoding: "utf8",
      });
    const md = run(wake);
    assert.equal(md.status, 0, md.stderr);
    assert.match(md.stdout, /Done, close it[^\n]*\n- Merge widget #5[^\n]*close it/);
    assert.match(
      md.stdout,
      /Needs a decision[^\n]*\n- Merge widget #3[^\n]*decide what happens next/,
    );
    assert.match(
      md.stdout,
      /Held[^\n]*\n- Merge widget #2[^\n]*back in draft\n- Merge widget #4[^\n]*conflicts/,
    );
    // Held items only: not "Nothing waiting".
    const only = JSON.parse(out);
    only.humans[0].beads = [];
    only.humans[0].merged = [];
    only.humans[0].closed = [];
    only.empty = false;
    const md2 = run({ ...wake, inbox: only });
    assert.doesNotMatch(md2.stdout, /Nothing waiting/);
    assert.match(md2.stdout, /Held[^\n]*\n- Merge widget #2/);
  });
});

test("a held merge comes back once its pull request is ready, and nothing is written", () => {
  withWheelhouse((dir, env) => {
    const allReady = Object.fromEntries(
      [1, 2, 3, 4, 5, 6].map((n) => [n, ["OPEN", false, "MERGEABLE"]]),
    );
    writeFileSync(join(dir, "bin", "gh"), ghStub(JSON.stringify(reply(allReady))));
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    const h = JSON.parse(r.stdout).humans[0];
    assert.equal(h.beads.length, 7);
    assert.deepEqual(h.held, []);
    assert.doesNotMatch(JSON.parse(r.stdout).relay, /held/);
  });
});

test("with no gh, show keeps every item and holds none", () => {
  withWheelhouse(
    (dir, env) => {
      const bin = join(dir, "bin");
      for (const b of [
        "bash",
        "jq",
        "tr",
        "grep",
        "head",
        "env",
        "dirname",
        "cat",
        "sort",
        "sed",
      ]) {
        const which = spawnSync("sh", ["-c", `command -v ${b}`], {
          encoding: "utf8",
        }).stdout.trim();
        if (which) spawnSync("ln", ["-sf", which, join(bin, b)]);
      }
      const r = spawnSync(join(bin, "bash"), [inboxSh, "show", "--dir", dir], {
        encoding: "utf8",
        env: { ...env, PATH: bin },
      });
      assert.equal(r.status, 0, r.stderr);
      const h = JSON.parse(r.stdout).humans[0];
      assert.equal(h.beads.length, 7);
      assert.deepEqual(h.held, []);
    },
    { gh: false },
  );
});

test("a merge bead says what happens when its pull request returns to draft", () => {
  withWheelhouse((dir, env) => {
    writeFileSync(join(dir, "bin", "gh"), `#!/bin/sh\necho "OPEN false MERGEABLE"\n`);
    const r = spawnSync(
      "bash",
      [
        inboxSh,
        "assign",
        "--dir",
        dir,
        "--from",
        "hq",
        "--kind",
        "merge",
        "--title",
        "Merge widget #1",
        "--url",
        pr(1),
        "--repo",
        "widget",
        "--description",
        "Verdict ready to merge.",
      ],
      { encoding: "utf8", env },
    );
    assert.equal(r.status, 0, r.stderr);
    const created = readFileSync(env.CREATE_LOG, "utf8");
    assert.match(created, /Verdict ready to merge\./);
    assert.match(created, /goes back to draft or conflicts, inbox\.sh show holds this item back/);
    assert.match(created, /If it is merged, the desk closes this item/);
    assert.match(
      created,
      /closed without merging, inbox\.sh show lists it under closed \(Needs a decision\)/,
    );
    assert.doesNotMatch(created, /closes or conflicts/);
  });
});

test("a bead that is not a merge gets no draft note", () => {
  withWheelhouse((dir, env) => {
    const r = spawnSync(
      "bash",
      [
        inboxSh,
        "assign",
        "--dir",
        dir,
        "--from",
        "hq",
        "--kind",
        "decision",
        "--title",
        "Pick one",
        "--description",
        "A or B",
      ],
      { encoding: "utf8", env },
    );
    assert.equal(r.status, 0, r.stderr);
    assert.doesNotMatch(readFileSync(env.CREATE_LOG, "utf8"), /back to draft/);
  });
});
