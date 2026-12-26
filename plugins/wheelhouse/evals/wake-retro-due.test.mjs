// The desk's wake prints a "Retro cycle due" section after the inbox once an open "Go-ahead for retro
// cycle" bead has been open past its first Tuesday (worked out from the bead's creation day; WAKE_TODAY
// overrides today); before then, with no such bead, and for every other seat, it prints none.
// Runs the real wake.sh in the installed layout with an inbox.sh stub that prints a fixed inbox.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, copyFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const seats = [
  { name: "Hq", group: "desk", command: "hq", harness: ".", mandate: "Talk." },
  {
    name: "Hynde",
    group: "workers",
    command: "hynde",
    harness: "harnesses/hynde",
    mandate: "Build.",
  },
];

// 2026-12-13 is a Sunday, so the first Tuesday after it is 2026-12-15.
const goAhead = {
  id: "w-1",
  title: "Go-ahead for retro cycle 4",
  kind: "decision",
  createdAt: "2026-12-13T09:00:00Z",
};
const other = {
  id: "w-2",
  title: "Pick a name",
  kind: "decision",
  createdAt: "2026-11-01T09:00:00Z",
};

function wake(beads, seat, today, format) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-wake-retro-"));
  try {
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify({
        seats,
        humans: [{ name: "Rook", command: "rook", pronouns: "they/them", default: true }],
      }),
    );
    mkdirSync(join(dir, "harnesses", "hynde"), { recursive: true });
    writeFileSync(join(dir, "harnesses", "hynde", "AGENTS.md"), "**Mandate:** Build.\n");
    for (const [skill, files] of [
      ["wake", ["wake.sh", "sync.sh", "render-wake.jq", "limit-wake.jq"]],
      ["work-graph", ["memory.sh", "wheelhouse-lib.sh"]],
    ]) {
      mkdirSync(join(dir, "plugin", "skills", skill, "scripts"), { recursive: true });
      for (const f of files)
        copyFileSync(
          join(plugin, "skills", skill, "scripts", f),
          join(dir, "plugin", "skills", skill, "scripts", f),
        );
    }
    const inbox = {
      you: null,
      humans: [
        {
          name: "Rook",
          command: "rook",
          role: "anyone",
          beads,
          held: [],
          merged: [],
          closed: [],
          notes: [],
        },
      ],
      errors: [],
      empty: false,
    };
    writeFileSync(
      join(dir, "plugin", "skills", "work-graph", "scripts", "inbox.sh"),
      `#!/bin/sh\ncat <<'EOF2'\n${JSON.stringify(inbox)}\nEOF2\n`,
    );
    mkdirSync(join(dir, "bin"));
    for (const [name, body] of [
      ["bd", "#!/bin/sh\necho '[]'\n"],
      ["ynm", "#!/bin/sh\necho '[]'\n"],
      ["gh", "#!/bin/sh\nexit 1\n"],
    ]) {
      writeFileSync(join(dir, "bin", name), body);
      chmodSync(join(dir, "bin", name), 0o755);
    }
    const args = [
      join(dir, "plugin", "skills", "wake", "scripts", "wake.sh"),
      "--seat",
      seat,
      "--no-sync",
    ];
    if (format === "text") args.push("--format", "text");
    const r = spawnSync("bash", args, {
      cwd: dir,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        BEADS_ACTOR: "",
        WAKE_TODAY: today,
      },
    });
    assert.equal(r.status, 0, r.stderr);
    return format === "text" ? r.stdout : JSON.parse(r.stdout);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test("from the first Tuesday after the go-ahead was filed, the desk wake shows the section", () => {
  const text = wake([other, goAhead], "hq", "2026-12-15", "text");
  assert.match(
    text,
    /## Retro cycle due\n\n- Go-ahead for retro cycle 4 \(w-1\): open 2 days, due since 2026-12-15\n\nTell the human a retro cycle is due/,
  );
  const at = (h) => text.indexOf(h);
  assert.ok(at("## For the humans") < at("## Retro cycle due"), "after the inbox");
  assert.ok(at("## Retro cycle due") < at("## Who you are"), "before who you are");
  assert.doesNotMatch(text, /Pick a name \(w-2\): open/);
  const json = wake([goAhead], "hq", "2026-12-20", "json");
  assert.deepEqual(json.retroDue, [
    { id: "w-1", title: "Go-ahead for retro cycle 4", dueSince: "2026-12-15", waitingDays: 7 },
  ]);
});

test("a go-ahead filed on a Tuesday is due the next Tuesday, not the same day", () => {
  const filed = { ...goAhead, createdAt: "2026-12-15T09:00:00Z" };
  assert.deepEqual(wake([filed], "hq", "2026-12-21", "json").retroDue, []);
  assert.equal(wake([filed], "hq", "2026-12-22", "json").retroDue[0].dueSince, "2026-12-22");
});

test("before its first Tuesday, or with no go-ahead bead, there is no section", () => {
  assert.deepEqual(wake([goAhead], "hq", "2026-12-14", "json").retroDue, []);
  assert.doesNotMatch(wake([goAhead], "hq", "2026-12-14", "text"), /Retro cycle due/);
  assert.deepEqual(wake([other], "hq", "2026-12-30", "json").retroDue, []);
});

test("another seat's wake has no section, and retroDue is null", () => {
  assert.doesNotMatch(wake([goAhead], "hynde", "2026-12-30", "text"), /Retro cycle due/);
  assert.equal(wake([goAhead], "hynde", "2026-12-30", "json").retroDue, null);
});
