// The doctor fails on a ynm server or hook that the vendor itself is set up with for a Wheelhouse's folder
// (ynm-client-checks.sh, assistants #634), and each fix it prints mends it. The planted files are what plain
// `ynm init` (0.8.1) and `claude mcp add` write; `claude` is a stub that removes what the real one would.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = join(
  dirname(fileURLToPath(import.meta.url)),
  "../skills/doctor/scripts/ynm-client-checks.sh",
);
const SERVER = "ynm vendor server";
const HOOKS = "ynm vendor hooks";
const server = { type: "stdio", command: "ynm", args: ["serve"], env: {} };
const group = (command) => ({ hooks: [{ type: "command", command }] });
// What plain `ynm init` writes to .claude/settings.local.json.
const ynmHooks = {
  SessionStart: [group("ynm hook session-start")],
  UserPromptSubmit: [group("ynm hook prompt")],
  Stop: [group("ynm hook stop")],
};

function world(run) {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "wheelhouse-ynm-client-")));
  const home = join(root, "home");
  const wh = join(root, "a wheelhouse");
  const write = (path, value) => {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, typeof value === "string" ? value : JSON.stringify(value));
  };
  const read = (path) => JSON.parse(readFileSync(path, "utf8"));
  write(join(wh, ".agents/harness/plugin.json"), { name: "hq" });
  write(
    join(root, "bin/claude"),
    `#!/usr/bin/env node
const fs = require("node:fs");
const scope = process.argv[process.argv.indexOf("--scope") + 1];
const file = scope === "project" ? ".mcp.json" : process.env.HOME + "/.claude.json";
const json = JSON.parse(fs.readFileSync(file, "utf8"));
delete (scope === "local" ? json.projects[process.cwd()] : json).mcpServers.ynm;
fs.writeFileSync(file, JSON.stringify(json));
`,
  );
  chmodSync(join(root, "bin/claude"), 0o755);
  const env = { PATH: `${join(root, "bin")}:${process.env.PATH}`, HOME: home };
  const check = (dir = wh) => {
    const out = spawnSync("bash", [script, "--dir", dir], { encoding: "utf8", env });
    assert.equal(out.status, 0, out.stderr);
    const checks = JSON.parse(out.stdout);
    return Object.fromEntries(checks.map((c) => [c.name, c]));
  };
  // Run what the doctor prints, exactly as it is.
  const mend = (c, shell = "bash") => {
    const out = spawnSync(shell, ["-ec", c.fix], { encoding: "utf8", env, cwd: root });
    assert.equal(out.status, 0, `${shell}: ${c.fix}\n${out.stderr}`);
  };
  try {
    run({ root, home, wh, write, read, check, mend, env });
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

test("a Wheelhouse with no ynm set up beside its harnesses passes", () => {
  world(({ home, wh, write, check }) => {
    assert.equal(check()[SERVER].ok, true);
    // Another folder's server, other servers, and hooks that only mention ynm.
    write(join(home, ".claude.json"), {
      mcpServers: { other: server },
      projects: { "/elsewhere": { mcpServers: { ynm: server } }, [wh]: { mcpServers: {} } },
    });
    write(join(wh, ".claude/settings.json"), {
      hooks: { Stop: [group("ynm sync --quiet"), group("echo ynm hooks")] },
    });
    const c = check();
    assert.equal(c[SERVER].ok, true);
    assert.equal(c[HOOKS].ok, true);
  });
});

test("a server in Claude Code's local scope is an error, and its fix removes it", () => {
  world(({ home, wh, write, read, check, mend }) => {
    const file = join(home, ".claude.json");
    write(file, { projects: { [wh]: { mcpServers: { ynm: server } } } });
    const c = check()[SERVER];
    assert.equal(c.level, "error");
    assert.match(c.detail, /local scope/);
    assert.match(c.fix, /claude mcp remove --scope local ynm/);
    mend(c);
    assert.deepEqual(read(file).projects[wh].mcpServers, {});
    assert.equal(check()[SERVER].ok, true);
  });
});

test("a local server is found from a worktree and from a folder inside the repository", () => {
  world(({ root, home, wh, write, check, env }) => {
    const git = (...args) =>
      spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.invalid", ...args], {
        cwd: wh,
        env,
      });
    git("init", "-q");
    git("add", "-A");
    git("commit", "-qm", "init");
    git("worktree", "add", "-q", join(root, "wt"), "-b", "x");
    mkdirSync(join(wh, "sub"));
    write(join(home, ".claude.json"), { projects: { [wh]: { mcpServers: { ynm: server } } } });
    for (const dir of [join(root, "wt"), join(wh, "sub")]) {
      assert.equal(check(dir)[SERVER].ok, false, dir);
    }
  });
});

