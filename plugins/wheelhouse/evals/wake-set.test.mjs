// wake.sh --set prints what a seat would receive at a wake of a size, with each memory's id and reason.
// Each case runs the real --set and the real wake of the same seat (the session-start hook's two
// commands: wake.sh --format text and the harness's `ynm hook session-start`) with bd and ynm stubbed,
// on both memory backends. The last case runs the ynm part against a real ynm, where one is installed.
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import {
  chmodSync,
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
const scripts = [
  ["wake", ["wake.sh", "sync.sh", "session.sh", "render-wake.jq", "limit-wake.jq"]],
  ["work-graph", ["memory.sh", "wheelhouse-lib.sh"]],
];
const HOOK = "ynm hook session-start --namespace wheelhouse/hq/seat/hynde --namespace common=15%";

// One memory per line of the block, more of some kinds than the block shows.
const many = (kind, n) =>
  Array.from({ length: n }, (_, i) => ({ id: `${kind}-${i}`, kind, text: `${kind} number ${i}.` }));
const STORE = [
  { id: "identity-0", kind: "identity", text: "I am Hynde." },
  ...many("handoff", 2),
  ...many("kudos", 5),
  ...many("close-note", 4),
  ...many("fact", 8),
];
// Newest first: the lower the number, the later it was written.
const at = (m) =>
  `2026-12-${String(20 - Number(m.id.split("-").pop())).padStart(2, "0")}T00:00:00Z`;

const YNM_MEMORIES = STORE.map((m) => ({
  memoryId: m.id,
  content: m.text,
  tags: [m.kind],
  updatedAt: at(m),
  shared: m.kind === "fact",
}));
const BEADS_MEMORIES = Object.fromEntries(
  STORE.map((m) => {
    const stamp = `${at(m).replace(/[-:]/g, "")}`;
    const key =
      m.kind === "fact"
        ? `wheelhouse/${m.id}`
        : m.kind === "identity"
          ? "seat/hynde/identity"
          : m.kind === "handoff"
            ? m.id === "handoff-0"
              ? "seat/hynde/handoff"
              : null
            : `seat/hynde/${m.kind}/${stamp}-${m.id}`;
    return [key, m.text];
  }).filter(([k]) => k),
);

function setup({ conf, hook = HOOK }) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-set-"));
  mkdirSync(join(dir, ".agents", "harness"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "harness", "plugin.json"),
    JSON.stringify({ name: "hq", labels: { wheelhouse: "hq" } }),
  );
  mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({
      seats: [
        { name: "Hynde", group: "workers", command: "hynde", harness: "h", mandate: "Build." },
      ],
      humans: [],
    }),
  );
  mkdirSync(join(dir, "h", ".agents", "harness"), { recursive: true });
  writeFileSync(join(dir, "h", "AGENTS.md"), "**Mandate:** Build.\n");
  writeFileSync(
    join(dir, "h", ".agents", "harness", "plugin.json"),
    JSON.stringify({
      hooks: { on_session_start: [{ command: "true" }, ...(hook ? [{ command: hook }] : [])] },
    }),
  );
  if (conf) writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify(conf));
  mkdirSync(join(dir, "scripts"));
  for (const [skill, names] of scripts)
    for (const f of names)
      writeFileSync(
        join(dir, "scripts", f),
        readFileSync(join(plugin, "skills", skill, "scripts", f)),
      );
  mkdirSync(join(dir, "bin"));
  const calls = join(dir, "calls");
  // ynm: recall filters by tag; context and the hook answer from their arguments, so the two agree only
  // when they are asked for the same namespaces.
  writeFileSync(
    join(dir, "bin", "ynm"),
    `#!/bin/sh
echo "ynm $*" >>'${calls}'
cmd="$1"
case "$cmd" in
recall)
  case "$*" in *"--namespace wheelhouse/"*) ;; *) echo '[]'; exit 0 ;; esac
  tag=""; shared=false; prev=""
  for a in "$@"; do
    [ "$prev" = --tags ] && tag="$a"
    [ "$prev" = --level ] && shared=true
    prev="$a"
  done
  jq -c --arg t "$tag" --argjson s "$shared" '[.[] | select(.shared == $s) | select($t == "" or (.tags | index($t)))]' <<'JSON'
${JSON.stringify(YNM_MEMORIES)}
JSON
  ;;
context)
  jq -nc --arg a "$*" '{markdown: ("## Memory for " + $a), included: ["c-1"], leftOut: 2, truncated: true, tokens: 9,
    reasons: [{id: "c-1", reason: "pinned"}, {id: "c-2", reason: "tag", tag: "handoff"}]}'
  ;;
*) echo '[]' ;;
esac
`,
  );
  writeFileSync(
    join(dir, "bin", "bd"),
    `#!/bin/sh
echo "bd $*" >>'${calls}'
case " $* " in
  *" memories "*) cat <<'JSON'
${JSON.stringify(BEADS_MEMORIES)}
JSON
  ;;
  *" ready "*) echo '[{"id":"b-2","title":"A ready bead","priority":2,"issue_type":"task"}]' ;;
  *) echo '[]' ;;
esac
`,
  );
  for (const n of ["bd", "ynm"]) chmodSync(join(dir, "bin", n), 0o755);
  const run = (args) =>
    spawnSync("bash", [join(dir, "scripts", "wake.sh"), "--seat", "hynde", ...args], {
      cwd: dir,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        BEADS_ACTOR: "",
        YNH_DELEGATION_RECORD: "",
        WAKE_HEADLESS: "",
        WAKE_MACHINE: "here",
      },
    });
  const log = () => (existsSync(calls) ? readFileSync(calls, "utf8") : "");
  return { dir, run, log };
}

