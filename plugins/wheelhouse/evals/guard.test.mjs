// hooks/guard.sh: the guard dispatcher and its shared-checkout guard. Each refused command is refused (exit 2, a
// message saying what to do), each allowed one runs (exit 0), log mode runs the call and writes one line, and a call
// no guard has an opinion on is never blocked, with or without wheelhouse.json. Real git repositories in a temp folder.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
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

const here = dirname(fileURLToPath(import.meta.url));
const guard = join(here, "..", "hooks", "guard.sh");

const run = (cwd, args) => {
  const r = spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", ...args], {
    cwd,
    encoding: "utf8",
    env: { ...process.env, GIT_CONFIG_GLOBAL: "/dev/null" },
  });
  assert.equal(r.status, 0, r.stderr);
};

// A folder with a Wheelhouse "ynw" (its wheelhouse.json lists ../shared) and a git checkout "shared" beside it.
function world({ conf = { shared_checkouts: ["../shared"] } } = {}) {
  const base = realpathSync(mkdtempSync(join(tmpdir(), "wheelhouse-guard-")));
  const wh = join(base, "ynw");
  const shared = join(base, "shared");
  const scratch = join(base, "scratch");
  for (const d of [wh, shared, scratch]) mkdirSync(d);
  if (conf !== null)
    writeFileSync(
      join(wh, "wheelhouse.json"),
      typeof conf === "string" ? conf : JSON.stringify(conf),
    );
  run(shared, ["init", "-q", "-b", "develop"]);
  writeFileSync(join(shared, "a.txt"), "a\n");
  run(shared, ["add", "a.txt"]);
  run(shared, ["commit", "-q", "-m", "first"]);
  return { base, wh, shared, scratch };
}

// Run the hook on one tool call. The session's directory defaults to the scratchpad.
function hook(w, call, { cwd, env = {}, shell = "bash" } = {}) {
  const payload = { hook_event_name: "PreToolUse", cwd: cwd ?? w.scratch, ...call };
  const r = spawnSync(shell, [guard], {
    input: JSON.stringify(payload),
    encoding: "utf8",
    env: { ...process.env, WHEELHOUSE_ROOT: w.wh, YNH_LABELS: "seat:gahan", ...env },
  });
  return { code: r.status, err: r.stderr };
}
const bash = (command) => ({ tool_name: "Bash", tool_input: { command } });

test("refuses what changes a shared checkout, and says what to do instead", () => {
  const w = world();
  const refused = [
    `git -C ${w.shared} checkout develop`,
    `git -C ${w.shared} switch -c x`,
    `git -C ${w.shared} commit -m x`,
    `git -C ${w.shared} reset --hard`,
    `cd ${w.shared} && git commit -m x`,
    `cd ${w.shared} && git stash`,
    `git -C ${w.shared} worktree prune`,
    `git -C ${w.shared} worktree move a b`,
    `git -C ${w.shared} worktree lock a`,
    `git -C ${w.shared} worktree repair`,
    `git -C ${w.shared} worktree remove --force ${w.scratch}/wt`,
    `git -C ${w.shared} worktree add ${w.scratch}/wt -b elsewhere/x origin/develop`,
    `git -C ${w.shared} worktree add ${w.shared}/inside`,
    `git -C ${w.shared} branch other/x`,
    `git stash`,
    `FOO=1 git -C ${w.shared} commit -m x`,
  ];
  for (const c of refused) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /shared-checkout/);
  }
  assert.match(hook(w, bash(`git -C ${w.shared} commit -m x`)).err, /worktree/);
  assert.match(hook(w, bash("git stash")).err, /throwaway branch/);
});

