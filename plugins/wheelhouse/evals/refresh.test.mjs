// The refresh skill maps a git diff, after a pull, to what it needs: ynh installs, a trust
// instruction for the human, restarts, or nothing. Each case builds a small Wheelhouse in git, makes
// a commit, and runs the real refresh.sh over the diff, with ynh, ynm and the doctor stubbed on PATH
// (the stubs log every call to $STUB_LOG, so a test can see what was run and what was not).
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const refreshSh = join(plugin, "skills", "refresh", "scripts", "refresh.sh");

// ynh: logs the call; ls answers from $YNH_LS; install fails for a path named in $YNH_FAIL.
const ynhStub = `#!/bin/sh
printf 'ynh %s\\n' "$*" >> "$STUB_LOG"
case "$1" in
  ls) cat "$YNH_LS" ;;
  install) [ "$2" = "$YNH_FAIL" ] && { echo "install failed" >&2; exit 1; }; echo "installed $2" ;;
  update) echo "updated $2" ;;
  trust) [ "$2" = ls ] && { cat "$YNH_TRUST"; exit 0; }; echo "ynh trust accept and show must never be run" >&2; exit 1 ;;
esac
`;
// ynm: recall prints a pinned identity for every seat except those in $UNBORN.
const ynmStub = `#!/bin/sh
printf 'ynm %s\\n' "$*" >> "$STUB_LOG"
ns=""; prev=""
for a in "$@"; do [ "$prev" = --namespace ] && ns="$a"; prev="$a"; done
seat=\${ns##*/}
case " $UNBORN " in *" $seat "*) echo '[]' ;; *) printf '[{"namespace":"%s","pinned":true}]\\n' "$ns" ;; esac
`;
const doctorStub = `#!/bin/sh
echo '{"ok":true,"dir":".","checks":[{"name":"stub","ok":true,"level":"info","detail":"fine","fix":null}]}'
`;

const SEATS = [
  ["hq", "desk"],
  ["eno", "crew"],
  ["wick", "workers"],
  ["dree", "standing"],
];
const manifest = (name, over = {}) => ({
  name,
  version: "0.1.0",
  labels: { wheelhouse: "hq" },
  includes: [
    { git: "https://example.com/assistants", path: "plugins/wheelhouse" },
    { git: "../..", path: ".agents", pick: ["skills/roster"] },
  ],
  ...over,
});

function write(root, rel, content) {
  mkdirSync(dirname(join(root, rel)), { recursive: true });
  writeFileSync(
    join(root, rel),
    typeof content === "string" ? content : `${JSON.stringify(content, null, 2)}\n`,
  );
}
const git = (cwd, ...args) =>
  spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@t", ...args], {
    cwd,
    encoding: "utf8",
  });

function ynhLs(names, installedRef = "aaa", availableRef = "aaa", isPinned = false) {
  return {
    harnesses: names.map((name) => ({
      id: `local/${name}`,
      name,
      includes: [
        {
          git: "https://example.com/assistants",
          path: "plugins/wheelhouse",
          ref_installed: installedRef,
          ref_available: availableRef,
          is_pinned: isPinned,
        },
      ],
    })),
  };
}

// ynh trust ls --format json: every seat accepted unless named in `states` (seat -> state).
function trustLs(states = {}) {
  return SEATS.map(([c]) => ({ harness: `local/${c}`, state: states[c] ?? "accepted" }));
}

