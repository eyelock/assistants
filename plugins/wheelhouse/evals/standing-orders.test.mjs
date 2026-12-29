// Standing orders (assistants #565): the reader takes standing-orders.json from origin/main only, merge-by-order.sh
// merges only what an order in force covers, at the commit it checked, the guard covers no merge, and the desk's and
// releaser's wakes show the orders in force. Real git repositories in a temp folder; gh is a stub.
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
const merger = join(plugin, "skills", "work-graph", "scripts", "merge-by-order.sh");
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

// A Wheelhouse "wh" with origin acme/wh (a bare repository), and a stub gh that records its arguments (one JSON array
// a call in $GH_LOG), prints $GH_VIEW for `pr view` and exits $GH_MERGE_EXIT for anything else.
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
  writeFileSync(
    join(bin, "gh"),
    '#!/bin/sh\njq -nc \'$ARGS.positional\' --args -- "$@" >>"$GH_LOG"\n' +
      '[ "$1 $2" = "pr view" ] && { printf "%s" "$GH_VIEW"; exit 0; }\nexit "${GH_MERGE_EXIT:-0}"\n',
  );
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

function hook(w, command, call) {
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
      GH_LOG: join(w.base, "gh.log"),
    },
  });
  return { code: r.status, err: r.stderr };
}

const HEAD = "a".repeat(40);
const URL_ = "https://github.com/acme/tool/pull/12";
const green = { __typename: "CheckRun", status: "COMPLETED", conclusion: "SUCCESS" };
const ready = "**Verdict: ✅ ready to merge**";
const review = (body, over = {}) => ({
  commit: { oid: HEAD },
  authorAssociation: "OWNER",
  body: `**Hannett** · review\n\n${body}`,
  ...over,
});
const view = (over = {}) => ({
  state: "OPEN",
  isDraft: false,
  headRefOid: HEAD,
  labels: [{ name: "merge: squash" }],
  reviews: [review(ready)],
  statusCheckRollup: [green],
  ...over,
});