test("allows reading a shared checkout and worktree add or remove in the scratchpad", () => {
  const w = world();
  const allowed = [
    `git -C ${w.shared} show HEAD`,
    `git -C ${w.shared} diff`,
    `git -C ${w.shared} log --oneline`,
    `cd ${w.shared} && git status`,
    `git -C ${w.shared} worktree add ${w.scratch}/wt -b gahan/x origin/develop`,
    `git -C ${w.shared} worktree remove ${w.scratch}/wt`,
    `git -C ${w.shared} worktree list`,
    `git -C ${w.shared} branch gahan/x`,
    `cd ${w.scratch} && git -C ${w.scratch} commit -m x`,
    "ls -l",
  ];
  for (const c of allowed) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

test("a worktree of the shared repository is guarded for prune and force-remove, but free to commit in", () => {
  const w = world();
  const wt = join(w.scratch, "wt");
  run(w.shared, ["worktree", "add", "-q", "-b", "gahan/t", wt]);
  assert.equal(hook(w, bash(`git -C ${wt} commit -m x`)).code, 0);
  assert.equal(hook(w, bash(`git -C ${wt} worktree prune`)).code, 2);
  assert.equal(hook(w, bash(`cd ${wt} && git worktree remove --force x`)).code, 2);
  assert.equal(hook(w, bash(`git -C ${wt} worktree remove x`)).code, 0);
});

test("Edit and Write into a shared checkout are refused; the scratchpad's are not", () => {
  const w = world();
  for (const tool_name of ["Edit", "Write"]) {
    assert.equal(
      hook(w, { tool_name, tool_input: { file_path: join(w.shared, "a.txt") } }).code,
      2,
    );
    assert.equal(
      hook(w, { tool_name, tool_input: { file_path: join(w.shared, "new", "b.txt") } }).code,
      2,
    );
    assert.equal(
      hook(w, { tool_name, tool_input: { file_path: join(w.scratch, "a.txt") } }).code,
      0,
    );
  }
});

test("log mode lets the call run and writes exactly one line the guard-log sensor reads", () => {
  const w = world({ conf: { shared_checkouts: ["../shared"], guards: { mode: "log" } } });
  const r = hook(w, bash(`git -C ${w.shared} commit -m x\ngit -C ${w.scratch} status`));
  assert.equal(r.code, 0);
  assert.match(r.err, /log mode/);
  const lines = readFileSync(join(w.wh, ".wheelhouse", "guard.log"), "utf8")
    .trimEnd()
    .split("\n");
  assert.equal(lines.length, 1);
  assert.match(
    lines[0],
    /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ gahan shared-checkout git -C \S+ commit -m x \| rule: git commit in a shared checkout/,
  );
  assert.equal(hook(w, bash("ls")).code, 0);
  const after = readFileSync(join(w.wh, ".wheelhouse", "guard.log"), "utf8")
    .trimEnd()
    .split("\n");
  assert.equal(after.length, 2);
  assert.match(after[1], /^\S+ gahan inward ls$/);
});

test("an override puts one guard in log mode while the rest block", () => {
  const w = world({
    conf: { shared_checkouts: ["../shared"], guards: { overrides: { "shared-checkout": "log" } } },
  });
  assert.equal(hook(w, bash(`git -C ${w.shared} commit -m x`)).code, 0);
});

test("no guard has an opinion on a command: never blocked, with or without wheelhouse.json", () => {
  for (const conf of [null, "not json {", { guards: { mode: "nonsense" } }, {}]) {
    const w = world({ conf });
    for (const c of [
      "ls",
      "git status",
      "git commit -m x",
      `git -C ${w.scratch} log`,
      "echo git stash",
    ]) {
      assert.equal(hook(w, bash(c)).code, 0, `${JSON.stringify(conf)}: ${c}`);
    }
    for (const call of [
      { tool_name: "Read", tool_input: { file_path: join(w.shared, "a.txt") } },
      { tool_name: "mcp__github__get_pull_request", tool_input: {} },
    ]) {
      assert.equal(hook(w, call).code, 0);
    }
  }
});

test("a missing or unreadable wheelhouse.json blocks what a guard objects to", () => {
  for (const conf of [null, "not json {", { guards: { mode: "nonsense" } }]) {
    const w = world({ conf });
    assert.equal(hook(w, bash("git stash")).code, 2, JSON.stringify(conf));
  }
});

test("with no seat known, the prefix rule is skipped but the rest still blocks", () => {
  const w = world();
  assert.equal(
    hook(w, bash(`git -C ${w.shared} branch other/x`), { env: { YNH_LABELS: "" } }).code,
    0,
  );
  assert.equal(hook(w, bash("git stash"), { env: { YNH_LABELS: "" } }).code, 2);
});

test("the root comes from ynh info of the seat when WHEELHOUSE_ROOT is not set", () => {
  const w = world();
  const bin = join(w.base, "bin");
  mkdirSync(bin);
  mkdirSync(join(w.wh, "harnesses", "gahan"), { recursive: true });
  writeFileSync(
    join(bin, "ynh"),
    `#!/bin/sh\necho '{"harness":{"path":"${w.wh}/harnesses/gahan"}}'\n`,
  );
  chmodSync(join(bin, "ynh"), 0o755);
  const r = hook(w, bash(`git -C ${w.shared} commit -m x`), {
    env: { WHEELHOUSE_ROOT: "", PATH: `${bin}:${process.env.PATH}` },
  });
  assert.equal(r.code, 2, r.err);
});

test("quoted text is never read as a command, but a command after a quote still is", () => {
  const w = world();
  const allowed = [
    'bd comment ynw-1 "workers never run (git stash) here" --actor gahan',
    `cd ${w.shared} && echo "a; git checkout main"`,
    `echo 'x | git -C ${w.shared} commit -m y'`,
    `git -C ${w.scratch} commit -m "fix (git stash) and git checkout; docs"`,
  ];
  for (const c of allowed) assert.equal(hook(w, bash(c)).code, 0, c);
  const refused = [
    `echo "ok" && git -C ${w.shared} commit -m "x (y)"`,
    `echo 'a'; git stash`,
    `cd ${w.shared} && echo "a b" ; git checkout main`,
  ];
  for (const c of refused) assert.equal(hook(w, bash(c)).code, 2, c);
});

test("a backslash inside double quotes escapes the next character; inside single quotes it is literal", () => {
  const w = world();
  const allowed = [
    `cd ${w.shared} && echo "a \\"; git checkout main"`,
    `cd ${w.shared} && bd comment x "the rule: \\"never\\"; git stash is refused" --actor gahan`,
  ];
  for (const c of allowed) assert.equal(hook(w, bash(c)).code, 0, c);
  const refused = [
    `cd ${w.shared} && echo "a\\\\"; git checkout main`, // an escaped backslash, then the quote closes
    `cd ${w.shared} && echo 'a\\'; git checkout main`, // single quotes keep the backslash literal
  ];
  for (const c of refused) assert.equal(hook(w, bash(c)).code, 2, c);
});

test("a fetch refspec that creates a local branch without the seat's prefix is refused in a shared repository", () => {
  const w = world();
  const refused = [
    `git -C ${w.shared} fetch origin pull/1/head:other/x`,
    `git -C ${w.shared} fetch origin +pull/1/head:other/x`,
    `git -C ${w.shared} fetch origin pull/1/head:refs/heads/other/x`,
    `cd ${w.shared} && git fetch origin pull/1/head:x`,
  ];
  for (const c of refused) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /gahan\/other\/x|gahan\/x/);
  }
  const allowed = [
    `git -C ${w.shared} fetch origin pull/1/head:gahan/pr-1`,
    `git -C ${w.shared} fetch origin develop`,
    `git -C ${w.shared} fetch origin develop:refs/remotes/origin/develop`,
    `git -C ${w.shared} fetch --all`,
    `git -C ${w.shared} fetch git@github.com:eyelock/x.git develop`,
    `git -C ${w.scratch} fetch origin pull/1/head:other/x`,
  ];
  for (const c of allowed) assert.equal(hook(w, bash(c)).code, 0, c);
});

test("pull, merge, rebase, cherry-pick, revert, am, restore and clean are refused in a shared checkout only", () => {
  const w = world();
  for (const sub of [
    "pull",
    "merge x",
    "rebase x",
    "cherry-pick x",
    "revert x",
    "am x",
    "restore a.txt",
    "clean -fd",
  ]) {
    assert.equal(hook(w, bash(`git -C ${w.shared} ${sub}`)).code, 2, sub);
    assert.equal(hook(w, bash(`git -C ${w.scratch} ${sub}`)).code, 0, `${sub} in the scratchpad`);
  }
  assert.equal(hook(w, bash(`git -C ${w.shared} merge-base a b`)).code, 0);
});

test("the guard message names no person", () => {
  const w = world();
  const r = hook(w, bash(`git -C ${w.shared} commit -m x`));
  assert.equal(r.code, 2);
  assert.match(r.err, /the humans and the other seats/);
  assert.doesNotMatch(r.err, /David/);
});

test("the desk's root is found when its harness is the Wheelhouse root, and a seat's when it is harnesses/<seat>", () => {
  for (const sub of ["", "harnesses/gahan"]) {
    const w = world();
    const bin = join(w.base, "bin");
    mkdirSync(bin);
    const hp = join(w.wh, sub);
    mkdirSync(hp, { recursive: true });
    writeFileSync(join(bin, "ynh"), `#!/bin/sh\necho '{"harness":{"path":"${hp}"}}'\n`);
    chmodSync(join(bin, "ynh"), 0o755);
    const r = hook(w, bash(`git -C ${w.shared} commit -m x`), {
      env: { WHEELHOUSE_ROOT: "", PATH: `${bin}:${process.env.PATH}` },
    });
    assert.equal(r.code, 2, `harness at ${sub || "the root"}: ${r.err}`);
  }
});

test("a payload that is not JSON never blocks", () => {
  const r = spawnSync("bash", [guard], { input: "{{", encoding: "utf8" });
  assert.equal(r.status, 0);
});

