// Linux refuses one argument over 131072 bytes, so large values must reach jq by stdin or
// --slurpfile (assistants #544). Each case runs the real wake.sh, ask.sh, inbox.sh and memory.sh with
// bd, ynm and gh stubbed. A jq wrapper on the path refuses an over-long argument, so the case fails on
// macOS too, which allows one.
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const LIMIT = 131072;
const skills = join(dirname(fileURLToPath(import.meta.url)), "..", "skills");
const realJq = execFileSync("sh", ["-c", "command -v jq"], { encoding: "utf8" }).trim();

const long = "x".repeat(2000);
// 70 entries of 2000 characters: each list is just over the limit on its own. Not larger: bash 3.2 (macOS)
// takes seconds to split captured output of this size, and minutes at a megabyte.
const N = 70;
const beads = (prefix, extra = {}) =>
  Array.from({ length: N }, (_, i) => ({
    id: `${prefix}-${i}`,
    title: `${prefix} ${i} ${long}`,
    status: "open",
    priority: 2,
    created_at: "2026-12-01T00:00:00Z",
    dependent_count: 0,
    ...extra,
  }));
const asks = beads("ask", { assignee: "marr", created_by: "tess", labels: ["ask", "ask:request"] });
const ready = [
  ...beads("open"),
  ...beads("mine", { assignee: "ynw" }),
  ...beads("inbox", { assignee: "pat", labels: ["inbox"] }),
];
const merges = beads("work", {
  status: "in_progress",
  assignee: "tess",
  notes: "PR: https://github.com/o/r/pull/1\nreview abcdef1 ✅ merge:squash",
});
const memory = (kind, i, text) => ({
  memoryId: `${kind}-${i}`,
  content: text,
  tags: [kind],
  updatedAt: "2026-12-01T00:00:00Z",
  shared: false,
});
const memories = [
  memory("identity", 0, "I am the desk."),
  ...Array.from({ length: N }, (_, i) => memory("report", i, `report ${i} ${long}`)),
];

function wake(...args) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-wake-large-"));
  try {
    const put = (path, body) => {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      writeFileSync(join(dir, path), body);
    };
    for (const [skill, names] of [
      ["wake", ["wake.sh", "sync.sh", "session.sh", "render-wake.jq", "limit-wake.jq"]],
      ["work-graph", ["memory.sh", "wheelhouse-lib.sh", "inbox.sh", "ask.sh"]],
    ])
      for (const f of names)
        put(`skills/${skill}/scripts/${f}`, readFileSync(join(skills, skill, "scripts", f)));
    put(
      ".agents/skills/roster/assets/roster.json",
      JSON.stringify({
        seats: [
          { name: "Ynw", group: "desk", command: "ynw", harness: ".", mandate: "Talk." },
          { name: "Tess", group: "workers", command: "tess", harness: ".", mandate: "Build." },
        ],
        humans: [{ name: "Pat", command: "pat", default: true }],
      }),
    );
    put(
      ".agents/harness/plugin.json",
      JSON.stringify({
        name: "ynw",
        labels: { wheelhouse: "ynw" },
        hooks: {
          on_session_start: [
            { command: "ynm hook session-start --namespace wheelhouse/ynw/seat/ynw" },
          ],
        },
      }),
    );
    for (const [name, value] of Object.entries({ asks, ready, merges, memories }))
      put(`${name}.json`, JSON.stringify(value));
    put("context.json", JSON.stringify({ markdown: "y".repeat(2 * LIMIT), included: ["m-1"] }));
    const stubs = {
      bd: `#!/bin/sh
case "$*" in
  *"list --label ask"*) cat "${dir}/asks.json" ;;
  *"ready --assignee pat"*) jq '[.[] | select(.assignee == "pat")]' "${dir}/ready.json" ;;
  *"list --status in_progress --limit 0"*) cat "${dir}/merges.json" ;;
  *"list --status open"*) cat "${dir}/ready.json" ;;
  ready*) cat "${dir}/ready.json" ;;
  *) echo '[]' ;;
esac
`,
      ynm: `#!/bin/sh
case "$1" in
  recall) case "$*" in *"--namespace wheelhouse/"*) cat "${dir}/memories.json" ;; *) echo '[]' ;; esac ;;
  context) cat "${dir}/context.json" ;;
  *) echo '[]' ;;
esac
`,
      gh: "#!/bin/sh\nexit 1\n",
      jq: `#!/bin/bash
LC_ALL=C
for a in "$@"; do
  [ \${#a} -le ${LIMIT} ] || { echo "jq: Argument list too long" >&2; echo long >>"${dir}/toolong"; exit 126; }
done
exec "${realJq}" "$@"
`,
    };
    for (const [name, body] of Object.entries(stubs)) {
      put(`bin/${name}`, body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    spawnSync("git", ["init", "-q"], { cwd: dir });
    const run = spawnSync(
      "bash",
      [join(dir, "skills/wake/scripts/wake.sh"), "ynw", "--no-sync", ...args],
      {
        cwd: dir,
        encoding: "utf8",
        maxBuffer: 64 * 1024 * 1024,
        timeout: 120000,
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
          WAKE_BD_SECS: "20",
          WAKE_ASK_SECS: "60",
          WAKE_INBOX_SECS: "60",
          WAKE_YNM_SECS: "20",
        },
      },
    );
    assert.equal(run.status, 0, run.stderr);
    assert.throws(() => readFileSync(join(dir, "toolong")), "a jq argument was over the limit");
    return run.stdout;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

function carriesAll(work) {
  assert.ok(JSON.stringify(work.asks).length > LIMIT);
  assert.equal(work.asks.count, asks.length);
  assert.ok(work.asks.reports.length >= N); // the ynm stub ignores tags
  assert.deepEqual(work.asks.errors, []);
  assert.deepEqual(work.inbox.errors, []);
  assert.equal(work.inbox.humans[0].beads.length, N);
  assert.equal(work.inbox.humans[0].ready.length, N);
  assert.equal(work.unassignedReady.length, N);
}

test("a desk wake with asks over 131072 bytes prints its JSON", () => {
  const out = JSON.parse(wake());
  carriesAll(out);
  assert.equal(out.identity, "I am the desk.");
});

test("a desk wake with asks over 131072 bytes prints its block", () => {
  assert.match(wake("--format", "text"), /ask 0 x/);
});

test("--set with asks over 131072 bytes prints what the seat would receive", () => {
  const out = JSON.parse(wake("--set", "medium"));
  carriesAll(out.work);
  assert.equal(out.ynm.markdown.length, 2 * LIMIT);
  assert.ok(out.memories.some((m) => m.source === "ynm" && m.id === "m-1"));
});