function wheelhouse() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-refresh-"));
  const wh = join(dir, "wh");
  mkdirSync(join(dir, "bin"));
  for (const [name, body] of [
    ["ynh", ynhStub],
    ["ynm", ynmStub],
    ["doctor.sh", doctorStub],
  ]) {
    writeFileSync(join(dir, "bin", name), body);
    chmodSync(join(dir, "bin", name), 0o755);
  }
  git(dir, "init", "-q", "-b", "main", wh);
  write(wh, "AGENTS.md", "# hq\n");
  write(wh, ".agents/harness/plugin.json", manifest("hq", { workspace: ["../api"] }));
  write(wh, ".agents/skills/roster/SKILL.md", "roster\n");
  write(wh, ".agents/skills/roster/assets/roster.json", {
    seats: SEATS.map(([command, group]) => ({
      name: command,
      command,
      group,
      harness: command === "hq" ? "." : `harnesses/${command}`,
    })),
  });
  write(wh, ".agents/skills/extra/SKILL.md", "extra\n");
  write(wh, "scripts/wake.sh", "#!/bin/sh\n# v1\n");
  write(wh, "docs/notes.md", "notes\n");
  for (const [command] of SEATS.slice(1)) {
    write(wh, `harnesses/${command}/AGENTS.md`, `# ${command}\n`);
    write(wh, `harnesses/${command}/.agents/harness/plugin.json`, manifest(command));
    write(wh, `harnesses/${command}/.agents/harness/pinned-skills.md`, "pins\n");
  }
  // dree's include of ../.. picks skills/extra as well.
  write(
    wh,
    "harnesses/dree/.agents/harness/plugin.json",
    manifest("dree", {
      includes: [{ git: "../..", path: ".agents", pick: ["skills/roster", "skills/extra"] }],
    }),
  );
  git(wh, "add", "-A");
  git(wh, "commit", "-qm", "base");
  writeFileSync(join(dir, "ls.json"), JSON.stringify(ynhLs(SEATS.map(([c]) => c))));
  writeFileSync(join(dir, "trust.json"), JSON.stringify(trustLs()));
  const env = (extra = {}) => ({
    ...process.env,
    PATH: `${join(dir, "bin")}:${process.env.PATH}`,
    STUB_LOG: join(dir, "stub.log"),
    YNH_LS: join(dir, "ls.json"),
    YNH_TRUST: join(dir, "trust.json"),
    YNH_FAIL: "",
    UNBORN: "",
    YNH_HOME: join(dir, "ynhhome"),
    ...extra,
  });
  return {
    dir,
    wh,
    // Commit the changes `fn` makes, then run refresh over base..new.
    change(fn) {
      fn((rel, content) => write(wh, rel, content));
      git(wh, "add", "-A");
      git(wh, "commit", "-qm", "change");
    },
    run(args = [], extra = {}) {
      const out = spawnSync(
        "bash",
        [refreshSh, "--dir", wh, "--doctor", join(dir, "bin", "doctor.sh"), ...args],
        { encoding: "utf8", env: env(extra) },
      );
      let json = null;
      try {
        json = JSON.parse(out.stdout);
      } catch {}
      return { ...out, json };
    },
    log: () =>
      existsSync(join(dir, "stub.log")) ? readFileSync(join(dir, "stub.log"), "utf8") : "",
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

const diff = ["HEAD~1..HEAD"];

test("a changed seat is reinstalled alone, and a pinned-skills.md change is nothing", () => {
  const w = wheelhouse();
  try {
    w.change((put) => {
      put("harnesses/wick/AGENTS.md", "# wick, changed\n");
      put("harnesses/eno/.agents/harness/pinned-skills.md", "new pins\n");
      put("docs/notes.md", "changed notes\n");
    });
    const r = w.run(diff);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.install, ["ynh install harnesses/wick"]);
    assert.deepEqual(r.json.restart, ["wick"]);
    assert.deepEqual(r.json.trust, []);
    assert.ok(r.json.ignored.includes("docs/notes.md"));
    assert.ok(r.json.ignored.includes("harnesses/eno/.agents/harness/pinned-skills.md"));
    assert.match(w.log(), /^ynh install harnesses\/wick$/m);
    assert.doesNotMatch(w.log(), /install harnesses\/eno/);
    assert.equal(r.json.doctor.ok, true);
  } finally {
    w.done();
  }
});

test("the root AGENTS.md, root plugin.json and the roster reinstall the desk and every seat", () => {
  for (const change of [
    (put) => put("AGENTS.md", "# hq, changed\n"),
    (put) =>
      put(
        ".agents/harness/plugin.json",
        manifest("hq", { workspace: ["../api"], description: "changed" }),
      ),
    (put) => put(".agents/skills/roster/assets/extra.md", "roster change\n"),
  ]) {
    const w = wheelhouse();
    try {
      w.change(change);
      const r = w.run(diff);
      assert.equal(r.status, 0, r.stderr);
      assert.deepEqual(r.json.install, [
        "ynh install .",
        "ynh install harnesses/dree",
        "ynh install harnesses/eno",
        "ynh install harnesses/wick",
      ]);
      assert.deepEqual(r.json.restart, ["dree", "eno", "hq", "wick"]);
      assert.deepEqual(r.json.trust, []);
    } finally {
      w.done();
    }
  }
});