test("--help prints usage and exits 0", () => {
  assert.equal(spawnSync("bash", [guard, "--help"], { encoding: "utf8" }).status, 0);
});

// The outward guard (assistants #309): a seat never merges, releases, tags or publishes.
const outwardWorld = () =>
  world({ conf: { shared_checkouts: ["../shared"], protected_branches: ["main", "develop"] } });

test("outward: refuses a merge, a release, a tag push, a protected-branch push and a publish", () => {
  const w = outwardWorld();
  const refused = [
    "gh pr merge 12",
    "gh pr merge 12 --squash --delete-branch",
    "gh -R eyelock/ynw pr merge 12",
    "gh release create v1.0.0",
    "git push --tags",
    "git push origin --follow-tags",
    "git push origin v1.2.3 --tag",
    "git push origin tag v1.2.3",
    "git push origin refs/tags/v1.2.3",
    "git push origin HEAD:refs/tags/v1",
    "git push origin main",
    "git push origin +develop",
    "git push origin HEAD:main",
    "git push origin gahan/x:refs/heads/develop",
    "git push origin --delete main",
    "git push origin :main",
    "git push --all",
    "git push --mirror origin",
    "git -C /tmp/x push origin main",
    "FOO=1 git push origin main",
    "npm publish",
    "pnpm publish --access public",
    "yarn npm publish",
    "cargo publish",
    "uv publish",
    "poetry publish",
    "twine upload dist/*",
    "gem push x.gem",
    "ls && gh pr merge 3",
  ];
  for (const c of refused) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, c);
    assert.match(r.err, /guard outward refused/, c);
  }
  assert.match(hook(w, bash("gh pr merge 1")).err, /draft pull request.*inbox/);
});

test("outward: allows a seat's own branch, reads and mentions in a quoted sentence", () => {
  const w = outwardWorld();
  for (const c of [
    "git push origin gahan/x",
    "git push -u origin gahan/x",
    "git push --force-with-lease origin gahan/x:gahan/x",
    "git push origin HEAD:gahan/x",
    "git push",
    "gh pr view 1 --comments",
    "gh pr view 12",
    "gh release list",
    "git tag v1",
    "git tag -l",
    "npm install",
    "npm run publish-docs",
    "cargo build",
    "gem install x",
    'echo "gh pr merge 1"',
    "echo git push origin main",
  ]) {
    assert.equal(hook(w, bash(c)).code, 0, c);
  }
});

test("outward: a bare git push from a protected branch is refused, from the seat's own branch it runs", () => {
  const w = outwardWorld();
  run(w.shared, ["checkout", "-q", "-b", "develop-x"]);
  assert.equal(hook(w, bash("git push"), { cwd: w.shared }).code, 0);
  run(w.shared, ["checkout", "-q", "develop"]);
  assert.equal(hook(w, bash("git push"), { cwd: w.shared }).code, 2);
  assert.equal(hook(w, bash(`git -C ${w.shared} push`)).code, 2);
  const none = world({ conf: {} });
  assert.equal(hook(none, bash("git push"), { cwd: none.shared }).code, 0);
});

// assistants #575: a seat's push from its own worktree was recorded as a push from the Wheelhouse's main.
test("outward: a push is judged on the branch where it runs, after a cd", () => {
  const w = outwardWorld();
  const wt = join(w.scratch, "wt");
  run(w.shared, ["worktree", "add", "-q", "-b", "gahan/x", wt]);
  const at = { cwd: w.shared }; // the session sits on develop, a protected branch
  for (const c of [
    `cd ${wt} && git push`,
    `cd ${wt} && git push 2>&1`,
    `cd ${wt} && git push --force-with-lease 2>&1 | tail -5`,
    `cd ${wt} 2>/dev/null && git push origin HEAD`,
  ])
    assert.equal(hook(w, bash(c), at).code, 0, c);
  for (const c of [`cd ${w.shared} && git push`, `cd ${w.shared}; git push origin HEAD 2>&1`])
    assert.equal(hook(w, bash(c), { cwd: wt }).code, 2, c);
  // A cd inside ( ) ends with it; one inside it still counts there.
  assert.equal(hook(w, bash(`(cd ${wt} && git push)`), at).code, 0);
  assert.equal(hook(w, bash(`(cd ${wt} && true); git push`), at).code, 2);
  assert.equal(hook(w, bash(`(cd ${wt} && (true) && git push)`), at).code, 0);
  // The objection after an earlier one is still judged in the directory the cd reached.
  const r = hook(w, bash(`cd ${wt} && gh pr merge 1; git push`), at);
  assert.equal(r.err.match(/guard outward refused/g)?.length, 1, r.err);
});

test("outward: a cd's options, a bare cd and cd - are followed", () => {
  const w = outwardWorld();
  const wt = join(w.scratch, "wt");
  run(w.shared, ["worktree", "add", "-q", "-b", "gahan/x", wt]);
  const at = { cwd: w.shared }; // the session sits on develop, a protected branch
  for (const c of [
    `cd -- ${w.shared} && git push`,
    `cd -P ${w.shared} && git push`,
    `cd -L -- ${w.shared} && git push`,
    "cd - && git push",
    `cd ${w.shared} && cd ${wt} && cd - && git push`,
    `cd ${w.shared} && (cd ${wt} && true) && cd ${wt} && cd - && git push`,
  ])
    assert.equal(hook(w, bash(c), at).code, 2, c);
  for (const c of [
    `cd -- ${wt} && git push`,
    `cd -P ${wt} && git push`,
    `cd ${wt} && cd ${w.shared} && cd - && git push`,
  ])
    assert.equal(hook(w, bash(c), at).code, 0, c);
  // A bare cd goes home, here the checkout on develop.
  const home = { cwd: wt, env: { HOME: w.shared, GIT_CONFIG_GLOBAL: "/dev/null" } };
  for (const c of ["cd && git push", "cd -- && git push"])
    assert.equal(hook(w, bash(c), home).code, 2, c);
  // The stated limit: a directory that is not there has no branch to judge.
  assert.equal(hook(w, bash(`cd ${join(w.base, "missing")}; git push`), at).code, 0);
});

test("shared-checkout: branch and fetch with no argument run, under the system bash too", () => {
  const w = world();
  for (const shell of ["bash", ...(existsSync("/bin/bash") ? ["/bin/bash"] : [])])
    for (const sub of ["branch", "branch 2>&1", "fetch", "fetch 2>&1"]) {
      const r = hook(w, bash(`git -C ${w.shared} ${sub}`), { shell });
      assert.equal(r.code, 0, `${shell}: ${sub}: ${r.err}`);
    }
});