test("a user-scope server is an error unless every harness isolates its servers", () => {
  world(({ home, wh, write, check, mend }) => {
    write(join(home, ".claude.json"), { mcpServers: { ynm: server } });
    const c = check()[SERVER];
    assert.equal(c.level, "error");
    assert.match(c.fix, /claude mcp remove --scope user ynm/);
    const desk = join(wh, ".agents/harness/plugin.json");
    const seat = join(wh, "harnesses/wick/.agents/harness/plugin.json");
    write(desk, { name: "hq", mcp_isolation: true });
    write(seat, { name: "wick", mcp_isolation: true });
    assert.equal(check()[SERVER].ok, true);
    write(seat, { name: "wick", mcp_isolation: true, profiles: { p: { mcp_isolation: false } } });
    assert.equal(check()[SERVER].ok, false);
    write(seat, { name: "wick" });
    mend(check()[SERVER]);
    assert.equal(check()[SERVER].ok, true);
  });
});

test("a project-scope server, OpenCode's and Pi's extension are errors, and the fixes remove them", () => {
  world(({ wh, write, read, check, mend }) => {
    write(join(wh, ".mcp.json"), { mcpServers: { ynm: server, other: server } });
    write(join(wh, "opencode.json"), { mcp: { ynm: { type: "local" }, other: {} }, model: "m" });
    write(join(wh, ".pi/extensions/ynm.ts"), "// Generated by ynm (`make gen`); do not edit.\n");
    const c = check()[SERVER];
    assert.equal(c.level, "error");
    for (const what of [/project scope/, /OpenCode/, /Pi, ynm's extension/]) {
      assert.match(c.detail, what);
    }
    mend(c);
    assert.deepEqual(Object.keys(read(join(wh, ".mcp.json")).mcpServers), ["other"]);
    assert.deepEqual(read(join(wh, "opencode.json")), { mcp: { other: {} }, model: "m" });
    assert.equal(existsSync(join(wh, ".pi/extensions/ynm.ts")), false);
    assert.equal(check()[SERVER].ok, true);
  });
});

test("a ynm hook in either settings file is an error, and the fix removes only ynm's", () => {
  world(({ wh, write, read, check, mend }) => {
    const local = join(wh, ".claude/settings.local.json");
    const team = join(wh, ".claude/settings.json");
    write(local, { hooks: ynmHooks, permissions: { allow: ["Bash(ls)"] } });
    write(team, {
      hooks: {
        Stop: [{ hooks: [...group("echo keep").hooks, ...group("/opt/bin/ynm hook stop").hooks] }],
        PreToolUse: [{ matcher: "Bash", ...group("echo other") }],
        SessionStart: [group("bash -c 'ynm hook session-start --namespace x'")],
      },
    });
    const c = check()[HOOKS];
    assert.equal(c.level, "error");
    assert.match(c.detail, /settings\.json \(Stop, SessionStart\)/);
    assert.match(c.detail, /settings\.local\.json \(SessionStart, UserPromptSubmit, Stop\)/);
    mend(c);
    assert.deepEqual(read(local), { hooks: {}, permissions: { allow: ["Bash(ls)"] } });
    assert.deepEqual(read(team).hooks, {
      Stop: [group("echo keep")],
      PreToolUse: [{ matcher: "Bash", ...group("echo other") }],
    });
    assert.equal(check()[HOOKS].ok, true);
  });
});

// A person pastes the fix into their own shell, zsh by default on macOS; not every machine has it.
const shells = ["bash", "zsh"].filter((sh) => !spawnSync(sh, ["-c", ":"]).error);

test("the hook fix is only the command and runs as printed; where to run it is in the detail", () => {
  for (const shell of shells) {
    world(({ wh, write, check, mend }) => {
      write(join(wh, ".claude/settings.json"), { hooks: ynmHooks });
      write(join(wh, ".claude/settings.local.json"), { hooks: ynmHooks });
      const c = check()[HOOKS];
      assert.match(c.detail, /in your own terminal/);
      assert.doesNotMatch(c.fix, /own terminal/);
      mend(c, shell);
      assert.equal(check()[HOOKS].ok, true);
    });
  }
});

test("a settings file jq cannot read that runs a ynm hook is an error", () => {
  world(({ wh, write, check }) => {
    write(join(wh, ".claude/settings.local.json"), '{ "hooks": // ynm hook stop');
    const c = check()[HOOKS];
    assert.equal(c.level, "error");
    assert.match(c.detail, /cannot read/);
  });
});