test("another desk skill reinstalls the desk and only the seats whose ../.. include picks it", () => {
  const w = wheelhouse();
  try {
    w.change((put) => put(".agents/skills/extra/SKILL.md", "extra, changed\n"));
    const r = w.run(diff);
    assert.deepEqual(r.json.install, ["ynh install .", "ynh install harnesses/dree"]);
    assert.deepEqual(r.json.restart, ["dree", "hq"]);
  } finally {
    w.done();
  }
});

test("a workspace folder added to a harness prints a trust instruction and never runs it", () => {
  const w = wheelhouse();
  try {
    w.change((put) => {
      put(
        "harnesses/wick/.agents/harness/plugin.json",
        manifest("wick", { workspace: ["../../api"] }),
      );
      put(".agents/harness/plugin.json", manifest("hq", { workspace: ["../api", "../web"] }));
      // An unchanged workspace is not a trust change.
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", { description: "just words" }),
      );
    });
    const r = w.run(diff);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.trust, ["ynh trust accept local/hq", "ynh trust accept local/wick"]);
    assert.doesNotMatch(w.log(), /ynh trust (accept|show)/);
    assert.ok(r.json.install.includes("ynh install harnesses/eno"));
  } finally {
    w.done();
  }
});

test("a hook, MCP server, sensor or launch focus change prints a trust instruction, and so does a removed workspace folder", () => {
  const w = wheelhouse();
  try {
    w.change((put) => {
      put(
        "harnesses/wick/.agents/harness/plugin.json",
        manifest("wick", { hooks: { before_tool: [{ command: "echo hi" }] } }),
      );
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", { mcp_servers: { x: { command: "x" } }, launch_focus: "wake" }),
      );
      put(
        "harnesses/dree/.agents/harness/plugin.json",
        manifest("dree", { sensors: { s: { command: "true" } } }),
      );
      put(".agents/harness/plugin.json", manifest("hq", { workspace: [] }));
    });
    const r = w.run(diff);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.trust, [
      "ynh trust accept local/dree",
      "ynh trust accept local/eno",
      "ynh trust accept local/hq",
      "ynh trust accept local/wick",
    ]);
    assert.doesNotMatch(w.log(), /ynh trust (accept|show)/);
  } finally {
    w.done();
  }
});

test("a hook in a profile, a changed launch focus prompt and a delegates_to focus change each print a trust instruction; delegates and unrelated profile text do not", () => {
  const base = {
    launch_focus: "wake",
    focuses: { wake: { prompt: "wake up" } },
    profiles: { ci: { hooks: { before_tool: [{ command: "echo a" }] }, description: "words" } },
    delegates_to: [{ git: "https://example.com/d", focus: "review" }],
  };
  const w = wheelhouse();
  try {
    w.change((put) => {
      for (const c of ["eno", "wick", "dree"])
        put(`harnesses/${c}/.agents/harness/plugin.json`, manifest(c, base));
    });
    // The first change only gave eno, wick and dree these fields (dree is new in no sense: it existed).
    w.change((put) => {
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", {
          ...base,
          profiles: { ci: { hooks: { before_tool: [{ command: "echo b" }] } } },
        }),
      );
      put(
        "harnesses/wick/.agents/harness/plugin.json",
        manifest("wick", { ...base, focuses: { wake: { prompt: "wake up, now" } } }),
      );
      put(
        "harnesses/dree/.agents/harness/plugin.json",
        manifest("dree", {
          ...base,
          delegates_to: [{ git: "https://example.com/d", focus: "audit" }],
        }),
      );
      // Only profile text outside what the digest covers changes: not a trust change.
      put(
        ".agents/harness/plugin.json",
        manifest("hq", { workspace: ["../api"], profiles: { ci: { description: "other words" } } }),
      );
    });
    const r = w.run(["HEAD~1..HEAD"]);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.trust, [
      "ynh trust accept local/dree",
      "ynh trust accept local/eno",
      "ynh trust accept local/wick",
    ]);
  } finally {
    w.done();
  }
});

test("an include added to a profile prints a trust instruction", () => {
  const w = wheelhouse();
  try {
    w.change((put) =>
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", { profiles: { ci: { description: "a" } } }),
      ),
    );
    w.change((put) =>
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", {
          profiles: { ci: { description: "a", includes: [{ git: "https://example.com/x" }] } },
        }),
      ),
    );
    const r = w.run(["HEAD~1..HEAD"]);
    assert.deepEqual(r.json.trust, ["ynh trust accept local/eno"]);
  } finally {
    w.done();
  }
});