test("outward: a redirection is not an argument, and does not cut the command", () => {
  const w = outwardWorld();
  for (const c of [
    "git push 2>&1",
    "git push origin 2>&1",
    "git push >/dev/null 2>&1",
    "git push > push.log",
    "git push &>push.log",
    "git push >&2",
    "git push >|push.log",
    "git push 2>&1 origin develop",
    "git push origin develop>push.log",
    "git push 2>&1 --tags",
    "2>&1 git push",
  ])
    assert.equal(hook(w, bash(c), { cwd: w.shared }).code, 2, c);
  for (const c of [
    "git push origin gahan/x 2>&1",
    "git push -u origin gahan/x > develop",
    "git push origin gahan/x 2> develop",
    "git push origin gahan/x >/dev/null 2>&1 &",
  ])
    assert.equal(hook(w, bash(c), { cwd: w.shared }).code, 0, c);
  // A & that is not part of a redirection still ends the command.
  for (const c of ["echo a\\>& git push", "echo 'a>'& git push", "true & git push"])
    assert.equal(hook(w, bash(c), { cwd: w.shared }).code, 2, c);
  // The shared-checkout guard reads the same words.
  for (const c of [`git -C ${w.shared} branch 2>&1`, `git -C ${w.shared} branch -v >/dev/null`])
    assert.equal(hook(w, bash(c)).code, 0, c);
});

test("outward: the GitHub MCP tools, with or without a plugin prefix", () => {
  const w = outwardWorld();
  for (const t of [
    "mcp__github__merge_pull_request",
    "mcp__plugin_gahan_github__merge_pull_request",
  ]) {
    const r = hook(w, { tool_name: t, tool_input: { pullNumber: 1 } });
    assert.equal(r.code, 2, t);
    assert.match(r.err, /guard outward refused/);
  }
  for (const [t, input, code] of [
    ["mcp__github__push_files", { branch: "main" }, 2],
    ["mcp__plugin_gahan_github__push_files", { branch: "develop" }, 2],
    ["mcp__github__push_files", {}, 2],
    ["mcp__github__push_files", { branch: "gahan/x" }, 0],
    ["mcp__plugin_gahan_github__push_files", { branch: "gahan/x" }, 0],
    [
      "mcp__github__create_pull_request",
      { head: "gahan/x", body: "**Gahan** · ynw worker seat" },
      0,
    ],
  ]) {
    assert.equal(
      hook(w, { tool_name: t, tool_input: input }).code,
      code,
      `${t} ${JSON.stringify(input)}`,
    );
  }
});

test("outward: a tag pushed by its short name, and HEAD or @ as the destination", () => {
  const w = outwardWorld();
  run(w.shared, ["tag", "v1.2.3"]);
  for (const c of [
    "git push origin v1.2.3",
    "git push origin v1.2.3:v1.2.3",
    "git push origin HEAD",
    "git push origin @",
    "git push origin HEAD:HEAD",
    "git push origin @:@",
  ]) {
    const r = hook(w, bash(c), { cwd: w.shared });
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard outward refused/, c);
  }
  // A name that is no tag, and HEAD from the seat's own branch, still run.
  assert.equal(hook(w, bash("git push origin gahan/x"), { cwd: w.shared }).code, 0);
  run(w.shared, ["checkout", "-q", "-b", "gahan/x"]);
  for (const c of ["git push origin HEAD", "git push origin @", "git push -u origin HEAD"])
    assert.equal(hook(w, bash(c), { cwd: w.shared }).code, 0, c);
});

test("outward: the GitHub MCP file tools to a protected branch", () => {
  const w = outwardWorld();
  for (const t of ["create_or_update_file", "delete_file"]) {
    for (const [input, code] of [
      [{ branch: "main" }, 2],
      [{}, 2],
      [{ branch: "gahan/x" }, 0],
    ]) {
      assert.equal(
        hook(w, { tool_name: `mcp__plugin_gahan_github__${t}`, tool_input: input }).code,
        code,
        `${t} ${JSON.stringify(input)}`,
      );
    }
  }
});

