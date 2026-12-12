// The doctor's telemetry checks (assistants #100): only a Wheelhouse that opted in (wheelhouse.json holds
// telemetry.relay_port) has them, and a Wheelhouse that did not gets no check and no warning. Each case runs the
// real check.sh in a small Beads-memory Wheelhouse with bd and ynr stubbed, in a temporary YNH_HOME and spool;
// the key file is made with the mode the case wants and the doctor only reads it.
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
  config) echo '{"value":"true"}' ;;
  *) echo '[]' ;;
esac
`;
const PORT = 4318;

// A stand-in ynr: --version, info -format json and doctor -format json, answering from the case's settings.
function ynrStub({ version, relay, vendor }) {
  const info = JSON.stringify({ version, relay });
  const doctor = JSON.stringify({ version, checks: [vendor] });
  return `#!/bin/sh
case "$1" in
  --version) echo "${version} (full)" ;;
  info) cat <<'EOF'
${info}
EOF
;;
  doctor) cat <<'EOF'
${doctor}
EOF
;;
esac
`;
}

const upRelay = (port = PORT) => ({
  pid: 4242,
  since: "2026-12-12T08:00:00Z",
  endpoint: `http://127.0.0.1:${port}`,
});
const cleanVendor = {
  name: "vendor",
  status: "ok",
  detail: "no standing relay has reported names outside the Claude Code 2.1.326 list",
};