test("a profile description change alone is not a trust change", () => {
  const w = wheelhouse();
  try {
    w.change((put) =>
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", { profiles: { ci: { description: "a" } } }),
      ),
    );
    w.change((put) =>
      put(
        "harnesses/eno/.agents/harness/plugin.json",
        manifest("eno", { profiles: { ci: { description: "b" } } }),
      ),
    );
    const r = w.run(["HEAD~1..HEAD"]);
    assert.deepEqual(r.json.trust, []);
  } finally {
    w.done();
  }
});

test("a seat ynh lists as unavailable is noted with its problems and what fixes it, and is not offered trust accept", () => {
  const w = wheelhouse();
  try {
    writeFileSync(
      join(w.dir, "trust.json"),
      JSON.stringify([
        ...trustLs({ wick: "x" }).filter((t) => t.harness !== "local/wick"),
        { harness: "local/wick", state: "unavailable", problems: ["includes: not cached"] },
      ]),
    );
    w.change((put) => put("docs/notes.md", "more\n"));
    const r = w.run(diff);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.trust, []);
    const n = r.json.notes.find((x) => x.includes("local/wick"));
    assert.match(n, /unavailable/);
    assert.match(n, /includes: not cached/);
    assert.match(n, /ynh update local\/wick/);
    assert.match(n, /trust accept does not fix/);
  } finally {
    w.done();
  }
});

test("a seat ynh reports changed or unreviewed after the installs gets a trust instruction, even when the diff shows no cause", () => {
  const w = wheelhouse();
  try {
    writeFileSync(
      join(w.dir, "trust.json"),
      JSON.stringify(trustLs({ eno: "changed", dree: "unreviewed", wick: "no-commands" })),
    );
    w.change((put) => put("docs/notes.md", "more\n"));
    const r = w.run(diff);
    assert.equal(r.status, 0, r.stderr);
    assert.deepEqual(r.json.trust, ["ynh trust accept local/dree", "ynh trust accept local/eno"]);
    assert.match(w.log(), /^ynh trust ls --format json$/m);
    assert.doesNotMatch(w.log(), /ynh trust (accept|show)/);
  } finally {
    w.done();
  }
});

test("an unreadable trust listing is a failure, not a note", () => {
  const w = wheelhouse();
  try {
    writeFileSync(join(w.dir, "trust.json"), "not json");
    w.change((put) => put("docs/notes.md", "more\n"));
    const r = w.run(diff);
    assert.equal(r.status, 3, r.stderr);
    assert.equal(r.json.failed, true);
    assert.match(
      r.json.notes.join("\n"),
      /not a JSON array \(raising WL_TRUST_SECS will not help\)/,
    );
  } finally {
    w.done();
  }
});

test("a new seat's plugin.json is not a trust change by itself", () => {
  const w = wheelhouse();
  try {
    w.change((put) =>
      put("harnesses/dree/.agents/harness/plugin.json", manifest("dree", { description: "words" })),
    );
    const r = w.run(diff);
    assert.deepEqual(r.json.trust, []);
  } finally {
    w.done();
  }
});

test("a seat folder that is gone is reported with the canonical uninstall id", () => {
  const w = wheelhouse();
  try {
    w.change(() => rmSync(join(w.wh, "harnesses", "dree"), { recursive: true, force: true }));
    const r = w.run(diff);
    assert.ok(
      r.json.notes.some((n) => /ynh uninstall local\/dree /.test(n)),
      r.json.notes.join("\n"),
    );
  } finally {
    w.done();
  }
});

test("a scripts change needs restarts of every seat, and installs nothing", () => {
  const w = wheelhouse();
  try {
    w.change((put) => put("scripts/wake.sh", "#!/bin/sh\n# v2\n"));
    const r = w.run(diff);
    assert.deepEqual(r.json.install, []);
    assert.deepEqual(r.json.scriptsChanged, ["scripts/wake.sh"]);
    assert.deepEqual(r.json.restart, ["dree", "eno", "hq", "wick"]);
    assert.doesNotMatch(w.log(), /ynh install/);
  } finally {
    w.done();
  }
});

test("docs-only changes need nothing", () => {
  const w = wheelhouse();
  try {
    w.change((put) => {
      put("docs/notes.md", "more\n");
      put("harnesses/dree/.agents/harness/pinned-skills.md", "pins2\n");
    });
    const r = w.run(["HEAD~1..HEAD", "--upstream"]);
    assert.deepEqual(r.json.install, []);
    assert.deepEqual(r.json.restart, []);
    assert.deepEqual(r.json.trust, []);
    assert.deepEqual(r.json.upstream.updates, []);
  } finally {
    w.done();
  }
});

