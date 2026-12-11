// The doctor's "work graph shared" check: dolt.auto-push on, off with a scheduled push (a script that runs
// bd dolt push), and off with none. Each case runs the real check.sh in a small Wheelhouse with bd stubbed.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const bdStub = `#!/bin/sh
case "$1" in
  version) echo "bd version 1.3.2 (stub)" ;;
  memories) echo '{"schema_version":1}' ;;
  dolt) echo '[{"name":"origin"}]' ;;
  config) printf '{"value":"%s"}' "$AUTO_PUSH" ;;
  *) echo '[]' ;;
esac
`;

function wheelhouse() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-doctor-push-"));
  const wh = join(dir, "wh");
  const bin = join(dir, "bin");
  mkdirSync(bin);
  mkdirSync(join(wh, ".beads"), { recursive: true });
  spawnSync("git", ["init", "-q", "-b", "main", wh]);
  spawnSync("git", ["-C", wh, "remote", "add", "origin", "https://example.invalid/wh.git"]);
  for (const t of ["jq", "git"]) {
    const found = spawnSync("sh", ["-c", `command -v ${t}`], { encoding: "utf8" }).stdout.trim();
    symlinkSync(found, join(bin, t));
  }
  writeFileSync(join(bin, "bd"), bdStub);
  chmodSync(join(bin, "bd"), 0o755);
  const skills = join(dir, "skills");
  for (const [skill, names] of [
    ["doctor", ["check.sh", "memory-checks.sh", "static-checks.sh"]],
    ["work-graph", ["wheelhouse-lib.sh", "inbox.sh", "memory.sh"]],
  ]) {
    mkdirSync(join(skills, skill, "scripts"), { recursive: true });
    for (const n of names)
      copyFileSync(join(plugin, "skills", skill, "scripts", n), join(skills, skill, "scripts", n));
  }
  writeFileSync(join(wh, "wheelhouse.json"), JSON.stringify({ memory: "beads" }));
  const bash = spawnSync("sh", ["-c", "command -v bash"], { encoding: "utf8" }).stdout.trim();
  return {
    wh,
    file(rel, text) {
      mkdirSync(dirname(join(wh, rel)), { recursive: true });
      writeFileSync(join(wh, rel), text);
    },
    shared(autoPush) {
      const out = spawnSync(bash, [join(skills, "doctor/scripts/check.sh"), "--dir", wh], {
        encoding: "utf8",
        env: { PATH: `${bin}:/usr/bin:/bin`, HOME: dir, AUTO_PUSH: autoPush },
      });
      assert.equal(out.status, 0, out.stderr);
      return JSON.parse(out.stdout).checks.find((c) => c.name === "work graph shared");
    },
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

test("auto-push on: reports pushing after each write", () => {
  const w = wheelhouse();
  try {
    const c = w.shared("true");
    assert.equal(c.ok, true);
    assert.match(c.detail, /pushes after each write/);
  } finally {
    w.done();
  }
});

test("auto-push off with a scheduled push: accepted, no warning, no advice to turn it on", () => {
  const w = wheelhouse();
  try {
    w.file("scripts/bd-push.sh", "#!/bin/sh\ntimeout 120 bd dolt push\n");
    const c = w.shared("false");
    assert.equal(c.ok, true);
    assert.equal(c.level, "info");
    assert.match(
      c.detail,
      /off on purpose|scheduled push runs bd dolt push \(scripts\/bd-push\.sh\)/,
    );
    assert.doesNotMatch(c.detail, /turn on/);
    assert.equal(c.fix ?? "", "");
  } finally {
    w.done();
  }
});

test("auto-push off with no scheduled push: information naming both options, not a warning", () => {
  const w = wheelhouse();
  try {
    const c = w.shared("false");
    assert.equal(c.ok, true);
    assert.equal(c.level, "info");
    assert.match(c.detail, /no scheduled push was found/);
    assert.match(c.detail, /turn on dolt\.auto-push/);
    assert.match(c.detail, /schedule a bd dolt push/);
  } finally {
    w.done();
  }
});
