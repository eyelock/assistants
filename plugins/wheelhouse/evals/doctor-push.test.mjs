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
  dolt) if [ -n "$PROXIED" ]; then echo "Error: not supported in proxied-server mode" >&2; exit 1; fi; echo '[{"name":"origin"}]' ;;
  sql) if [ "$SERVER_REMOTES" = fail ]; then exit 1; fi; printf '[{"n":%s}]' "\${SERVER_REMOTES:-0}" ;;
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
    dir,
    bin,
    skills,
    bash,
    file(rel, text) {
      mkdirSync(dirname(join(wh, rel)), { recursive: true });
      writeFileSync(join(wh, rel), text);
    },
    proxied() {
      writeFileSync(join(wh, ".beads", "metadata.json"), '{"dolt_mode":"proxied-server"}');
    },
    checks(autoPush, env = {}) {
      const out = spawnSync(bash, [join(skills, "doctor/scripts/check.sh"), "--dir", wh], {
        encoding: "utf8",
        env: { PATH: `${bin}:/usr/bin:/bin`, HOME: dir, AUTO_PUSH: autoPush, ...env },
      });
      assert.equal(out.status, 0, out.stderr);
      return JSON.parse(out.stdout).checks;
    },
    shared(autoPush, env) {
      return this.checks(autoPush, env).find((c) => c.name === "work graph shared");
    },
    // Install the plugin's own patrol-watch and bd-push.sh beside the doctor, as a plugin install does.
    withPatrolWatch() {
      mkdirSync(join(skills, "patrol-watch", "scripts"), { recursive: true });
      copyFileSync(
        join(plugin, "skills/patrol-watch/scripts/watch.sh"),
        join(skills, "patrol-watch/scripts/watch.sh"),
      );
      copyFileSync(
        join(plugin, "skills/work-graph/scripts/bd-push.sh"),
        join(skills, "work-graph/scripts/bd-push.sh"),
      );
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

// Proxied-server mode: bd refuses `bd dolt remote list` and `bd dolt push`, so the remote is read from the
// server's dolt_remotes table and the scheduled push must call the server's dolt_push.
const SERVER = { PROXIED: "1" };

test("proxied-server mode, a server remote and a scheduled dolt_push: accepted", () => {
  const w = wheelhouse();
  try {
    w.proxied();
    w.file("scripts/bd-push.sh", "#!/bin/sh\nbd sql \"call dolt_push('origin','main')\"\n");
    const checks = w.checks("false", { ...SERVER, SERVER_REMOTES: "1" });
    const c = checks.find((x) => x.name === "work graph shared");
    assert.equal(c.ok, true);
    assert.match(c.detail, /proxied-server mode/);
    assert.match(c.detail, /scripts\/bd-push\.sh/);
    // A Wheelhouse that keeps its memory in Beads reads the same remote, not a false "no remote".
    const m = checks.find((x) => x.name === "beads memory shared");
    assert.equal(m.ok, true, m.detail);
  } finally {
    w.done();
  }
});

test("proxied-server mode, a server remote and the plugin's own patrol-watch push: accepted with no script of the Wheelhouse's own", () => {
  const w = wheelhouse();
  try {
    w.proxied();
    w.withPatrolWatch();
    const c = w.shared("false", { ...SERVER, SERVER_REMOTES: "1" });
    assert.equal(c.ok, true, c.detail);
    assert.match(c.detail, /patrol-watch/);
    assert.match(c.detail, /dolt_push/);
  } finally {
    w.done();
  }
});

test("proxied-server mode, a server remote but only a bd dolt push scheduled: warns, naming dolt_push", () => {
  const w = wheelhouse();
  try {
    w.proxied();
    w.file("scripts/bd-push.sh", "#!/bin/sh\nbd dolt push\n");
    const c = w.shared("false", { ...SERVER, SERVER_REMOTES: "1" });
    assert.equal(c.ok, false);
    assert.match(c.detail, /no scheduled push calls the server's dolt_push/);
    assert.match(c.fix, /call dolt_push/);
  } finally {
    w.done();
  }
});

test("proxied-server mode, no server remote: warns, with the server's way to add one", () => {
  const w = wheelhouse();
  try {
    w.proxied();
    const checks = w.checks("false", { ...SERVER, SERVER_REMOTES: "0" });
    const c = checks.find((x) => x.name === "work graph shared");
    assert.equal(c.ok, false);
    assert.match(c.detail, /no Dolt remote/);
    assert.match(c.fix, /call dolt_remote\('add'/);
    const m = checks.find((x) => x.name === "beads memory shared");
    assert.equal(m.ok, false);
    assert.match(m.fix, /call dolt_remote\('add'/);
    assert.doesNotMatch(m.fix, /bd dolt (remote add|push)/);
  } finally {
    w.done();
  }
});

test("proxied-server mode, the server's remotes unreadable: warns that it could not read them, not that there is none", () => {
  const w = wheelhouse();
  try {
    w.proxied();
    const c = w.shared("false", { ...SERVER, SERVER_REMOTES: "fail" });
    assert.equal(c.ok, false);
    assert.match(c.detail, /could not be read/);
  } finally {
    w.done();
  }
});

test("session holds: the doctor fails when .wheelhouse/sessions is not git-ignored, and passes when it is", () => {
  const w = wheelhouse();
  const check = () => {
    const out = spawnSync(w.bash, [join(w.skills, "doctor/scripts/check.sh"), "--dir", w.wh], {
      encoding: "utf8",
      env: { PATH: `${w.bin}:/usr/bin:/bin`, HOME: w.dir, AUTO_PUSH: "true" },
    });
    return JSON.parse(out.stdout).checks.find((c) => c.name === "session holds ignored");
  };
  try {
    assert.equal(check().ok, true, "no folder yet: nothing to ignore");
    w.file(".wheelhouse/sessions/hynde.json", "{}");
    const bad = check();
    assert.equal(bad.ok, false);
    assert.equal(bad.level, "error");
    assert.match(bad.fix, /\.gitignore/);
    w.file(".wheelhouse/sessions/.gitignore", "*\n");
    assert.equal(check().ok, true);
  } finally {
    w.done();
  }
});
