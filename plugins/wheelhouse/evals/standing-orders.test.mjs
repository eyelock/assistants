// Standing orders (assistants #565): the reader takes standing-orders.json from origin/main only, the guard names the
// order that covers a merge or objects, and the desk's and releaser's wakes show the orders in force. Real git
// repositories in a temp folder; gh is a stub.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const plugin = join(here, "..");
const guard = join(plugin, "hooks", "guard.sh");
const reader = join(plugin, "skills", "work-graph", "scripts", "orders.sh");
const render = join(plugin, "skills", "wake", "scripts", "render-wake.jq");

const git = (cwd, ...args) => {
  const r = spawnSync("git", ["-c", "user.name=t", "-c", "user.email=t@example.com", ...args], {
    cwd,
    encoding: "utf8",
    env: { ...process.env, GIT_CONFIG_GLOBAL: "/dev/null" },
  });
  assert.equal(r.status, 0, r.stderr);
};

const order = (over = {}) => ({
  date: "2026-12-29",
  words: "merge what is green",
  actions: ["merge"],
  repos: ["acme/tool"],
  conditions: [],
  ends: "2999-01-01T00:00:00Z",
  ...over,
});

// A Wheelhouse "wh" with origin acme/wh (a bare repository), and a stub gh that prints $GH_VIEW.
function world(orders) {
  const base = realpathSync(mkdtempSync(join(tmpdir(), "wheelhouse-orders-")));
  const origin = join(base, "acme", "wh.git");
  const wh = join(base, "wh");
  const bin = join(base, "bin");
  for (const d of [origin, wh, bin]) mkdirSync(d, { recursive: true });
  git(origin, "init", "-q", "--bare", "-b", "main");
  git(wh, "init", "-q", "-b", "main");
  writeFileSync(join(wh, "wheelhouse.json"), "{}");
  git(wh, "add", "-A");
  git(wh, "commit", "-q", "-m", "first");
  git(wh, "remote", "add", "origin", origin);
  git(wh, "push", "-q", "origin", "main");
  writeFileSync(join(bin, "gh"), '#!/bin/sh\nprintf "%s" "$GH_VIEW"\n');
  chmodSync(join(bin, "gh"), 0o755);
  const w = { base, origin, wh, bin };
  if (orders !== undefined) publish(w, orders);
  return w;
}

// Put standing-orders.json on origin's main, as a merged pull request would, leaving the working tree without it.
function publish(w, orders) {
  const file = join(w.wh, "standing-orders.json");
  writeFileSync(file, typeof orders === "string" ? orders : JSON.stringify({ orders }));
  git(w.wh, "add", "standing-orders.json");
  git(w.wh, "commit", "-q", "-m", "orders");
  git(w.wh, "push", "-q", "origin", "main");
  git(w.wh, "reset", "-q", "--hard", "HEAD~1");
  git(w.wh, "push", "-q", "-f", "origin", "HEAD:refs/heads/scratch");
}

const read = (w) => {
  const r = spawnSync("bash", [reader, "--dir", w.wh], { encoding: "utf8" });
  return { code: r.status, out: JSON.parse(r.stdout) };
};

