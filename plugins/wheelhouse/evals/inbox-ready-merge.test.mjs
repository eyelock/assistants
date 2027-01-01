// The "Ready to merge" list: no merge bead is filed for a reviewed pull request. ready-for-merge.sh
// writes "review <sha7> ✅ merge:<method>" on the work bead, and inbox.sh show lists each open work bead
// whose latest review note is ✅ at the pull request's current head. A moved head, a draft or a conflict
// holds it; a merged pull request drops it; an old-style merge bead for the same pull request wins.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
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
const work = (id, n, notes, extra = {}) => ({
  id,
  title: `Build widget ${n}`,
  issue_type: "task",
  status: "in_progress",
  assignee: "gahan",
  labels: ["repo:widget"],
  notes: `PR: ${pr(n)}\n${notes}`,
  ...extra,
});
const beads = [
  work("w-1", 1, "review abc1234 ✅ merge:squash"), // ready
  work("w-2", 2, "review aaaaaaa ✅ merge:squash"), // head moved to bbbbbbb
  work("w-3", 3, "review abc1234 ✅ merge:squash"), // merged
  work("w-4", 4, "review abc1234 ✅ merge:squash\nreview abc1234 ❌ fixes:f-1"), // latest is ❌
  work("w-5", 5, "review abc1234 ✅ merge:merge commit"), // back in draft
  work("w-6", 6, "review abc1234 ✅ merge:squash"), // an old merge bead lists it
  work("w-7", 7, "review abc1234 ❓ decision:hq-8"), // no ✅
  work("w-8", 8, "review abc1234 ✅ merge:squash", { labels: ["repo:widget", "review-fix"] }), // a fix, never listed
  // Two PR: notes, as on a release bead: #3 is merged, and the verdict is on the back-merge, #9.
  work("w-9", 3, `PR: ${pr(9)}\nreview abc1234 ✅ merge:merge commit`),
];
const oldMerge = {
  id: "hq-1",
  title: "Merge widget #6",
  issue_type: "task",
  priority: 1,
  created_by: "hannett",
  labels: ["inbox", "inbox:merge"],
  external_ref: pr(6),
  dependent_count: 1,
};
const bdStub = `#!/bin/sh
if [ "$1" = ready ]; then cat <<'JSON'
${JSON.stringify([oldMerge])}
JSON
exit 0; fi
if [ "$1" = list ] && [ "$3" = in_progress ]; then cat <<'JSON'
${JSON.stringify(beads)}
JSON
exit 0; fi
echo '[]'
`;
const states = {
  1: ["OPEN", false, "MERGEABLE", "abc1234"],
  2: ["OPEN", false, "MERGEABLE", "bbbbbbb"],
  3: ["MERGED", false, "UNKNOWN", "abc1234"],
  4: ["OPEN", false, "MERGEABLE", "abc1234"],
  5: ["OPEN", true, "MERGEABLE", "abc1234"],
  6: ["OPEN", false, "MERGEABLE", "abc1234"],
  9: ["OPEN", false, "MERGEABLE", "abc1234"],
};
const reply = JSON.stringify({
  data: Object.fromEntries(
    Object.entries(states).map(([n, [state, isDraft, mergeable, sha]]) => [
      `p${n}`,
      {
        pullRequest: { url: pr(n), state, isDraft, mergeable, headRefOid: `${sha}0000000000` },
      },
    ]),
  ),
});
const ghStub = `#!/bin/sh
cat <<'JSON'
${reply}
JSON
`;

const show = () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-inbox-ready-"));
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
      ["ynm", "#!/bin/sh\necho '[]'\n"],
      ["gh", ghStub],
    ]) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    const env = { ...process.env, PATH: `${join(dir, "bin")}:${process.env.PATH}` };
    const r = spawnSync("bash", [inboxSh, "show", "--dir", dir], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    return JSON.parse(r.stdout);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
};

test("a ✅ at the current head is listed as ready, with its method, and creates nothing", () => {
  const h = show().humans[0];
  assert.deepEqual(
    h.ready.map((b) => [b.id, b.method, b.sha, b.ref.short]),
    [
      ["w-1", "squash", "abc1234", "widget #1"],
      ["w-9", "merge commit", "abc1234", "widget #9"],
    ],
  );
});

test("a moved head or a draft holds a ✅; a merged pull request, a ❌ or a ❓ list nothing", () => {
  const h = show().humans[0];
  const held = Object.fromEntries(h.held.map((b) => [b.id, b.why]));
  assert.match(held["w-2"], /head moved to bbbbbbb after the ✅ review at aaaaaaa/);
  assert.equal(held["w-5"], "its pull request is back in draft");
  assert.deepEqual(Object.keys(held).sort(), ["w-2", "w-5"]);
});

test("an old merge bead for the same pull request is not listed twice; the ready list counts as waiting", () => {
  const out = show();
  const h = out.humans[0];
  assert.ok(!h.ready.some((b) => b.id === "w-6"));
  assert.deepEqual(
    h.beads.map((b) => b.id),
    ["hq-1"],
  );
  assert.equal(out.empty, false);
  assert.match(out.relay, /Items in ready/);
});
