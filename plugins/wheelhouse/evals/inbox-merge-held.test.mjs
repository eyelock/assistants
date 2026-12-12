// A merge item is the human's only while its pull request is open, out of draft and free of
// conflicts. inbox.sh show asks gh (stubbed here) and holds back an item whose pull request went
// back to draft, closed, merged or conflicts: it is listed in held with why, never in beads, and
// it returns by itself when the pull request is ready. An unreadable state never hides an item.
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
const ghStub = `#!/bin/sh
echo "$@" >>"$GH_LOG"
case "$3" in
  */pull/1) echo "OPEN false MERGEABLE" ;;
  */pull/2) echo "OPEN true MERGEABLE" ;;
  */pull/3) echo "CLOSED false UNKNOWN" ;;
  */pull/4) echo "OPEN false CONFLICTING" ;;
  */pull/5) echo "MERGED false UNKNOWN" ;;
  *) echo "rate limited" >&2; exit 1 ;;
esac
`;

const withWheelhouse = (fn, { gh = true } = {}) => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-inbox-held-"));
  try {
    mkdirSync(join(dir, "skills", "roster", "assets"), { recursive: true });
    writeFileSync(join(dir, "skills", "roster", "assets", "roster.json"), JSON.stringify(roster));
    mkdirSync(join(dir, "bin"));
    for (const [name, body] of [
      ["bd", bdStub],
      ["ynm", ynmStub],
      ...(gh ? [["gh", ghStub]] : []),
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

test("show holds back a merge whose pull request is draft, closed, merged or conflicting", () => {
  withWheelhouse((dir, env) => {
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    const out = JSON.parse(r.stdout);
    const h = out.humans[0];
    // Ready, unreadable (kept, never hidden on a guess) and the non-merge stay, in priority order.
    assert.deepEqual(h.beads.map((b) => b.id).sort(), ["hq-1", "hq-6", "hq-7"]);
    assert.deepEqual(Object.fromEntries(h.held.map((b) => [b.id, b.why])), {
      "hq-2": "its pull request is back in draft",
      "hq-3": "its pull request is closed",
      "hq-4": "its pull request conflicts with its base",
      "hq-5": "its pull request has merged",
    });
    assert.equal(out.empty, false);
    assert.match(out.relay, /held/);
    // Each pull request is asked once, and a non-merge is never asked.
    const asked = readFileSync(env.GH_LOG, "utf8").trim().split("\n");
    assert.equal(asked.length, 6);
    assert.ok(!asked.some((l) => l.includes("hq-7")));
  });
});

test("a held merge comes back once its pull request is ready, and nothing is written", () => {
  withWheelhouse((dir, env) => {
    writeFileSync(join(dir, "bin", "gh"), `#!/bin/sh\necho "OPEN false MERGEABLE"\n`);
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
    assert.match(
      created,
      /goes back to draft, closes or conflicts, inbox\.sh show holds this item back/,
    );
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