// Run merge-by-order.sh; `calls` is every gh call it made and `merges` those that were not a read.
function mergeBy(w, { args = [URL_], v = view(), env = {} } = {}) {
  const log = join(w.base, "gh.log");
  writeFileSync(log, "");
  const r = spawnSync("bash", [merger, ...args, "--dir", w.wh], {
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${w.bin}:${process.env.PATH}`,
      BEADS_ACTOR: "",
      YNH_DELEGATION_RECORD: "",
      YNH_LABELS: "seat:entwistle",
      GH_LOG: log,
      GH_VIEW: v === null ? "" : JSON.stringify(v),
      ...env,
    },
  });
  const calls = readFileSync(log, "utf8")
    .split("\n")
    .filter(Boolean)
    .map((l) => JSON.parse(l));
  return {
    code: r.status,
    out: r.stdout,
    err: r.stderr,
    calls,
    merges: calls.filter((c) => !(c[0] === "pr" && c[1] === "view")),
  };
}
const logFile = (w) => join(w.wh, ".wheelhouse", "merge-by-order.log");
const logged = (w) =>
  readFileSync(logFile(w), "utf8")
    .split("\n")
    .filter(Boolean)
    .map((l) => JSON.parse(l));

test("merge-by-order merges what an order covers, at the commit it checked", () => {
  for (const [label, flag] of [
    ["merge: squash", "--squash"],
    ["merge: merge commit", "--merge"],
  ]) {
    const w = world([order({ conditions: ["review-at-head", "green-checks"] })]);
    const r = mergeBy(w, { v: view({ labels: [{ name: "bug" }, { name: label }] }) });
    assert.equal(r.code, 0, r.err);
    assert.deepEqual(r.merges, [["pr", "merge", URL_, flag, "--match-head-commit", HEAD]]);
    assert.match(r.err, /covered by the standing order of 2026-12-29 \("merge what is green"\)/);
    assert.equal(JSON.parse(r.out).merged, true);
    assert.deepEqual(
      logged(w).map((l) => [l.result, l.seat, l.url, l.commit, l.order.words]),
      ["merging", "merged"].map((x) => [x, "entwistle", URL_, HEAD, "merge what is green"]),
    );
  }
});

test("merge-by-order --dry-run merges and records nothing", () => {
  const w = world([order()]);
  const r = mergeBy(w, { args: [URL_, "--dry-run"] });
  assert.equal(r.code, 0, r.err);
  assert.equal(JSON.parse(r.out).merged, false);
  assert.deepEqual(r.merges, []);
  assert.equal(existsSync(logFile(w)), false);
});

test("merge-by-order takes one pull request URL and passes nothing through", () => {
  const w = world([order()]);
  for (const args of [
    [],
    ["12"],
    [URL_, "--admin"],
    [URL_, "--auto=true"],
    [URL_, "-R", "acme/wh"],
    [URL_, URL_],
    [`${URL_} --admin`],
    [`${URL_}\n--admin`],
    [`${URL_}/`],
    [`${URL_}?x=1`],
    ["http://github.com/acme/tool/pull/12"],
    ["https://example.com/acme/tool/pull/12"],
  ]) {
    const r = mergeBy(w, { args });
    assert.equal(r.code, 1, `${JSON.stringify(args)}: ${r.err}`);
    assert.deepEqual(r.calls, [], JSON.stringify(args));
  }
});

test("merge-by-order merges nothing that no order covers", () => {
  const w = world([
    order({ actions: ["tag", "publish"] }),
    order({ repos: ["acme/other", "acme/wh"] }),
    order({ ends: "2000-01-01T00:00:00Z" }),
  ]);
  for (const url of [URL_, "https://github.com/Acme/WH/pull/1"]) {
    const r = mergeBy(w, { args: [url] });
    assert.equal(r.code, 1, r.err);
    assert.deepEqual(r.merges, []);
  }
  assert.match(mergeBy(w, { args: ["https://github.com/acme/wh/pull/1"] }).err, /own repository/);
});

test("merge-by-order refuses when the pull request or a condition is not right", () => {
  const w = world([order({ conditions: ["review-at-head", "green-checks"] })]);
  const bad = {
    "no answer from gh": null,
    draft: view({ isDraft: true }),
    merged: view({ state: "MERGED" }),
    "no head": view({ headRefOid: "" }),
    "review of an older head": view({ reviews: [review(ready, { commit: { oid: "b" } })] }),
    "changes asked at the head": view({
      reviews: [review(ready), review("**Verdict: ❌ changes needed** — hq-1")],
    }),
    "a failed check": view({ statusCheckRollup: [{ ...green, conclusion: "FAILURE" }] }),
    "a running check": view({ statusCheckRollup: [{ ...green, status: "IN_PROGRESS" }] }),
    "no checks": view({ statusCheckRollup: [] }),
    "no merge label": view({ labels: [] }),
    "two merge labels": view({
      labels: [{ name: "merge: squash" }, { name: "merge: merge commit" }],
    }),
  };
  for (const [name, v] of Object.entries(bad)) {
    const r = mergeBy(w, { v });
    assert.ok(r.code === 1 || r.code === 3, `${name}: ${r.code} ${r.err}`);
    assert.deepEqual(r.merges, [], name);
  }
});

test("merge-by-order says when the merge fails, and does not merge what it cannot record", () => {
  const w = world([order()]);
  const failed = mergeBy(w, { env: { GH_MERGE_EXIT: "1" } });
  assert.equal(failed.code, 3, failed.err);
  assert.equal(failed.out, "");
  assert.deepEqual(
    logged(w).map((l) => l.result),
    ["merging", "failed"],
  );
  const v = world([order()]);
  writeFileSync(join(v.wh, ".wheelhouse"), "not a folder");
  const r = mergeBy(v);
  assert.equal(r.code, 3, r.err);
  assert.deepEqual(r.merges, []);
});

test("review-at-head counts only a collaborator's verdict line", () => {
  const w = world([order({ conditions: ["review-at-head"] })]);
  const code = (...reviews) => mergeBy(w, { args: [URL_, "--dry-run"], v: view({ reviews }) }).code;
  for (const authorAssociation of ["OWNER", "MEMBER", "COLLABORATOR"])
    assert.equal(code(review(ready, { authorAssociation })), 0, authorAssociation);
  // as GitHub returns a body typed in the browser
  assert.equal(code(review(`${ready}\r\n\r\nTests pass.`)), 0, "CRLF");
  for (const authorAssociation of ["NONE", "CONTRIBUTOR", "FIRST_TIME_CONTRIBUTOR", undefined])
    assert.equal(code(review(ready, { authorAssociation })), 1, `${authorAssociation}`);
  for (const body of [
    "Not ✅ ready to merge: tests fail",
    "**Verdict: not ✅ ready to merge**",
    `${ready} once the tests pass`,
    `Not yet. ${ready}`,
    `> ${ready}`,
    "✅ ready to merge",
    `**Verdict: ❌ changes needed**\n\n${ready}`,
  ])
    assert.equal(code(review(body)), 1, body);
  // an outsider's later review takes nothing away
  const outsider = review("**Verdict: ❌ no**", { authorAssociation: "NONE" });
  assert.equal(code(review(ready), outsider), 0);
});

test("the guard covers no merge, and names merge-by-order.sh", () => {
  const w = world([order()]);
  const refused = (r, name) => {
    assert.equal(r.code, 2, `${name}: ${r.err}`);
    assert.match(r.err, /guard outward refused.*merge-by-order\.sh/s, name);
  };
  refused(hook(w, "gh pr merge 12 -R acme/tool --squash"), "gh pr merge");
  refused(hook(w, `gh pr merge ${URL_} --merge`), "URL");
  refused(
    hook(w, "", {
      tool_name: "mcp__github__merge_pull_request",
      tool_input: { owner: "acme", repo: "tool", pullNumber: 12 },
    }),
    "MCP",
  );
  const script = hook(w, `bash ${merger} ${URL_} --dir ${w.wh}`);
  assert.equal(script.code, 0, script.err);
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
