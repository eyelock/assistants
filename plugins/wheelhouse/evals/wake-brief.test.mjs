// With wheelhouse.json's "wake": "brief" (or a seat's "seat_wake") and ynm memory, the wake prints work
// only: ynm's session-start hook prints the memory. Off by default, and with Beads memory it prints
// memory as before whatever the setting. Each case runs the real wake.sh with bd and ynm stubbed.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const scripts = [
  ["wake", ["wake.sh", "sync.sh", "render-wake.jq", "limit-wake.jq"]],
  ["work-graph", ["memory.sh", "wheelhouse-lib.sh"]],
];

const roster = {
  seats: [
    {
      name: "Hynde",
      group: "workers",
      command: "hynde",
      harness: "harnesses/hynde",
      mandate: "Build.",
    },
  ],
  humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
};

// Not what anything would build from the seat's name: a roadmap namespace, and other shares.
const NAMESPACES = [
  "wheelhouse/hq/seat/hynde",
  "common=5%",
  "wheelhouse/hq/shared=20%",
  "wheelhouse/hq/roadmap",
  "@me=10%",
];
const HOOK = `ynm hook session-start ${NAMESPACES.map((n) => `--namespace ${n}`).join(" ")}`;

const MEMORIES = [
  { memoryId: "M1", content: "I am Hynde.", tags: ["identity"] },
  { memoryId: "M2", content: "Next: finish b-1.", tags: ["handoff"] },
  { memoryId: "M3", content: "Well done.", tags: ["kudos"] },
  { memoryId: "M4", content: "A shared fact.", tags: ["fact"] },
];
const BEADS_MEMORIES = {
  "seat/hynde/identity": "I am Hynde.",
  "seat/hynde/handoff": "Next: finish b-1.",
};

function wake({ conf, identity = true, format = "text", hook = HOOK }) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-brief-"));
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
    mkdirSync(join(dir, "harnesses", "hynde"), { recursive: true });
    writeFileSync(join(dir, "harnesses", "hynde", "AGENTS.md"), "**Mandate:** Build.\n");
    if (hook) {
      mkdirSync(join(dir, "harnesses", "hynde", ".agents", "harness"), { recursive: true });
      writeFileSync(
        join(dir, "harnesses", "hynde", ".agents", "harness", "plugin.json"),
        JSON.stringify({ name: "hynde", hooks: { on_session_start: [{ command: hook }] } }),
      );
    }
    if (conf) writeFileSync(join(dir, "wheelhouse.json"), JSON.stringify(conf));
    mkdirSync(join(dir, "scripts"));
    for (const [skill, names] of scripts)
      for (const f of names)
        writeFileSync(
          join(dir, "scripts", f),
          readFileSync(join(plugin, "skills", skill, "scripts", f)),
        );
    mkdirSync(join(dir, "bin"));
    const mem = identity ? MEMORIES : MEMORIES.slice(1);
    const calls = join(dir, "calls");
    writeFileSync(
      join(dir, "bin", "ynm"),
      `#!/bin/sh
echo "$*" >>'${calls}'
[ "$1" = recall ] || { echo '[]'; exit 0; }
tag=""; prev=""
for a in "$@"; do [ "$prev" = --tags ] && tag="$a"; prev="$a"; done
jq -c --arg t "$tag" '[.[] | select($t == "" or (.tags | index($t)))]' <<'JSON'
${JSON.stringify(mem)}
JSON
`,
    );
    writeFileSync(
      join(dir, "bin", "bd"),
      `#!/bin/sh
case " $* " in
  *" memories "*) echo '${JSON.stringify(BEADS_MEMORIES)}' ;;
  *" ready "*) echo '[{"id":"b-2","title":"A ready bead","priority":2,"issue_type":"task"}]' ;;
  *) echo '[]' ;;
esac
`,
    );
    for (const n of ["bd", "ynm"]) chmodSync(join(dir, "bin", n), 0o755);
    const r = spawnSync(
      "bash",
      [join(dir, "scripts", "wake.sh"), "--seat", "hynde", "--format", format, "--no-sync"],
      {
        cwd: dir,
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
          BEADS_ACTOR: "",
          YNH_DELEGATION_RECORD: "",
        },
      },
    );
    assert.equal(r.status, 0, r.stderr);
    let recalls = "";
    try {
      recalls = readFileSync(calls, "utf8");
    } catch {
      // no ynm call at all
    }
    return { out: r.stdout, recalls };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const MEMORY_SECTIONS =
  /## (Who you are|Where you left off|What the Wheelhouse knows|What you have been thanked for|Your close notes)/;

test("off by default: the wake prints memory", () => {
  for (const conf of [undefined, { wake: "full" }]) {
    const { out } = wake({ conf });
    assert.match(out, /## Who you are\n\nI am Hynde\./);
    assert.match(out, /Next: finish b-1\./);
    assert.match(out, /A shared fact\./);
    assert.match(out, /Well done\./);
    assert.doesNotMatch(out, /ynm's session-start hook prints it/);
  }
});

test("on: the wake prints work and no memory section", () => {
  for (const conf of [{ wake: "brief" }, { seat_wake: { hynde: "brief" } }]) {
    const { out, recalls } = wake({ conf });
    assert.doesNotMatch(out, MEMORY_SECTIONS);
    assert.doesNotMatch(out, /I am Hynde|finish b-1|shared fact|Well done/);
    assert.match(out, /ynm's session-start hook prints it/);
    assert.ok(
      out.includes(`\`ynm context ${NAMESPACES.map((n) => `--namespace ${n}`).join(" ")}\``),
      out,
    );
    assert.match(out, /memory\.sh forget --id <id> --reason "picked up"` retires it/);
    assert.match(out, /## Waiting for you[\s\S]*A ready bead/);
    // Only whether there is an identity is read.
    assert.deepEqual(
      recalls
        .trim()
        .split("\n")
        .filter((l) => !l.includes("--tags identity")),
      [],
    );
  }
});

test("a seat's seat_wake overrides the Wheelhouse's wake", () => {
  const { out } = wake({ conf: { wake: "brief", seat_wake: { hynde: "full" } } });
  assert.match(out, /## Who you are\n\nI am Hynde\./);
});

test("on, a seat with no identity is still told of its birth", () => {
  const { out } = wake({ conf: { wake: "brief" }, identity: false });
  assert.match(out, /## Who you are[\s\S]*your birth/);
  const json = JSON.parse(wake({ conf: { wake: "brief" }, identity: false, format: "json" }).out);
  assert.equal(json.firstWake, true);
  assert.equal(JSON.parse(wake({ conf: { wake: "brief" }, format: "json" }).out).firstWake, false);
});

test("with Beads memory the setting changes nothing", () => {
  const { out } = wake({ conf: { memory: "beads", wake: "brief" } });
  assert.match(out, /## Who you are\n\nI am Hynde\./);
  assert.match(out, /Next: finish b-1\./);
});

test("on, with no readable or printable hook list: the hint sends the reader to the hook", () => {
  for (const hook of [
    null,
    "ynm hook session-start",
    'ynm hook session-start --namespace "x`id`"',
  ]) {
    const { out } = wake({ conf: { wake: "brief" }, hook });
    assert.match(out, /run `ynm context` with the `--namespace` flags of your harness's/);
    assert.doesNotMatch(out, /ynm context --namespace/);
  }
});