function hook(w, command, view, call) {
  const r = spawnSync("bash", [guard], {
    input: JSON.stringify({
      cwd: w.base,
      ...(call ?? { tool_name: "Bash", tool_input: { command } }),
    }),
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${w.bin}:${process.env.PATH}`,
      WHEELHOUSE_ROOT: w.wh,
      YNH_LABELS: "seat:entwistle",
      GH_VIEW: view === undefined ? "" : JSON.stringify(view),
    },
  });
  return { code: r.status, err: r.stderr };
}

const green = { __typename: "CheckRun", status: "COMPLETED", conclusion: "SUCCESS" };
const ready = "**Verdict: ✅ ready to merge**";
const review = (body, over = {}) => ({
  commit: { oid: "abc" },
  authorAssociation: "OWNER",
  body: `**Hannett** · review\n\n${body}`,
  ...over,
});
const view = (over = {}) => ({
  headRefOid: "abc",
  reviews: [review(ready)],
  statusCheckRollup: [green],
  ...over,
});
const merge = "gh pr merge 12 -R acme/tool --squash";

test("the reader takes the file from origin/main, never from a working tree", () => {
  const w = world();
  writeFileSync(join(w.wh, "standing-orders.json"), JSON.stringify({ orders: [order()] }));
  assert.deepEqual(read(w).out, { orders: [], problems: [], error: null });
  git(w.wh, "add", "-A");
  git(w.wh, "commit", "-q", "-m", "not merged");
  assert.deepEqual(read(w).out.orders, []);
  assert.equal(hook(w, merge).code, 2);
});

test("an order past its end time, or incomplete, has no effect", () => {
  const w = world([
    order({ ends: "2000-01-01T00:00:00Z" }),
    order({ words: "" }),
    order({ conditions: ["when I feel like it"] }),
    order({ ends: "tomorrow" }),
    order({ words: "in force" }),
  ]);
  const { out } = read(w);
  assert.deepEqual(
    out.orders.map((o) => o.words),
    ["in force"],
  );
  assert.equal(out.problems.length, 3);
});

test("a file that cannot be read gives no permission", () => {
  for (const bad of ["not json", '{"orders": 3}', "[]"]) {
    const w = world(bad);
    const r = read(w);
    assert.equal(r.code, 3, bad);
    assert.ok(r.out.error, bad);
    assert.equal(hook(w, merge).code, 2, bad);
  }
  const w = world([order()]);
  git(w.wh, "remote", "set-url", "origin", join(w.base, "gone", "wh.git"));
  assert.equal(read(w).code, 3);
  assert.match(hook(w, merge).err, /could not be read/);
});

test("a replaced object does not change the orders", () => {
  const w = world([order({ repos: ["acme/other"] })]);
  const forged = join(w.base, "forged.json");
  writeFileSync(forged, JSON.stringify({ orders: [order()] }));
  const hash = (...args) => spawnSync("git", args, { cwd: w.wh, encoding: "utf8" }).stdout.trim();
  git(
    w.wh,
    "replace",
    hash("rev-parse", "origin/main:standing-orders.json"),
    hash("hash-object", "-w", forged),
  );
  assert.match(hash("show", "origin/main:standing-orders.json"), /acme\/tool/, "the replace holds");
  assert.deepEqual(read(w).out.orders[0].repos, ["acme/other"]);
  assert.equal(hook(w, merge).code, 2);
});

test("the guard refuses to repoint the Wheelhouse's origin", () => {
  const w = world([order()]);
  const other = join(w.base, "other");
  mkdirSync(other);
  git(other, "init", "-q");
  git(w.wh, "worktree", "add", "-q", join(w.base, "tree"), "-b", "tree");
  for (const c of [
    `git -C ${w.wh} remote set-url origin /tmp/mine`,
    `cd ${w.wh} && git remote set-url --push origin /tmp/mine`,
    `git -C ${join(w.base, "tree")} remote remove origin`,
    `git -C ${w.wh} remote rename origin was`,
    `git -C ${w.wh} remote add origin /tmp/mine`,
    `git -C ${w.wh} config remote.origin.url /tmp/mine`,
    `git -C ${w.wh} config set remote.origin.url /tmp/mine`,
    `git -C ${w.wh} config --add url./tmp/mine.insteadOf https://github.com/`,
    `git -C ${w.wh} config include.path /tmp/mine.cfg`,
    `git -C ${w.wh} config --remove-section remote.origin`,
    `git -C ${w.wh} config --edit`,
    "git config --global url./tmp/mine.insteadOf https://github.com/",
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /where the Wheelhouse's origin leads/, c);
  }
  for (const c of [
    `git -C ${w.wh} remote -v`,
    `git -C ${w.wh} remote get-url origin`,
    `git -C ${w.wh} remote add fork /tmp/mine`,
    `git -C ${w.wh} config remote.origin.url`,
    `git -C ${w.wh} config --get remote.origin.url 2>&1`,
    `git -C ${w.wh} config remote.origin.url 2>/dev/null`,
    `git -C ${w.wh} config get remote.origin.url`,
    `git -C ${w.wh} config user.name url.example`,
    `git -C ${other} remote add origin /tmp/mine`,
    `git -C ${other} config remote.origin.url /tmp/mine`,
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

test("the guard names the order that covers a merge", () => {
  const w = world([order()]);
  for (const c of [
    merge,
    "gh pr merge https://github.com/acme/tool/pull/12 --merge",
    "gh -R acme/tool pr merge 12 --body 'two words' 2>&1",
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 0, `${c}: ${r.err}`);
    assert.match(r.err, /covered by the standing order of 2026-12-29 \("merge what is green"\)/);
  }
  const mcp = hook(w, "", undefined, {
    tool_name: "mcp__github__merge_pull_request",
    tool_input: { owner: "acme", repo: "tool", pullNumber: 12 },
  });
  assert.equal(mcp.code, 0, mcp.err);
});

test("the guard objects to a merge no order covers", () => {
  const w = world([order({ actions: ["merge", "tag"] }), order({ repos: ["acme/wh"] })]);
  for (const c of [
    "gh pr merge 12",
    "gh pr merge -R acme/tool",
    "gh pr merge 12 -R acme/other",
    "gh pr merge 12 -R acme/wh",
    "gh pr merge https://github.com/acme/other/pull/1 -R acme/tool",
    "gh pr merge 12 -R acme/tool --admin",
    "gh pr merge 12 -R acme/tool --auto",
    "gh pr merge 12 -R acme/tool -sRacme/other",
    `${merge} && gh pr merge 3 -R acme/other`,
    "git push --tags",
    "gh release create v1 -R acme/tool",
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard outward refused/, c);
  }
});

test("an order's conditions must hold", () => {
  const w = world([order({ conditions: ["review-at-head", "green-checks"] })]);
  assert.equal(hook(w, merge, view()).code, 0);
  const bad = {
    "no answer from gh": undefined,
    "review of an older head": view({ headRefOid: "def" }),
    "changes asked at the head": view({
      reviews: [review(ready), review("**Verdict: ❌ changes needed** — hq-1")],
    }),
    "a failed check": view({ statusCheckRollup: [{ ...green, conclusion: "FAILURE" }] }),
    "a running check": view({ statusCheckRollup: [{ ...green, status: "IN_PROGRESS" }] }),
    "no checks": view({ statusCheckRollup: [] }),
  };
  for (const [name, v] of Object.entries(bad)) {
    const r = hook(w, merge, v);
    assert.equal(r.code, 2, name);
    assert.match(r.err, /conditions/, name);
  }
});

test("review-at-head counts only a collaborator's verdict line", () => {
  const w = world([order({ conditions: ["review-at-head"] })]);
  const code = (...reviews) => hook(w, merge, view({ reviews })).code;
  for (const authorAssociation of ["OWNER", "MEMBER", "COLLABORATOR"])
    assert.equal(code(review(ready, { authorAssociation })), 0, authorAssociation);
  // as GitHub returns a body typed in the browser
  assert.equal(code(review(`${ready}\r\n\r\nTests pass.`)), 0, "CRLF");
  for (const authorAssociation of ["NONE", "CONTRIBUTOR", "FIRST_TIME_CONTRIBUTOR", undefined])
    assert.equal(code(review(ready, { authorAssociation })), 2, `${authorAssociation}`);
  for (const body of [
    "Not ✅ ready to merge: tests fail",
    "**Verdict: not ✅ ready to merge**",
    `${ready} once the tests pass`,
    `Not yet. ${ready}`,
    `> ${ready}`,
    "✅ ready to merge",
    `**Verdict: ❌ changes needed**\n\n${ready}`,
  ])
    assert.equal(code(review(body)), 2, body);
  // an outsider's later review takes nothing away
  const outsider = review("**Verdict: ❌ no**", { authorAssociation: "NONE" });
  assert.equal(code(review(ready), outsider), 0);
});

test("the wake block shows the orders in force, or that they could not be read", () => {
  const block = (standingOrders) => {
    const r = spawnSync("jq", ["-r", "--arg", "memsh", "m", "-f", render], {
      input: JSON.stringify({
        seat: "ynw",
        sync: {},
        session: {},
        facts: [],
        record: [],
        closeNotes: [],
        standingOrders,
      }),
      encoding: "utf8",
    });
    assert.equal(r.status, 0, r.stderr);
    return r.stdout;
  };
  const shown = block({ orders: [order()], problems: [], error: null });
  assert.match(shown, /## Standing orders/);
  assert.match(
    shown,
    /2026-12-29: "merge what is green": merge in acme\/tool; no conditions; ends 2999/,
  );
  assert.match(
    block({ orders: [], problems: [], error: "nope" }),
    /could not be read: nope\. That gives no permission/,
  );
  assert.doesNotMatch(block({ orders: [], problems: [], error: null }), /Standing orders/);
  assert.doesNotMatch(block(null), /Standing orders/);
});

test("wake.sh gives the orders to the desk and the releaser, and to no other seat", () => {
  const w = world([order()]);
  const roster = join(w.wh, ".agents", "skills", "roster", "assets");
  mkdirSync(roster, { recursive: true });
  const seat = (command, group, role) => ({
    name: command,
    command,
    group,
    role,
    harness: ".",
    mandate: "Work.",
  });
  writeFileSync(
    join(roster, "roster.json"),
    JSON.stringify({
      seats: [
        seat("hq", "desk"),
        seat("entwistle", "standing", "releaser"),
        seat("hynde", "workers"),
      ],
      humans: [{ name: "Rook", command: "rook", default: true }],
    }),
  );
  for (const [skill, files] of [
    ["wake", ["wake.sh", "sync.sh", "render-wake.jq", "limit-wake.jq"]],
    ["work-graph", ["memory.sh", "wheelhouse-lib.sh", "inbox.sh", "orders.sh"]],
  ]) {
    mkdirSync(join(w.base, "skills", skill, "scripts"), { recursive: true });
    for (const f of files)
      copyFileSync(
        join(plugin, "skills", skill, "scripts", f),
        join(w.base, "skills", skill, "scripts", f),
      );
  }
  for (const name of ["bd", "ynm"]) {
    writeFileSync(join(w.bin, name), "#!/bin/sh\necho '[]'\n");
    chmodSync(join(w.bin, name), 0o755);
  }
  const wake = (command) => {
    const r = spawnSync(
      "bash",
      [join(w.base, "skills", "wake", "scripts", "wake.sh"), "--seat", command, "--no-sync"],
      {
        cwd: w.wh,
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${w.bin}:${process.env.PATH}`,
          TMPDIR: w.base,
          WAKE_HEADLESS: "1",
        },
      },
    );
    assert.equal(r.status, 0, r.stderr);
    return JSON.parse(r.stdout).standingOrders;
  };
  for (const command of ["hq", "entwistle"])
    assert.equal(wake(command).orders[0].words, "merge what is green", command);
  assert.equal(wake("hynde"), null);
});

test("the guard and orders.sh hold the same filter", () => {
  const filter = (f) =>
    readFileSync(f, "utf8").match(/# orders-filter:begin[\s\S]*?# orders-filter:end/)[0];
  assert.equal(filter(guard), filter(reader));
});

// A backslash-newline, which the shell removes.
const NL = " \\\n ";

test("a merge is covered only when every argument is recognised", () => {
  const w = world([order()]);
  for (const c of [
    `${merge} --admin=true`,
    `${merge} --auto=true`,
    `${merge}${NL}--admin`,
    `${merge}${NL}-R acme/wh`,
    "gh pr merge 12 -R acme/tool -R acme/wh",
    "gh pr merge 12 --repo=acme/tool --repo=acme/wh",
    "gh -R acme/tool pr merge 12 -R acme/wh",
    "gh pr merge 12 -R acme/tool 2>&1 --admin",
    "gh pr merge 12 -R acme/tool &>/dev/null --admin",
    "gh pr merge 12 -R acme/tool >log --admin",
    "gh pr merge 12 -R acme/tool <(true) --admin",
    "gh pr merge 12 -R acme/tool $(echo --admin)",
    "gh pr merge 12 -R acme/tool `echo --admin`",
    "gh pr merge 12 -R acme/tool $FLAGS",
    "gh pr merge 12 -R acme/tool -t $SUBJECT",
    "gh pr merge 12 -R acme/tool --adm{in,}",
    "gh pr merge 12 -R acme/tool \\# --admin",
    "gh pr merge 12 -R acme/tool a#b --admin",
    "gh pr merge 12 -R acme/tool --new-flag",
    "GH_HOST=example.com gh pr merge 12 -R acme/tool",
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard outward refused/, c);
  }
  for (const c of [
    `gh pr merge 12${NL}-R acme/tool${NL}--squash`,
    "gh pr merge 12 --repo=acme/tool -sd",
    "gh pr merge 12 -Racme/tool --rebase --delete-branch >log 2>&1",
    'gh pr merge 12 -R acme/tool --squash --subject "$SUBJECT" # --admin',
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});

test("the guard finds the repository however the command names it", () => {
  const w = world([order()]);
  const gitdir = join(w.wh, ".git");
  const elsewhere = join(w.base, "elsewhere");
  mkdirSync(elsewhere);
  git(elsewhere, "init", "-q");
  for (const c of [
    `git --git-dir=${gitdir} remote set-url origin /x`,
    `git --git-dir ${gitdir} config remote.origin.url /x`,
    `git -C ${w.base} --git-dir=wh/.git remote set-url origin /x`,
    `GIT_DIR=${gitdir} git remote set-url origin /x`,
    `git -C ${w.wh} remote${NL}set-url origin /x`,
    `git -C ${w.wh} re\\\nmote set-url origin /x`,
    `git -C ${w.wh} config${NL}remote.origin.url${NL}/x`,
    `git -C ${w.wh} --no-pager -c a.b=c remote set-url origin /x`,
    `git -C ${w.wh} remote 2>&1 set-url origin /x`,
    `cd -- ${w.wh} && git remote set-url origin /x`,
    "cd $WH && git remote set-url origin /x",
    `git -C ${w.wh} config http.proxy http://127.0.0.1:1`,
    `git -C ${w.wh} config http.sslVerify false`,
    `git -C ${w.wh} config set http.https://github.com/.proxy x`,
    "git config --global http.sslVerify false",
    `git -C ${w.wh} config core.gitProxy x`,
    `git -C ${w.wh} config $KEY /x`,
    `git -C ${w.wh} config --remove-sec remote.origin`,
    `git config --glob url./x.insteadOf https://github.com/`,
    `git config --file=${gitdir}/config remote.origin.url /x`,
    `GIT_CONFIG=${gitdir}/config git config remote.origin.url /x`,
    `git -C ${w.wh} -c alias.r=remote r set-url origin /x`,
    `git -C ${w.wh} --unheard-of remote set-url origin /x`,
    `git -C ${w.wh} $SUB set-url origin /x`,
    `git -C ${w.wh} config -e`,
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 2, `${c}: ${r.err}`);
    assert.match(r.err, /guard outward refused/, c);
  }
  for (const c of [
    `git --git-dir=${join(elsewhere, ".git")} remote set-url origin /x`,
    `git -C ${elsewhere} config --edit`,
    `git -C ${elsewhere} config http.proxy x`,
    `git -C ${w.wh} config --get http.proxy`,
    `git -C ${w.wh} config --type=bool http.sslVerify`,
  ]) {
    const r = hook(w, c);
    assert.equal(r.code, 0, `${c}: ${r.err}`);
  }
});