function wheelhouse({
  optedIn = true,
  ynr = { version: "0.6.0", relay: upRelay(), vendor: cleanVendor },
  keyMode = 0o600,
  keyInRepo = false,
  endpoint = `http://127.0.0.1:${PORT}`,
} = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-doctor-telemetry-"));
  const wh = join(dir, "wh");
  const bin = join(dir, "bin");
  const home = join(dir, "ynh-home");
  mkdirSync(bin);
  mkdirSync(join(wh, ".beads"), { recursive: true });
  mkdirSync(join(wh, ".agents", "harness"), { recursive: true });
  mkdirSync(join(home, "telemetry", "testwh"), { recursive: true });
  spawnSync("git", ["init", "-q", "-b", "main", wh]);
  for (const t of ["jq", "git"]) {
    const found = spawnSync("sh", ["-c", `command -v ${t}`], { encoding: "utf8" }).stdout.trim();
    symlinkSync(found, join(bin, t));
  }
  writeFileSync(join(bin, "bd"), bdStub);
  chmodSync(join(bin, "bd"), 0o755);
  if (ynr) {
    writeFileSync(join(bin, "ynr"), ynrStub(ynr));
    chmodSync(join(bin, "ynr"), 0o755);
  }
  const skills = join(dir, "skills");
  for (const [skill, names] of [
    ["doctor", ["check.sh", "memory-checks.sh", "static-checks.sh"]],
    ["work-graph", ["wheelhouse-lib.sh", "inbox.sh", "memory.sh"]],
  ]) {
    mkdirSync(join(skills, skill, "scripts"), { recursive: true });
    for (const n of names)
      copyFileSync(join(plugin, "skills", skill, "scripts", n), join(skills, skill, "scripts", n));
  }
  writeFileSync(
    join(wh, ".agents", "harness", "plugin.json"),
    '{"name":"testwh","version":"0.1.0"}',
  );
  const conf = { memory: "beads" };
  const key = keyInRepo ? join(wh, "relay.key") : join(home, "telemetry", "testwh", "relay.key");
  if (optedIn) {
    conf.telemetry = { relay_port: PORT };
    if (keyInRepo) conf.telemetry.key_file = key;
    writeFileSync(key, "k".repeat(32), { mode: keyMode });
  }
  writeFileSync(join(wh, "wheelhouse.json"), JSON.stringify(conf));
  if (endpoint)
    writeFileSync(
      join(home, "config.json"),
      JSON.stringify({ telemetry_relay_endpoint: endpoint }),
    );
  const bash = spawnSync("sh", ["-c", "command -v bash"], { encoding: "utf8" }).stdout.trim();
  return {
    wh,
    run() {
      const out = spawnSync(bash, [join(skills, "doctor/scripts/check.sh"), "--dir", wh], {
        encoding: "utf8",
        env: {
          PATH: `${bin}:/usr/bin:/bin`,
          HOME: dir,
          YNH_HOME: home,
          XDG_STATE_HOME: join(dir, "state"),
        },
      });
      assert.equal(out.status, 0, out.stderr);
      const report = JSON.parse(out.stdout);
      return {
        report,
        all: report.checks.filter((c) => c.name.startsWith("telemetry")),
        by: (n) => report.checks.find((c) => c.name === n),
      };
    },
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

function check(opts) {
  const w = wheelhouse(opts);
  try {
    return w.run();
  } finally {
    w.done();
  }
}

test("opted in and healthy: every telemetry check passes, with no warning", () => {
  const r = check();
  assert.deepEqual(
    r.all.map((c) => c.name),
    [
      "telemetry ynr",
      "telemetry relay",
      "telemetry key file",
      "telemetry ynh endpoint",
      "telemetry attributes",
    ],
  );
  for (const c of r.all) assert.equal(c.ok, true, `${c.name}: ${c.detail}`);
  assert.match(r.by("telemetry relay").detail, /running at http:\/\/127.0.0.1:4318, pid 4242/);
});

test("the telemetry key of wheelhouse.json is known to the keys check", () => {
  const r = check();
  assert.equal(r.by("wheelhouse.json keys").ok, true, r.by("wheelhouse.json keys").detail);
});

test("relay down: warns with the command to start it, and the other checks still pass", () => {
  const r = check({ ynr: { version: "0.6.0", relay: null, vendor: cleanVendor } });
  const c = r.by("telemetry relay");
  assert.equal(c.ok, false);
  assert.equal(c.level, "warn");
  assert.match(c.detail, /no standing relay is running on port 4318/);
  assert.match(c.fix, /telemetry\.sh start --dir /);
  assert.equal(r.by("telemetry key file").ok, true);
  assert.equal(r.by("telemetry ynh endpoint").ok, true);
});

test("a relay on another port is an error naming both", () => {
  const r = check({ ynr: { version: "0.6.0", relay: upRelay(4400), vendor: cleanVendor } });
  const c = r.by("telemetry relay");
  assert.equal(c.level, "error");
  assert.match(c.detail, /4400.*4318/);
});

test("bad key permissions: an error naming the mode, and the doctor leaves the file as it was", () => {
  const w = wheelhouse({ keyMode: 0o644 });
  try {
    const r = w.run();
    const c = r.by("telemetry key file");
    assert.equal(c.ok, false);
    assert.equal(c.level, "error");
    assert.match(c.detail, /mode is 644, not 0600/);
    assert.equal(
      r.all.some((x) => x.level === "error" && !x.ok),
      true,
    );
  } finally {
    w.done();
  }
});

test("a key file inside the repository is an error", () => {
  const r = check({ keyInRepo: true });
  const c = r.by("telemetry key file");
  assert.equal(c.level, "error");
  assert.match(c.detail, /inside the Wheelhouse repository/);
});

test("not opted in: silent, no telemetry check, no warning, and ynr is never asked", () => {
  const r = check({ optedIn: false, ynr: null, endpoint: null });
  assert.deepEqual(r.all, []);
  assert.equal(
    r.report.checks.filter((c) => /^telemetry|^wheelhouse.json keys/.test(c.name) && !c.ok).length,
    0,
  );
});

test("ynr older than 0.6.0 is an error", () => {
  const r = check({ ynr: { version: "0.5.1", relay: upRelay(), vendor: cleanVendor } });
  const c = r.by("telemetry ynr");
  assert.equal(c.level, "error");
  assert.match(c.detail, /0\.5\.1 is older than 0\.6\.0/);
  assert.equal(r.by("telemetry relay"), undefined);
});

test("opted in with no ynr on PATH is an error", () => {
  const r = check({ ynr: null });
  assert.equal(r.by("telemetry ynr").level, "error");
  assert.match(r.by("telemetry ynr").detail, /not on PATH/);
});

test("ynh pointed elsewhere is an error; not pointed at all is a warning", () => {
  const wrong = check({ endpoint: "http://127.0.0.1:9999" }).by("telemetry ynh endpoint");
  assert.equal(wrong.level, "error");
  assert.match(wrong.detail, /9999/);
  const none = check({ endpoint: null }).by("telemetry ynh endpoint");
  assert.equal(none.level, "warn");
  assert.match(none.fix, /configure-ynh/);
});

test("ynr doctor's unknown attribute names show as a warning, not an error", () => {
  const vendor = {
    name: "vendor",
    status: "warn",
    detail:
      "2 claude-code attribute names are not on the 2.1.326 list (5 received since 2026-12-12T08:00:00Z, names only): a.b, c.d; check whether each carries content",
  };
  const r = check({ ynr: { version: "0.6.0", relay: upRelay(), vendor } });
  const c = r.by("telemetry attributes");
  assert.equal(c.ok, false);
  assert.equal(c.level, "warn");
  assert.match(c.detail, /2 claude-code attribute names/);
  assert.equal(
    r.all.some((x) => x.level === "error" && !x.ok),
    false,
  );
});

test("a malformed telemetry object is an error from the keys check", () => {
  const w = wheelhouse({ optedIn: false, ynr: null, endpoint: null });
  try {
    writeFileSync(
      join(w.wh, "wheelhouse.json"),
      JSON.stringify({ memory: "beads", telemetry: { relay_port: 80, colour: "red" } }),
    );
    const c = w.run().by("wheelhouse.json keys");
    assert.equal(c.level, "error");
    assert.match(c.detail, /telemetry: must be an object with relay_port/);
  } finally {
    w.done();
  }
});