test("outward: log mode runs the call and writes one line, an override beats the mode", () => {
  const w = world({
    conf: {
      protected_branches: ["main"],
      guards: { mode: "block", overrides: { outward: "log" } },
    },
  });
  const log = join(w.base, "guard.log");
  const r = hook(w, bash("gh pr merge 5"), { env: { WHEELHOUSE_GUARD_LOG: log } });
  assert.equal(r.code, 0);
  assert.match(r.err, /guard outward \(log mode/);
  assert.match(
    readFileSync(log, "utf8"),
    /^\S+ gahan outward gh pr merge 5 \| rule: gh pr merge merges a pull request, and a seat never merges\n$/,
  );
  assert.equal(hook(w, bash("git stash"), { env: { WHEELHOUSE_GUARD_LOG: log } }).code, 2);
});

test("outward: with no wheelhouse.json it blocks a merge", () => {
  const w = world({ conf: null });
  assert.equal(hook(w, bash("gh pr merge 1")).code, 2);
  assert.equal(hook(w, bash("git push origin main")).code, 0);
});

test("heredoc bodies are not commands; here-strings and shifts are not heredocs", () => {
  const w = outwardWorld();
  const NL = "\n";
  // A body line is never judged; a real command after the closing delimiter still is.
  for (const open of ["<<EOF", "<<-EOF", "<<'EOF'", '<<"EOF"']) {
    const body = `bd comments add x --actor gahan ${open}${NL}gh pr merge 12${NL}EOF`;
    assert.equal(hook(w, bash(body)).code, 0, open);
    assert.equal(hook(w, bash(`${body}${NL}gh pr merge 12`)).code, 2, `${open} then merge`);
  }
  const tabbed = `bd comments add x --actor gahan <<-EOF${NL}\tgh pr merge 12${NL}\tEOF${NL}gh pr merge 12`;
  assert.equal(hook(w, bash(tabbed)).code, 2, "<<- with a tab-indented delimiter");
  // Not heredocs: every later line is still judged.
  for (const first of [
    'jq . <<<"$x"',
    "cat <<<foo",
    "echo $((1<<2))",
    "(( x = 1<<2 ))",
    "x=$(( (1<<2) + 1 ))",
  ]) {
    const r = hook(w, bash(`${first}${NL}gh pr merge 12`));
    assert.equal(r.code, 2, first);
    assert.match(r.err, /guard outward refused/, first);
  }
});

test("a comment, a spaced delimiter, a subshell in $( ) and a heredoc with no end line hide no later command", () => {
  const w = outwardWorld();
  const NL = "\n";
  for (const cmd of [
    `# see <<EOF${NL}gh pr merge 12`,
    `ls # it's <<EOF${NL}gh pr merge 12`,
    `cat <<"E F"${NL}x${NL}E F${NL}gh pr merge 12`,
    "x=$((gh pr merge 12); echo hi)",
    "((gh pr merge 12); echo hi)",
    "echo $(( $(gh pr merge 12) + 1 ))",
    `cat <<EOF${NL}gh pr merge 12`,
  ]) {
    const r = hook(w, bash(cmd));
    assert.equal(r.code, 2, cmd);
    assert.match(r.err, /guard outward refused/, cmd);
  }
  // The body under a quoted, spaced delimiter is still not read as commands.
  assert.equal(hook(w, bash(`cat <<"E F"${NL}gh pr merge 12${NL}E F`)).code, 0);
});

test("guard.log moves to guard.log.1 past WHEELHOUSE_GUARD_LOG_MAX", () => {
  const w = world({ conf: { guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const env = { WHEELHOUSE_GUARD_LOG: log, WHEELHOUSE_GUARD_LOG_MAX: "100" };
  writeFileSync(log, "x".repeat(200));
  assert.equal(hook(w, bash("gh pr merge 5"), { env }).code, 0);
  assert.equal(readFileSync(`${log}.1`, "utf8"), "x".repeat(200));
  assert.match(readFileSync(log, "utf8"), /^\S+ gahan outward gh pr merge 5 \| rule: .*\n$/);
});

test("no seat label and no root: an objection prints and runs; a seat label with no root blocks", () => {
  const w = world({ conf: null });
  const noRoot = (env) => {
    const r = spawnSync("bash", [guard], {
      input: JSON.stringify({
        hook_event_name: "PreToolUse",
        cwd: w.scratch,
        ...bash("gh pr merge 5"),
      }),
      encoding: "utf8",
      env: { ...process.env, WHEELHOUSE_ROOT: "", YNH_LABELS: "", ...env },
    });
    return { code: r.status, err: r.stderr };
  };
  const r = noRoot({});
  assert.equal(r.code, 0);
  assert.match(r.err, /guard outward \(log mode/);
  const log = join(w.base, "g.log");
  assert.equal(noRoot({ WHEELHOUSE_GUARD_LOG: log }).code, 0);
  assert.match(readFileSync(log, "utf8"), / unknown outward gh pr merge 5 /);
  assert.equal(noRoot({ YNH_LABELS: "seat:no-such-seat" }).code, 2);
});

test("log mode skips a here-document body and still judges each sub-command after it", () => {
  const w = world({ conf: { guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const cmd = "cat <<EOF\ngh pr merge 1\nEOF\ngh pr merge 2 && gh pr merge 3";
  assert.equal(hook(w, bash(cmd), { env: { WHEELHOUSE_GUARD_LOG: log } }).code, 0);
  const subs = readFileSync(log, "utf8")
    .trim()
    .split("\n")
    .map((l) => l.split(" | ")[0].replace(/^\S+ gahan outward /, ""));
  assert.deepEqual(subs, ["gh pr merge 2", "gh pr merge 3"]);
});

// The pr guard: a pull request is opened only with open-pr.sh, and a posted body starts with the seat's byline.
const BYLINE = "**Gahan** · ynw worker seat";
const mcp = (name, body) => ({
  tool_name: `mcp__plugin_ynw_github__${name}`,
  tool_input: { body },
});

test("pr: gh pr create is refused and open-pr.sh runs", () => {
  const w = world();
  for (const c of [
    "gh pr create --title x --body y",
    "gh -R eyelock/ynw pr create --draft",
    "cd /tmp && gh pr create --fill",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard pr /);
    assert.match(r.err, /open-pr\.sh/);
  }
  assert.equal(hook(w, bash("bash scripts/open-pr.sh --bead x --actor gahan")).code, 0);
  assert.equal(hook(w, bash('bd comment x "never run gh pr create" --actor gahan')).code, 0);
});

test("pr: a body without the seat's byline is refused; one with it runs", () => {
  const w = world();
  const refused = [
    `gh pr comment 1 --body "looks fine"`,
    `gh pr comment 1 -b "looks fine"`,
    `gh pr comment 1 --body="looks fine"`,
    `gh pr review 1 --comment --body "looks fine"`,
    `gh issue comment 5 --body "hi"`,
    `gh issue comment 5 --body "**Hannett** · ynw review seat"`,
    `gh pr comment 1 --body "text then ${BYLINE}"`,
    `gh pr comment 1 --body "$(cat <<'EOF'\nno byline\n${BYLINE}\nEOF\n)"`,
  ];
  for (const c of refused) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard pr /);
    assert.match(r.err, /byline/);
  }
  const allowed = [
    `gh pr comment 1 --body "${BYLINE}\n\nlooks fine"`,
    `gh pr comment 1 -b '${BYLINE}'`,
    `gh issue comment 5 --body="${BYLINE}"`,
    `gh pr review 1 --approve`,
    `gh pr comment 1 --body "$(cat <<'EOF'\n${BYLINE}\n\ntext\nEOF\n)"`,
    `gh pr comment 1 --body "$SOME_VAR"`,
    `gh pr view 1 --comments`,
    `gh api repos/x/y/pulls/1/comments -f body=inline`,
  ];
  for (const c of allowed) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

test("pr: a body read from --body-file is checked, and a missing file or stdin is not", () => {
  const w = world();
  const bad = join(w.scratch, "bad.md");
  const good = join(w.scratch, "good.md");
  writeFileSync(bad, "no byline\n");
  writeFileSync(good, `${BYLINE}\n\ntext\n`);
  for (const c of [
    `gh pr comment 1 --body-file ${bad}`,
    `gh pr review 1 -F ${bad}`,
    `gh issue comment 1 --body-file=${bad}`,
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /byline/);
  }
  for (const c of [
    `gh pr comment 1 --body-file ${good}`,
    `gh pr comment 1 -F good.md`,
    `gh pr comment 1 --body-file ${join(w.scratch, "missing.md")}`,
  ]) {
    assert.equal(hook(w, bash(c)).code, 0, c);
  }
  assert.equal(hook(w, bash(`gh pr comment 1 -F - <<'EOF'\n${BYLINE}\ntext\nEOF`)).code, 0);
  assert.equal(hook(w, bash(`gh pr comment 1 -F - <<'EOF'\ntext\nEOF`)).code, 2);
});

test("pr: every command of a line is checked, under the system bash too (bash 3.2 on macOS)", () => {
  const w = world();
  const shells = ["bash", ...(existsSync("/bin/bash") ? ["/bin/bash"] : [])];
  for (const shell of shells) {
    for (const c of [
      "cd /tmp && gh pr create --fill",
      "echo hi; gh pr create",
      'git push && gh pr comment 1 --body "no"',
      "true | gh pr create",
    ]) {
      const r = hook(w, bash(c), { shell });
      assert.equal(r.code, 2, `${shell}: ${c}: ${r.err}`);
      assert.match(r.err, /guard pr /);
    }
    assert.equal(
      hook(w, bash(`echo hi; gh pr comment 1 --body "${BYLINE}"`), { shell }).code,
      0,
      shell,
    );
  }
});

test("pr: heredoc text is not read as commands, and -F - reads the heredoc of its own gh call", () => {
  const w = world();
  const allowed = [
    "cat > /tmp/x.md <<EOF\ngh pr create --fill\nEOF",
    "bd comment ynw-1 --actor gahan - <<'EOF'\ngh pr create is not used here\nEOF",
    "cat <<-EOF\n\tgh pr create\n\tEOF",
    `cat > /tmp/x.md <<EOF\nnotes\nEOF\ngh pr comment 1 -F - <<'EOF'\n${BYLINE}\ntext\nEOF`,
    `gh pr comment 1 --body-file /dev/stdin <<'EOF'\n${BYLINE}\ntext\nEOF`,
    `cat <<A | cat\nx\nA\ngh pr comment 1 --body "${BYLINE}"`,
  ];
  for (const c of allowed) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
  const refused = [
    "cat <<EOF >/dev/null\nnotes\nEOF\ngh pr create --fill",
    `cat > /tmp/x.md <<EOF\n${BYLINE}\nEOF\ngh pr comment 1 -F - <<'EOF'\nno byline\nEOF`,
    "gh pr comment 1 -F - <<'EOF'\n\nno byline after a blank line\nEOF",
    "gh pr comment 1 -F - <<'EOF'\nEOF",
    `gh pr comment 1 --body-file /dev/stdin <<'EOF'\nno byline\nEOF`,
  ];
  for (const c of refused) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard pr /);
  }
});

test("pr: a body file named by a variable or a substitution is refused, a literal path is read", () => {
  const w = world();
  for (const c of [
    'body=/tmp/nb.md; gh pr comment 1 --body-file "$body"',
    "gh pr comment 1 -F $(mktemp)",
    "gh pr review 1 --body-file=`mktemp`",
    'gh issue comment 1 -F "$BODY"',
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /literal path/);
  }
  const good = join(w.scratch, "good2.md");
  writeFileSync(good, `${BYLINE}\n\ntext\n`);
  assert.equal(hook(w, bash(`gh pr comment 1 --body-file ${good}`)).code, 0);
});

test("pr: a body written by a heredoc in the same command is the body, whatever the file held before", () => {
  const w = world();
  const fixed = join(w.scratch, "fixed-body.md");
  const post = (text, extra = "") =>
    `cat > ${fixed} <<'EOF'\n${text}\nEOF\n${extra}gh pr comment 12 --body-file ${fixed}`;
  for (const shell of ["bash", ...(existsSync("/bin/bash") ? ["/bin/bash"] : [])]) {
    // no file yet, unsigned body: refused
    rmSync(fixed, { force: true });
    let r = hook(w, bash(post("no byline")), { shell });
    assert.equal(r.code, 2, `${shell}: ${r.err}`);
    assert.match(r.err, /byline/);
    // no file yet, signed body: runs, with the sed step between
    assert.equal(
      hook(w, bash(post(`${BYLINE}\n\ntext`, `sed -i.bak "s/A/B/" ${fixed}\n`)), { shell }).code,
      0,
      shell,
    );
    // stale unsigned file, signed new body: runs
    writeFileSync(fixed, "stale, no byline\n");
    assert.equal(hook(w, bash(post(`${BYLINE}\n\ntext`)), { shell }).code, 0, shell);
    // stale signed file, unsigned new body: refused
    writeFileSync(fixed, `${BYLINE}\n\nstale\n`);
    r = hook(w, bash(post("no byline")), { shell });
    assert.equal(r.code, 2, `${shell}: ${r.err}`);
    assert.match(r.err, /byline/);
  }
});

test("pr: the GitHub MCP tools are checked the same way, and inline review comments are not", () => {
  const w = world();
  for (const t of ["create_pull_request", "add_issue_comment", "create_pull_request_review"]) {
    const r = hook(w, mcp(t, "no byline"));
    assert.equal(r.code, 2, `${t}: ${r.err}`);
    assert.match(r.err, /byline/);
    assert.equal(hook(w, mcp(t, `${BYLINE}\n\ntext`)).code, 0, t);
  }
  assert.equal(hook(w, mcp("create_pull_request", "")).code, 2);
  assert.equal(hook(w, mcp("create_pull_request_review", undefined)).code, 0);
  assert.equal(hook(w, mcp("add_comment_to_pending_review", "inline")).code, 0);
  assert.equal(hook(w, mcp("get_pull_request", undefined)).code, 0);
});

test("pr: the byline must name the seat; with no seat known any byline passes", () => {
  const w = world();
  const other = `gh pr comment 1 --body "**Hannett** · ynw review seat\\n\\nx"`;
  assert.equal(hook(w, bash(other)).code, 2);
  const refused = hook(w, bash(`gh pr comment 1 --body "no byline"`));
  assert.doesNotMatch(refused.err, /Hannett/);
  assert.equal(hook(w, bash(other), { env: { YNH_LABELS: "" } }).code, 0);
  assert.equal(
    hook(w, bash(`gh pr comment 1 --body "no byline"`), { env: { YNH_LABELS: "" } }).code,
    2,
  );
});

test("pr: log mode lets the call run and writes one line; an override relaxes only this guard", () => {
  const w = world({
    conf: { shared_checkouts: ["../shared"], guards: { mode: "block", overrides: { pr: "log" } } },
  });
  const log = join(w.base, "guard.log");
  const r = hook(w, bash("gh pr create --fill"), { env: { WHEELHOUSE_GUARD_LOG: log } });
  assert.equal(r.code, 0, r.err);
  assert.match(r.err, /log mode/);
  const lines = readFileSync(log, "utf8").trim().split("\n");
  assert.equal(lines.length, 1);
  assert.match(lines[0], / gahan pr gh pr create --fill \| rule: gh pr create is not used/);
  assert.equal(hook(w, bash(`git -C ${w.shared} commit -m x`)).code, 2);
});

test("pr: the message names no person", () => {
  const w = world();
  const r = hook(w, bash("gh pr create"));
  assert.doesNotMatch(r.err, /David|Stakker/);
});

const asHannett = { env: { YNH_LABELS: "seat:hannett" } };
const withForce = (sanctioned_force) =>
  world({ conf: { shared_checkouts: ["../shared"], sanctioned_force } });

test("force: refuses bd close and update --force unless sanctioned_force names the seat", () => {
  const w = withForce([
    { who: "hannett", on: "review-fix bead held by its author", via: "bd close --force" },
  ]);
  for (const c of [
    "bd close x --force --actor gahan",
    "bd update x --force --actor gahan",
    "BEADS_ACTOR=gahan bd close x --force",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /force/);
    assert.match(r.err, /hand it back/);
  }
  assert.equal(hook(w, bash("bd close x --force --actor hannett"), asHannett).code, 0);
  assert.equal(hook(w, bash("bd close x --actor gahan")).code, 0);
  assert.equal(hook(w, bash("bash inbox.sh close x --reason done")).code, 0);
  assert.equal(hook(w, bash('bd comment x "never use bd close --force" --actor gahan')).code, 0);
  assert.equal(hook(withForce([]), bash("bd close x --force --actor hannett"), asHannett).code, 2);
});

test("force: a who may be the seat's roster group", () => {
  const w = withForce([{ who: "crew", on: "something", via: "bd close --force" }]);
  mkdirSync(join(w.wh, ".agents", "skills", "roster", "assets"), { recursive: true });
  writeFileSync(
    join(w.wh, ".agents", "skills", "roster", "assets", "roster.json"),
    JSON.stringify({ seats: [{ command: "hannett", group: "crew" }] }),
  );
  assert.equal(hook(w, bash("bd close x --force --actor hannett"), asHannett).code, 0);
  assert.equal(hook(w, bash("bd close x --force --actor gahan")).code, 2);
});

test("work-graph: refuses bd remember and prime, and a change with no --actor or another seat's", () => {
  const w = world();
  for (const c of [
    "bd remember x",
    "bd prime",
    "bd create t",
    "bd close x",
    "bd update x --status open --actor hannett",
    "bd comments add x hi",
    "bd --actor hannett close x",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /work-graph/);
  }
  assert.match(hook(w, bash("bd remember x")).err, /ynm/);
  assert.match(hook(w, bash("bd close x")).err, /--actor gahan/);
});

test("work-graph: allows read-only bd and a change as the seat", () => {
  const w = world();
  for (const c of [
    "bd show x",
    "bd list --json",
    "bd ready",
    "bd comments x",
    "bd close x --actor gahan",
    "BEADS_ACTOR=gahan bd update x --claim",
    "bd update x --actor=gahan --claim",
    "bd --actor gahan create t",
    'bd comment x "bd remember" --actor gahan',
    "echo bd prime",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

const sanctionedAll = [
  { who: "hannett", on: "review-fix bead held by its author", via: "bd close --force" },
  { who: "ynw", on: "human's inbox bead", via: "inbox.sh close" },
  { who: "martin", on: "retro bead of a gone seat", via: "bd update --assignee martin --force" },
  { who: "human or desk", on: "session bead", via: "wake.sh --force" },
];
const asSeat = (seat) => ({ env: { YNH_LABELS: `seat:${seat}` } });

test("force: -f, --force=<value> and a short cluster count as force", () => {
  const w = withForce(sanctionedAll);
  for (const c of [
    "bd close x -f --actor gahan",
    "bd close -f x --actor gahan",
    "bd close x --force=true --actor gahan",
    "bd close x -qf --actor gahan",
    "bd update x -f --claim --actor gahan",
  ]) {
    assert.equal(hook(w, bash(c)).code, 2, c);
  }
  for (const c of [
    "bd close x --force=false --actor gahan",
    "bd close x --force=0 --actor gahan",
  ]) {
    assert.equal(hook(w, bash(c)).code, 0, c);
  }
});

test("force: a forced call passes only when the seat's entry has a via that is that bd call", () => {
  const w = withForce(sanctionedAll);
  const ok = (seat, c) => hook(w, bash(c), asSeat(seat)).code;
  assert.equal(ok("hannett", "bd close x --force --actor hannett"), 0);
  assert.equal(ok("hannett", "bd close x -f --actor hannett"), 0);
  assert.equal(ok("hannett", "bd update x --force --claim --actor hannett"), 2);
  assert.equal(ok("ynw", "bd close x --force --actor ynw"), 2);
  assert.equal(ok("martin", "bd close x --force --actor martin"), 2);
  assert.equal(ok("martin", "bd update x --force --assignee martin --actor martin"), 0);
  assert.equal(ok("martin", "bd update x --assignee=martin --force --actor martin"), 0);
  assert.equal(ok("martin", "bd update x --force --claim --actor martin"), 2);
  assert.equal(ok("martin", "bd update x --force --assignee gahan --actor martin"), 2);
  assert.equal(ok("hannett", "bd update x --force --assignee martin --actor hannett"), 2);
  // the via's flag in its short spelling, and not inside quoted text
  assert.equal(ok("martin", "bd update x -a martin --force --actor martin"), 0);
  assert.equal(ok("martin", "bd update x -a=martin -f --actor martin"), 0);
  assert.equal(ok("martin", 'bd update x --force --assignee "martin" --actor martin'), 0);
  assert.equal(ok("martin", "bd update x -a gahan --force --actor martin"), 2);
  assert.equal(ok("martin", 'bd update x --force --actor martin --notes "--assignee martin"'), 2);
  assert.equal(ok("martin", 'bd update x --force --actor martin --notes "-a martin"'), 2);
});

test("quoted text is one word: a reason or description that mentions --force or --actor is not read as a flag", () => {
  const w = withForce(sanctionedAll);
  assert.equal(hook(w, bash('bd close x --reason "never use --force here" --actor gahan')).code, 0);
  assert.equal(hook(w, bash("bd create t --actor gahan -d 'do not pass --actor ynw'")).code, 0);
  assert.equal(hook(w, bash('bd update x --notes "run bd remember" --actor gahan')).code, 0);
  assert.equal(hook(w, bash('bd close x "--force" --actor gahan')).code, 0);
  assert.equal(hook(w, bash('bd close x --force --reason "ok" --actor gahan')).code, 2);
});

test("work-graph: the writing subcommands match bd's, global flags with values are skipped, bd sql reads or writes by its query", () => {
  const w = world();
  for (const c of [
    "bd reclaim x",
    "bd tag x y",
    "bd priority x 1",
    "bd forget k",
    "bd kv set a b",
    "bd --database /p close x",
    "bd --db /p --json close x",
    "bd -C /p close x",
    "bd duplicate x --of y",
    "bd gc",
    "bd compact",
    "bd purge",
    "bd batch",
    "bd epic create x",
    "bd gate create",
    'bd sql "update issues set x=1"',
    'bd sql "select 1; delete from issues"',
    "bd provenance record x",
    "bd vc commit",
    "bd dolt commit",
    "bd recompute-blocked",
    "bd dep add a b",
    "bd dep a --blocks b",
    "bd dep a -b b",
    "bd dolt remote add x y",
    "bd dep remove a b",
    "bd label add x y",
    "bd label remove x y",
    'bd sql "delete from issues"',
    "bd todo add x",
    "bd config set a b",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 2, `${c}: ${r.err}`);
  }
  for (const c of [
    'bd sql "select 1"',
    'bd sql "select 1;"',
    "bd dep tree x",
    "bd dep list x",
    "bd dep cycles",
    "bd label list x",
    "bd label list-all",
    "bd provenance log x",
    "bd vc status",
    "bd dolt status",
    "bd dolt remote list",
    "bd sql 'SELECT * from issues'",
    'bd sql --json "show tables"',
    "bd kv get a",
    "bd kv list",
    "bd epic status",
    "bd todo list",
    "bd config get a",
    "bd --database /p show x",
    "bd duplicates",
    "bd tag x y --actor gahan",
    "bd --database /p close x --actor gahan",
  ]) {
    const r = hook(w, bash(c));
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

test("force and work-graph: log mode runs the call and writes one line", () => {
  const w = world({
    conf: { guards: { mode: "block", overrides: { "work-graph": "log", force: "log" } } },
  });
  const log = join(w.base, "g.log");
  for (const c of ["bd close x --force --actor gahan", "bd prime"]) {
    assert.equal(hook(w, bash(c), { env: { WHEELHOUSE_GUARD_LOG: log } }).code, 0, c);
  }
  const lines = readFileSync(log, "utf8").trim().split("\n");
  assert.equal(lines.length, 2);
  assert.match(lines[0], / gahan force bd close/);
  assert.match(lines[1], / gahan work-graph bd prime/);
});

const logLines = (path) => readFileSync(path, "utf8").trimEnd().split("\n");

test("log mode judges each sub-command of a compound call and names the one that matched, with its rule", () => {
  const w = world({ conf: { shared_checkouts: ["../shared"], guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const env = { WHEELHOUSE_GUARD_LOG: log };
  const r = hook(
    w,
    bash(
      `echo hi && git -C ${w.shared} commit -m x; ls | gh pr merge 5\ngit -C ${w.shared} reset --hard`,
    ),
    { env },
  );
  assert.equal(r.code, 0);
  const lines = logLines(log);
  assert.equal(lines.length, 3);
  assert.match(
    lines[0],
    / gahan shared-checkout git -C \S+ commit -m x \| rule: git commit in a shared checkout/,
  );
  assert.match(
    lines[1],
    / gahan shared-checkout git -C \S+ reset --hard \| rule: git reset in a shared checkout/,
  );
  assert.match(lines[2], / gahan outward gh pr merge 5 \| rule: gh pr merge merges a pull request/);
  for (const l of lines) assert.doesNotMatch(l, /echo hi|ls \|/);
});

test("log mode judges force and work-graph per sub-command, naming each and its rule", () => {
  const w = world({ conf: { guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const r = hook(
    w,
    bash("echo hi && bd close a --force --actor gahan; bd prime\nbd close b --force --actor gahan"),
    { env: { WHEELHOUSE_GUARD_LOG: log } },
  );
  assert.equal(r.code, 0);
  const lines = logLines(log);
  assert.equal(lines.length, 3);
  assert.match(lines[0], / gahan force bd close a --force --actor gahan \| rule: bd close --force/);
  assert.match(lines[1], / gahan force bd close b --force --actor gahan \| rule: bd close --force/);
  assert.match(lines[2], / gahan work-graph bd prime \| rule: bd prime is not used/);
  for (const l of lines) assert.doesNotMatch(l, /echo hi/);
});

test("log mode resumes after the sub-command that hit, not after an identical earlier one", () => {
  const w = world({ conf: { shared_checkouts: ["../shared"], guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const r = hook(w, bash(`git commit -m x\ncd ${w.shared}\ngit commit -m x`), {
    env: { WHEELHOUSE_GUARD_LOG: log },
  });
  assert.equal(r.code, 0);
  const lines = logLines(log);
  assert.equal(lines.length, 1);
  assert.match(
    lines[0],
    / gahan shared-checkout git commit -m x \| rule: git commit in a shared checkout/,
  );
});

test("log mode judges the pr guard per sub-command: gh pr create and an unsigned comment in one call, each with its rule", () => {
  const w = world({ conf: { shared_checkouts: ["../shared"], guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const r = hook(
    w,
    bash(
      `ls && gh pr create --title t; gh pr comment 3 --body "no byline"\ngit -C ${w.shared} reset --hard`,
    ),
    { env: { WHEELHOUSE_GUARD_LOG: log } },
  );
  assert.equal(r.code, 0);
  const lines = logLines(log);
  assert.equal(lines.length, 3);
  assert.match(
    lines[0],
    / gahan shared-checkout git -C \S+ reset --hard \| rule: git reset in a shared checkout/,
  );
  assert.match(lines[1], / gahan pr gh pr create --title t \| rule: gh pr create is not used/);
  assert.match(
    lines[2],
    / gahan pr gh pr comment 3 --body no byline \| rule: the body of gh pr comment must start with your byline/,
  );
  for (const l of lines) assert.doesNotMatch(l, /ls &&/);
});

test("log mode logs a call judged inward, and a block-mode call logs nothing", () => {
  const w = world({ conf: { shared_checkouts: ["../shared"], guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  hook(w, bash("ls && git status"), { env: { WHEELHOUSE_GUARD_LOG: log } });
  hook(
    w,
    { tool_name: "Edit", tool_input: { file_path: join(w.scratch, "f.txt") } },
    { env: { WHEELHOUSE_GUARD_LOG: log } },
  );
  const lines = logLines(log);
  assert.equal(lines.length, 2);
  assert.match(lines[0], /^\S+ gahan inward ls && git status$/);
  assert.match(lines[1], /^\S+ gahan inward Edit \S+f\.txt$/);
  const b = world();
  const blog = join(b.base, "guard.log");
  hook(b, bash("ls"), { env: { WHEELHOUSE_GUARD_LOG: blog } });
  assert.equal(existsSync(blog), false);
});

test("the actor is the seat whose harness ran the call, not the one that delegated to it", () => {
  const w = world({ conf: { guards: { mode: "log" } } });
  const log = join(w.base, "guard.log");
  const base = { WHEELHOUSE_GUARD_LOG: log, YNH_LABELS: "seat:gaffer" };
  // The folder the hook was installed in, over the labels the delegate inherited.
  const home = join(w.base, "run", ".snapshots", "local--hynde", "abc", "hooks");
  mkdirSync(home, { recursive: true });
  const copy = join(home, "guard.sh");
  copyFileSync(guard, copy);
  const r = spawnSync("bash", [copy], {
    input: JSON.stringify({ cwd: w.scratch, ...bash("gh pr merge 6") }),
    encoding: "utf8",
    env: { ...process.env, WHEELHOUSE_ROOT: w.wh, ...base },
  });
  assert.equal(r.status, 0);
  // Only the labels: the old behaviour stays as the last resort.
  hook(w, bash("gh pr merge 7"), { env: base });
  const lines = logLines(log);
  assert.match(lines[0], /^\S+ hynde outward gh pr merge 6 /);
  assert.match(lines[1], /^\S+ gaffer outward gh pr merge 7 /);
});
