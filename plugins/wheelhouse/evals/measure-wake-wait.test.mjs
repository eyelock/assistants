// measure-wake-wait.sh (assistants #387) starts N simulated seats at once and reports how long the
// wake's bd reads waited. This runs it against a stand-in bd that lets one call in at a time, as
// bd's embedded database does (and lets go when it is killed), so a read that waits longer than its limit fails: without the
// queue some reads fail, with it every read finishes.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "wake",
  "scripts",
  "measure-wake-wait.sh",
);

const gateBd = `i=0; got=0
while [ "$i" -lt 100 ]; do mkdir "$GATE" 2>/dev/null && { got=1; break; }; i=$((i+1)); sleep 0.1; done
[ "$got" = 1 ] || exit 1
trap 'rmdir "$GATE"; exit 143' TERM
sleep 0.5; rmdir "$GATE"; trap - TERM; echo '[]'`;

const rows = (out) =>
  out
    .split("\n")
    .filter((l) => /^\| \d/.test(l))
    .map((l) => l.split("|").map((c) => c.trim()))
    .map(([, seats, queue, reads, failed, max, avg]) => ({
      seats: Number(seats),
      queue,
      reads: Number(reads),
      failed: Number(failed),
      max: Number(max),
      avg: Number(avg),
    }));

test("measure-wake-wait: reads fail without the queue and all finish with it", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-measure-"));
  try {
    mkdirSync(join(dir, ".beads"));
    mkdirSync(join(dir, "bin"));
    writeFileSync(join(dir, "bin", "bd"), `#!/bin/sh\n${gateBd}\n`);
    chmodSync(join(dir, "bin", "bd"), 0o755);
    const r = spawnSync(
      "bash",
      [script, "--dir", dir, "--seats", "1 3", "--queue", "both", "--limit", "2"],
      {
        encoding: "utf8",
        timeout: 120000,
        env: {
          ...process.env,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
          GATE: join(dir, "gate"),
        },
      },
    );
    assert.equal(r.status, 0, r.stderr);
    assert.match(
      r.stdout,
      /^\| Seats \| Queue \| Reads \| Failed \| Max wait \(s\) \| Avg wait \(s\) \|/,
    );
    const t = rows(r.stdout);
    const row = (seats, queue) => t.find((x) => x.seats === seats && x.queue === queue);
    assert.equal(row(1, "on").reads, 4);
    assert.equal(row(1, "on").failed, 0);
    assert.equal(row(3, "on").reads, 12);
    assert.equal(row(3, "on").failed, 0, "with the queue every read finishes");
    assert.ok(row(3, "off").failed > 0, "without it the late reads outwait their limit");
    assert.ok(row(3, "on").max > row(1, "on").max, "the wait grows with the seats ahead");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("measure-wake-wait: refuses a folder with no .beads and a bad count", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-measure-"));
  try {
    const none = spawnSync("bash", [script, "--dir", dir], { encoding: "utf8" });
    assert.equal(none.status, 2);
    assert.match(none.stderr, /no \.beads/);
    mkdirSync(join(dir, ".beads"));
    const bad = spawnSync("bash", [script, "--dir", dir, "--seats", "six"], { encoding: "utf8" });
    assert.equal(bad.status, 2);
    assert.match(bad.stderr, /list of counts/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
