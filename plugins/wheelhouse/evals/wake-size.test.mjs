// The wake block is read into every new session, so its size is bounded whatever the Wheelhouse holds.
// A fixed input with every list and text far too big runs through limit-wake.jq and render-wake.jq, so
// the measure never depends on a live Wheelhouse.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const scripts = join(dirname(fileURLToPath(import.meta.url)), "..", "skills", "wake", "scripts");
const text = "word ".repeat(600);
const many = (make) => Array.from({ length: 300 }, (_, i) => make(i));
const bead = (i) => ({
  id: `x-${i}`,
  title: text,
  askedBy: "albarn",
  unblocks: 1,
  why: "held",
  ref: { short: `repo #${i}`, url: `https://github.com/eyelock/assistants/pull/${i}` },
});

const everything = (seat, group) => ({
  seat,
  group,
  sync: {},
  session: {},
  identity: text,
  mandate: "Work.",
  handoff: text,
  handoffId: "H1",
  facts: many(() => text),
  totals: { facts: 200, closeNotes: 200, handoffs: 200, kudos: 200, closed: 900, ownCapped: true },
  kudos: many(() => text),
  closeNotes: many((i) => ({ bead: `x-${i}`, note: text })),
  record: many(() => text),
  inProgress: many(() => `${text} (waiting on PR https://github.com/eyelock/assistants/pull/1)`),
  assigned: many(() => text),
  unassignedReady: many(() => text),
  retro: [],
  workRead: true,
  inbox:
    group === "desk"
      ? {
          humans: [
            {
              name: "Pat",
              role: "anyone",
              beads: many(bead),
              notes: many((i) => ({ content: text, memoryId: `N${i}` })),
              held: many(bead),
              merged: many(bead),
              closed: many(bead),
              ready: many(bead),
            },
          ],
        }
      : null,
  asks:
    group === "desk"
      ? {
          asks: many((i) => ({ id: `a-${i}`, title: text })),
          reports: many((i) => ({ id: `R${i}`, title: text, text, at: `${i}` })),
        }
      : null,
});

const jq = (args, input) => {
  const out = spawnSync(
    "jq",
    ["--arg", "memsh", "/opt/skills/work-graph/scripts/memory.sh", ...args],
    {
      encoding: "utf8",
      input,
    },
  );
  assert.equal(out.status, 0, out.stderr);
  return out.stdout;
};

for (const [seat, group, max] of [
  ["desk", "desk", 10_000],
  ["tess", "workers", 6_000],
]) {
  test(`a ${group} wake with far too much of everything stays under ${max} characters`, () => {
    const short = jq(
      ["-f", join(scripts, "limit-wake.jq")],
      JSON.stringify(everything(seat, group)),
    );
    const block = jq(["-r", "-f", join(scripts, "render-wake.jq")], short);
    assert.ok(block.length <= max, `${block.length} characters`);
    assert.match(block, /## How much you are seeing/);
  });
}