function compare(options, check) {
  const { dir, run, log } = setup(options);
  try {
    const r = run(["--set", "small"]);
    assert.equal(r.status, 0, r.stderr);
    const set = JSON.parse(r.stdout);
    const setCalls = log();
    assert.equal(existsSync(join(dir, ".wheelhouse")), false, "--set took a hold");
    assert.doesNotMatch(
      setCalls,
      /\bsync\b|remember|forget|supersede|session-start|bd (create|update|comment)/,
    );
    // The real wake takes the seat's hold; on a machine it last started on, it says nothing of it.
    mkdirSync(join(dir, ".wheelhouse", "sessions"), { recursive: true });
    writeFileSync(join(dir, ".wheelhouse", "sessions", "hynde.machine"), "here\n");
    const real = run(["--format", "text", "--no-sync"]);
    assert.equal(real.status, 0, real.stderr);
    // The same block, byte for byte.
    assert.equal(`${set.block}\n`, real.stdout);
    check({ set, setCalls, block: real.stdout });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

// The memories the block shows, by their text, are the ones listed, and no others.
function sameMemories(set, block) {
  const listed = set.memories.filter((m) => m.source === "wake").map((m) => m.text);
  const shown = STORE.map((m) => m.text).filter((t) => block.includes(t));
  assert.deepEqual([...listed].sort(), shown.sort());
  for (const m of set.memories.filter((x) => x.source === "wake")) assert.ok(m.id && m.reason);
}

for (const [backend, conf] of [
  ["ynm", undefined],
  ["beads", { memory: "beads" }],
]) {
  test(`${backend}: the set is what a real wake receives`, () => {
    compare({ conf }, ({ set, setCalls, block }) => {
      assert.equal(set.backend, backend);
      assert.equal(set.size, "small");
      sameMemories(set, block);
      const kinds = (k) => set.memories.filter((m) => m.kind === k).length;
      assert.deepEqual(
        [kinds("identity"), kinds("handoff"), kinds("fact"), kinds("kudos"), kinds("close-note")],
        [1, 1, 5, 3, 3],
      );
      assert.deepEqual(set.work.unassignedReady, ["A ready bead"]);
      // The ynm block: the hook's namespaces, at the size asked for.
      assert.match(
        setCalls,
        /ynm context --json --memory small --namespace wheelhouse\/hq\/seat\/hynde --namespace common=15%/,
      );
      assert.deepEqual(set.ynm.namespaces, ["wheelhouse/hq/seat/hynde", "common=15%"]);
      assert.equal(set.ynm.leftOut, 2);
      assert.deepEqual(
        set.memories.filter((m) => m.source === "ynm"),
        [
          { id: "c-1", source: "ynm", reason: "pinned", kind: null },
          { id: "c-2", source: "ynm", reason: "tag", kind: null, tag: "handoff" },
        ],
      );
    });
  });
}

test("brief: the wake's block carries no memory, so every memory is ynm's", () => {
  compare({ conf: { wake: "brief" } }, ({ set }) => {
    assert.equal(set.wake, "brief");
    assert.deepEqual([...new Set(set.memories.map((m) => m.source))], ["ynm"]);
  });
});

// The hook's words are read as a shell would split them, and nothing on the line is run.
test("--set reads a hook line's quotes, its $(id -un) and, with no flags, its load setting", () => {
  const me = execFileSync("id", ["-un"], { encoding: "utf8" }).trim();
  const own = "wheelhouse/hq/seat/hynde";
  for (const [hook, want] of [
    [
      `ynm hook session-start --namespace '${own}' --namespace="user/$(id -un)=10%"; echo done`,
      [own, `user/${me}=10%`],
    ],
    [
      `YNM_NAMESPACE=${own} YNM_CONTEXT_NAMESPACES="${own},@me=10%" ynm hook session-start`,
      [own, "@me=10%"],
    ],
    [`ynm hook session-start --namespace ${own} && ynm hook stop --namespace other`, [own]],
  ])
    compare({ conf: { memory: "beads" }, hook }, ({ set }) => {
      assert.deepEqual(set.ynm.namespaces, want, hook);
      assert.equal(set.ynm.error, undefined, hook);
    });
});

test("a seat whose harness has no ynm hook gets no ynm block", () => {
  compare({ conf: { memory: "beads" }, hook: null }, ({ set, setCalls }) => {
    assert.equal(set.ynm, null);
    assert.doesNotMatch(setCalls, /ynm/);
  });
});

test("--set refuses a size it does not know and the flags that write", () => {
  const { dir, run } = setup({});
  try {
    for (const args of [
      ["--set", "huge"],
      ["--set", "small", "--force"],
      ["--set", "small", "--end"],
    ])
      assert.equal(run(args).status, 1, args.join(" "));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

const hasYnm = spawnSync("ynm", ["--version"]).status === 0;

// ynm says `context` with a hook's namespaces and size gives the hook's block: hold it to that.
test("a real ynm's context is the block its session-start hook prints", { skip: !hasYnm }, () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-set-ynm-"));
  try {
    const env = { ...process.env, HOME: dir, YNM_HOME: join(dir, "home"), AGENT_MEMORY_SIZE: "" };
    const ynm = (args, input) =>
      execFileSync("ynm", args, { cwd: dir, env, input, encoding: "utf8" });
    execFileSync("git", ["init", "-q"], { cwd: dir });
    ynm(["init"]);
    for (let i = 0; i < 12; i++)
      ynm([
        "remember",
        "--namespace",
        "seat/hynde",
        "--type",
        "semantic",
        "--level",
        "personal",
        "--content",
        `Lesson ${i}: ${"read the whole bead before changing it. ".repeat(8)}`,
      ]);
    const flags = ["--namespace", "seat/hynde", "--namespace", "common=15%", "--memory", "small"];
    const ctx = JSON.parse(ynm(["context", "--json", ...flags]));
    const hook = JSON.parse(ynm(["hook", "session-start", ...flags], "{}"));
    assert.ok(ctx.reasons.length > 0 && ctx.leftOut > 0);
    assert.ok(hook.hookSpecificOutput.additionalContext.includes(ctx.markdown.trimEnd()));
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