test("a dry run prints the plan and runs nothing", () => {
  const w = wheelhouse();
  try {
    w.change((put) => put("AGENTS.md", "# hq, changed\n"));
    const r = w.run([...diff, "--dry-run"]);
    assert.equal(r.status, 0, r.stderr);
    assert.equal(r.json.dryRun, true);
    assert.equal(r.json.install.length, 4);
    assert.deepEqual(r.json.ran, []);
    assert.doesNotMatch(w.log(), /ynh install/);
    assert.equal(r.json.doctor, "skipped: dry run");
  } finally {
    w.done();
  }
});

test("a failed install is reported, the rest still run, and the exit is 3", () => {
  const w = wheelhouse();
  try {
    w.change((put) => put("AGENTS.md", "# hq, changed\n"));
    const r = w.run(diff, { YNH_FAIL: "harnesses/eno" });
    assert.equal(r.status, 3);
    assert.equal(r.json.failed, true);
    assert.equal(r.json.ran.filter((s) => !s.ok).length, 1);
    assert.match(w.log(), /install harnesses\/wick/);
  } finally {
    w.done();
  }
});

test("a seat that is not installed or not born is reported with the exact command", () => {
  const w = wheelhouse();
  try {
    writeFileSync(
      join(w.dir, "ls.json"),
      JSON.stringify(ynhLs(["hq", "eno", "dree", "wick"].filter((s) => s !== "dree"))),
    );
    const r = w.run(["HEAD..HEAD"], { UNBORN: "wick dree" });
    assert.equal(r.status, 0, r.stderr);
    const by = Object.fromEntries(r.json.seatsNotReady.map((s) => [s.seat, s]));
    assert.equal(by.dree.install, "ynh install harnesses/dree");
    assert.match(by.dree.reminder, /the human's/);
    assert.equal(by.wick.install, null);
    assert.match(by.wick.reminder, /the dispatcher's/);
    assert.equal(by.eno, undefined);
  } finally {
    w.done();
  }
});

test("with no diff it offers ynh update for a stale wheelhouse include, and --update runs it, copies no script and restarts the updated seats", () => {
  const w = wheelhouse();
  try {
    writeFileSync(
      join(w.dir, "ls.json"),
      JSON.stringify(
        ynhLs(
          SEATS.map(([c]) => c),
          "old",
          "new",
        ),
      ),
    );
    // An older Wheelhouse still carries a copy of the plugin's wake.sh: refresh leaves it exactly as it is.
    mkdirSync(join(w.wh, "scripts"), { recursive: true });
    writeFileSync(join(w.wh, "scripts", "wake.sh"), "#!/bin/sh\n# an old copy\n");
    git(w.wh, "add", "-A");
    git(w.wh, "commit", "-qm", "an old copy of wake.sh");

    const offer = w.run(["HEAD..HEAD"]);
    assert.equal(offer.status, 0, offer.stderr);
    assert.deepEqual(offer.json.upstream.updates.map((u) => u.command).sort(), [
      "ynh update local/dree",
      "ynh update local/eno",
      "ynh update local/hq",
      "ynh update local/wick",
    ]);
    assert.deepEqual(Object.keys(offer.json.upstream), ["updates", "pinned"]);
    assert.doesNotMatch(w.log(), /ynh update/);

    const done = w.run(["HEAD..HEAD", "--update"]);
    assert.equal(done.status, 0, done.stderr);
    assert.match(w.log(), /^ynh update local\/hq$/m);
    assert.deepEqual(Object.keys(done.json.upstream), ["updates", "pinned"]);
    assert.equal(
      readFileSync(join(w.wh, "scripts", "wake.sh"), "utf8"),
      "#!/bin/sh\n# an old copy\n",
    );
    assert.equal(existsSync(join(w.wh, "scripts", "memory.sh")), false);
    assert.equal(existsSync(join(w.wh, "scripts", "wheelhouse-lib.sh")), false);
    assert.deepEqual(done.json.restart, ["dree", "eno", "hq", "wick"]);
  } finally {
    w.done();
  }
});

test("a pinned seat is never offered or run ynh update, and is listed as pinned with a bump due; a floating seat beside it still is", () => {
  const w = wheelhouse();
  try {
    const sha = "a".repeat(40);
    const ahead = "b".repeat(40);
    const names = SEATS.map(([c]) => c);
    const ls = ynhLs(names, "old", "new");
    // eno floats and is behind; dree is pinned and upstream is ahead; wick is pinned and current.
    ls.harnesses = ls.harnesses.filter((h) => ["eno", "dree", "wick"].includes(h.name));
    for (const h of ls.harnesses) {
      if (h.name === "dree")
        Object.assign(h.includes[0], { ref_installed: sha, ref_available: ahead, is_pinned: true });
      if (h.name === "wick")
        Object.assign(h.includes[0], { ref_installed: sha, ref_available: sha, is_pinned: true });
    }
    writeFileSync(join(w.dir, "ls.json"), JSON.stringify(ls));
    for (const args of [["HEAD..HEAD"], ["HEAD..HEAD", "--update"]]) {
      const r = w.run(args);
      assert.equal(r.status, 0, r.stderr);
      assert.deepEqual(
        r.json.upstream.updates.map((u) => u.command),
        ["ynh update local/eno"],
      );
      assert.deepEqual(
        r.json.upstream.pinned.sort((a, b) => a.seat.localeCompare(b.seat)),
        [
          { seat: "dree", pinnedAt: sha, available: ahead, bumpDue: true },
          { seat: "wick", pinnedAt: sha, available: sha, bumpDue: false },
        ],
      );
    }
    assert.match(w.log(), /^ynh update local\/eno$/m);
    assert.doesNotMatch(w.log(), /ynh update local\/(dree|wick)/);
  } finally {
    w.done();
  }
});

test("an include ynh could not probe (no ref_available) is not offered an update", () => {
  const w = wheelhouse();
  try {
    const ls = ynhLs(
      SEATS.map(([c]) => c),
      "old",
      "new",
    );
    for (const h of ls.harnesses) delete h.includes[0].ref_available;
    writeFileSync(join(w.dir, "ls.json"), JSON.stringify(ls));
    const r = w.run(["HEAD..HEAD"]);
    assert.deepEqual(r.json.upstream.updates, []);
  } finally {
    w.done();
  }
});

test("an up-to-date include and no diff offers nothing", () => {
  const w = wheelhouse();
  try {
    const r = w.run(["HEAD..HEAD"]);
    assert.deepEqual(r.json.upstream.updates, []);
    assert.deepEqual(r.json.install, []);
  } finally {
    w.done();
  }
});

test("a directory that is not a Wheelhouse is refused", () => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-refresh-none-"));
  try {
    const r = spawnSync("bash", [refreshSh, "--dir", dir], { encoding: "utf8" });
    assert.equal(r.status, 2);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

// --- acceptance: refresh accepts a content change itself, from a clean origin/main only ---

const ACCEPTED = "sha256:old";
const changedSrc = (source, accepted = ACCEPTED) => ({
  source,
  state: "changed",
  digest: "sha256:new",
  ...(accepted ? { accepted_digest: accepted } : {}),
});

// A wheelhouse whose origin/main is HEAD, and a trust listing with sources. `seats` maps a seat to
// {state, sources}; the rest are accepted and unchanged.
function acceptance(seats = {}, { manifests = {}, push = true, commands = [] } = {}) {
  const w = wheelhouse();
  w.change((put) => {
    put("docs/notes.md", "words\n");
    for (const [seat, m] of Object.entries(manifests))
      put(
        seat === "hq"
          ? ".agents/harness/plugin.json"
          : `harnesses/${seat}/.agents/harness/plugin.json`,
        m,
      );
  });
  if (push) git(w.wh, "update-ref", "refs/remotes/origin/main", "HEAD");
  const listing = SEATS.map(([c]) => {
    const { state = "accepted", sources } = seats[c] ?? {};
    return {
      harness: `local/${c}`,
      state,
      source: c === "hq" ? w.wh : join(w.wh, "harnesses", c),
      content: {
        state: sources ? "changed" : "accepted",
        sources: sources ?? [{ source: "harness", state: "accepted", digest: "d" }],
      },
    };
  });
  writeFileSync(join(w.dir, "trust.json"), JSON.stringify(listing));
  writeFileSync(
    join(w.dir, "bin", "ynd"),
    `#!/bin/sh\necho '{"artifacts":{"commands":${JSON.stringify(commands)}}}'\n`,
  );
  chmodSync(join(w.dir, "bin", "ynd"), 0o755);
  return {
    ...w,
    refresh: (args = []) => w.run([...diff, ...args], { YNH_TRUST: join(w.dir, "trust.json") }),
  };
}

const content = { sources: [changedSrc("harness")] };
const local = (name, over = {}) =>
  manifest(name, { includes: [{ git: "../..", path: ".agents" }], ...over });
const pinnedWick = { manifests: { wick: local("wick") } };

test("a seat whose content changed is accepted with install --trust from a clean origin/main, and listed", () => {
  const w = acceptance({ wick: content }, pinnedWick);
  try {
    const r = w.refresh();
    assert.equal(r.status, 0, r.stderr);
    assert.match(w.log(), /^ynh install harnesses\/wick --trust$/m);
    assert.deepEqual(r.json.acceptance.accepted, [
      {
        seat: "wick",
        state: "content changed",
        changed: ["harness"],
        command: "ynh install harnesses/wick --trust",
        ok: true,
      },
    ]);
    assert.deepEqual(r.json.trust, []);
    assert.doesNotMatch(w.log(), /ynh trust (accept|show)/);
  } finally {
    w.done();
  }
});

test("a dry run lists the acceptance and runs nothing", () => {
  const w = acceptance({ wick: content }, pinnedWick);
  try {
    const r = w.refresh(["--dry-run"]);
    assert.equal(r.json.acceptance.accepted[0].ok, null);
    assert.doesNotMatch(w.log(), /--trust/);
  } finally {
    w.done();
  }
});

test("nothing is accepted from a checkout that is dirty, not on origin/main, or has no origin/main", () => {
  for (const [name, opts, spoil] of [
    ["dirty", {}, (w) => write(w.wh, "harnesses/wick/extra.md", "x\n")],
    ["ahead", {}, (w) => w.change((put) => put("docs/more.md", "x\n"))],
    ["no origin", { push: false }, () => {}],
  ]) {
    const w = acceptance({ wick: content }, { ...pinnedWick, ...opts });
    try {
      spoil(w);
      const r = w.refresh();
      assert.equal(r.status, 0, r.stderr);
      assert.doesNotMatch(w.log(), /--trust/, name);
      assert.deepEqual(r.json.trust, ["ynh trust accept local/wick"], name);
      assert.equal(r.json.acceptance.held[0].state, "content changed", name);
      assert.match(r.json.acceptance.held[0].why, /origin\/main|uncommitted/, name);
    } finally {
      w.done();
    }
  }
});

test("new powers, a new include source, a floating include and slash commands each wait for a person", () => {
  const floating = manifest("wick");
  for (const [name, seats, opts, why] of [
    ["powers", { wick: { state: "changed", ...content } }, {}, /commands, hooks/],
    ["unreviewed", { wick: { state: "unreviewed" } }, {}, /never accepted/],
    [
      "new source",
      { wick: { sources: [changedSrc("include x/y (skills/a)", null)] } },
      {},
      /new include source: include x\/y/,
    ],
    ["floating", { wick: content }, { manifests: { wick: floating } }, /not pinned/],
    ["commands", { wick: content }, { commands: [{ name: "c" }] }, /slash commands/],
  ]) {
    const w = acceptance(seats, { ...pinnedWick, ...opts });
    try {
      const r = w.refresh();
      assert.equal(r.status, 0, r.stderr);
      assert.doesNotMatch(w.log(), /--trust/, name);
      assert.deepEqual(r.json.trust, ["ynh trust accept local/wick"], name);
      assert.match(r.json.acceptance.held[0].why, why, name);
    } finally {
      w.done();
    }
  }
});

test("an include that is not from the checkout or a fixed commit waits for a person", () => {
  const self = { git: "../..", path: ".agents" };
  const wick = (over) => manifest("wick", { includes: [self], ...over });
  const inc = (i) => wick({ includes: [self, i] });
  for (const [name, m, setup, why] of [
    ["local outside", (out) => inc({ local: out }), () => {}, /outside the checkout/],
    [
      "local in a profile",
      (out) => wick({ profiles: { p: { includes: [{ local: out }] } } }),
      () => {},
      /outside the checkout/,
    ],
    [
      "relative above the checkout",
      () => inc({ git: "../../.." }),
      () => {},
      /outside the checkout/,
    ],
    [
      "local inside an included folder",
      () => inc({ local: "lib" }),
      (w, out) =>
        w.change((put) =>
          put("harnesses/wick/lib/.agents/harness/plugin.json", {
            name: "lib",
            includes: [{ local: out }],
          }),
        ),
      /outside the checkout/,
    ],
    [
      "symlink out",
      () => wick(),
      (w, out) =>
        w.change(() => {
          mkdirSync(join(w.wh, "harnesses/wick/skills"), { recursive: true });
          symlinkSync(out, join(w.wh, "harnesses/wick/skills/x"));
        }),
      /symlink leads outside/,
    ],
    [
      "ignored folder",
      () => wick({ includes: [{ git: "../..", path: "vendor" }] }),
      (w) => {
        w.change((put) => put(".gitignore", "vendor/\n"));
        write(w.wh, "vendor/a.md", "x\n");
      },
      /git ignores/,
    ],
    ["own ref", () => inc({ git: "../..", ref: "a-branch" }), () => {}, /not pinned/],
  ]) {
    const out = mkdtempSync(join(tmpdir(), "outside-"));
    const w = acceptance({ wick: content }, { manifests: { wick: m(out) }, push: false });
    try {
      setup(w, out);
      git(w.wh, "update-ref", "refs/remotes/origin/main", "HEAD");
      const r = w.refresh();
      assert.equal(r.status, 0, r.stderr);
      assert.doesNotMatch(w.log(), /--trust/, name);
      assert.match(r.json.acceptance.held[0].why, why, name);
    } finally {
      w.done();
      rmSync(out, { recursive: true, force: true });
    }
  }
});

test("a local include inside the checkout is accepted", () => {
  const w = acceptance(
    { wick: content },
    { manifests: { wick: manifest("wick", { includes: [{ local: "lib" }] }) }, push: false },
  );
  try {
    w.change((put) => put("harnesses/wick/lib/a.md", "x\n"));
    git(w.wh, "update-ref", "refs/remotes/origin/main", "HEAD");
    const r = w.refresh();
    assert.equal(r.json.acceptance.accepted.length, 1, JSON.stringify(r.json.acceptance));
  } finally {
    w.done();
  }
});

test("a changed pick list is not a new include source", () => {
  const w = acceptance(
    {
      wick: {
        sources: [
          changedSrc("include x/y (skills/a, skills/b)", null),
          { source: "include x/y (skills/a)", state: "changed", digest: "", accepted_digest: "o" },
        ],
      },
    },
    { manifests: { wick: local("wick") } },
  );
  try {
    const r = w.refresh();
    assert.equal(r.json.acceptance.accepted.length, 1, JSON.stringify(r.json.acceptance));
  } finally {
    w.done();
  }
});

test("a delegating seat waits while any seat needs a person, and is accepted once none does", () => {
  const manifests = {
    wick: local("wick"),
    hq: manifest("hq", { includes: [], delegates_to: [{ git: ".", path: "harnesses/eno" }] }),
  };
  for (const [eno, ok] of [
    [{ state: "changed" }, false],
    [{}, true],
  ]) {
    const w = acceptance({ hq: content, eno }, { manifests });
    try {
      const r = w.refresh();
      assert.equal(/^ynh install \. --trust$/m.test(w.log()), ok, w.log());
      if (!ok) assert.match(r.json.acceptance.held.find((h) => h.seat === "hq").why, /delegates/);
    } finally {
      w.done();
    }
  }
});

test("a delegate entry that leads outside the checkout waits for a person", () => {
  const delegates_to = [{ git: "../..", path: "harnesses/eno" }];
  const manifests = { hq: manifest("hq", { includes: [], delegates_to }) };
  const w = acceptance({ hq: content }, { manifests });
  try {
    const r = w.refresh();
    assert.doesNotMatch(w.log(), /--trust/);
    assert.match(r.json.acceptance.held[0].why, /delegates outside/);
  } finally {
    w.done();
  }
});

test('wheelhouse.json "refresh_accept": "all" accepts new powers, still only from a clean origin/main', () => {
  for (const push of [true, false]) {
    const w = acceptance({ wick: { state: "changed", ...content } }, { push: false });
    try {
      w.change((put) => put("wheelhouse.json", { refresh_accept: "all" }));
      if (push) git(w.wh, "update-ref", "refs/remotes/origin/main", "HEAD");
      const r = w.refresh();
      assert.equal(r.json.acceptance.mode, "all");
      assert.equal(/install harnesses\/wick --trust/.test(w.log()), push, w.log());
    } finally {
      w.done();
    }
  }
});
