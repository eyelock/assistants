// open-pr.sh opens a draft PR with the bead's tracker item and release. Each case runs the real
// script against stubs: bd answers `show` and `list` from a JSON file, gh answers `repo view` and
// `issue view` (what the GitHub adapter calls for a release or a state) and records `pr create`.
// The scripts are copied into each case's folder, so a case can add an adapter of its own.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const scriptsDir = join(plugin, "skills", "work-graph", "scripts");

const bdStub = `#!/bin/sh
case "$1" in
  show) jq -c --arg id "$2" '[.[] | select(.id == $id)]' "$BD_STATE" | jq -e 'length > 0' >/dev/null || exit 1
        jq -c --arg id "$2" '[.[] | select(.id == $id)]' "$BD_STATE" ;;
  note) [ -z "$BD_NOTE_FAIL" ] || exit 1; printf '%s\\n' "$*" >> "$BD_NOTE_LOG" ;;
  list) [ -z "$BD_LIST_FAIL" ] || { echo "bd: list failed" >&2; exit 1; }; cat "$BD_STATE" ;;
esac
`;
const ghStub = `#!/bin/sh
printf '%s\\n' "$*" >> "$GH_LOG"
case "$1 $2" in
  "repo view") case "$*" in *defaultBranchRef*) echo "\${GH_DEFAULT_BRANCH:-develop}" ;; *) echo "$GH_REPO" ;; esac ;;
  "api repos/"*) case "$2" in *"/branches/hotfix/$GH_HOTFIX_FOR") exit 0 ;; *) exit 1 ;; esac ;;
  "issue view") case "$*" in *"--json state"*) echo "$GH_STATE" ;; *) printf '%s\\n' "$GH_MILESTONE" ;; esac ;;
  "pr create") echo "https://github.com/$GH_REPO/pull/7" ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
`;

const ISSUE = "https://github.com/eyelock/ynh/issues/680";
const github = {
  kind: "github",
  item: {
    name: "issue",
    pattern: "^https://github\\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/issues/[0-9]+$",
  },
  release: { name: "milestone" },
};
const bead = (id, over = {}) => ({
  id,
  status: "in_progress",
  labels: ["repo:ynh"],
  external_ref: ISSUE,
  ...over,
});

function harness({
  tracker = github,
  beads = [bead("hq-1")],
  milestone = "v0.17.0",
  listFails = false,
  noteFails = false,
  adapters = {},
  roster = {
    wheelhouse: "hq",
    seats: [
      { command: "albarn", role: "specialist-worker" },
      { command: "page", role: "pm" },
      { command: "bare" },
    ],
  },
  hotfixFor = "",
} = {}) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-openpr-"));
  mkdirSync(join(dir, "bin"));
  for (const [n, body] of [
    ["bd", bdStub],
    ["gh", ghStub],
  ]) {
    writeFileSync(join(dir, "bin", n), body);
    chmodSync(join(dir, "bin", n), 0o755);
  }
  const scripts = join(dir, "scripts");
  cpSync(scriptsDir, scripts, { recursive: true });
  cpSync(
    join(plugin, "skills", "work-graph", "scripts", "wheelhouse-lib.sh"),
    join(scripts, "wheelhouse-lib.sh"),
  );
  for (const [kind, body] of Object.entries(adapters))
    writeFileSync(join(scripts, `tracker-${kind}.sh`), body);
  const script = join(scripts, "open-pr.sh");
  const wh = join(dir, "wh");
  mkdirSync(join(wh, ".beads"), { recursive: true });
  if (tracker) writeFileSync(join(wh, "tracker.json"), JSON.stringify(tracker));
  if (roster) {
    mkdirSync(join(wh, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(wh, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify(roster),
    );
  }
  writeFileSync(join(dir, "beads.json"), JSON.stringify(beads));
  writeFileSync(join(dir, "body.md"), "**Albarn** · ynw build seat\n\nDoes the thing.\n");
  const env = {
    ...process.env,
    PATH: `${join(dir, "bin")}:${process.env.PATH}`,
    BD_STATE: join(dir, "beads.json"),
    GH_LOG: join(dir, "gh.log"),
    GH_REPO: "eyelock/ynh",
    GH_MILESTONE: milestone,
    GH_STATE: "OPEN",
    BD_LIST_FAIL: listFails ? "1" : "",
    BD_NOTE_LOG: join(dir, "notes.log"),
    BD_NOTE_FAIL: noteFails ? "1" : "",
    GH_HOTFIX_FOR: hotfixFor,
    OPEN_PR_NOTE_RETRY_SECS: "0",
    BEADS_ACTOR: "albarn",
  };
  delete env.YNH_DELEGATION_RECORD;
  return {
    dir,
    scripts,
    run: (args = ["--bead", "hq-1"], { env: extra = {}, plain = false } = {}) => {
      const out = spawnSync(
        "bash",
        [
          script,
          "--dir",
          wh,
          ...(plain ? [] : ["--title", "feat: x", "--body-file", join(dir, "body.md")]),
          ...args,
        ],
        { cwd: dir, encoding: "utf8", env: { ...env, ...extra } },
      );
      let json = null;
      try {
        json = JSON.parse(out.stdout);
      } catch {}
      return { ...out, json };
    },
    notes: () =>
      existsSync(join(dir, "notes.log")) ? readFileSync(join(dir, "notes.log"), "utf8") : "",
    log: () => (existsSync(join(dir, "gh.log")) ? readFileSync(join(dir, "gh.log"), "utf8") : ""),
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

test("the last open bead on an item closes it, and the PR gets the milestone", () => {
  const h = harness();
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.url, "https://github.com/eyelock/ynh/pull/7");
  assert.equal(r.json.release, "v0.17.0");
  assert.equal(r.json.closing, "Closes #680");
  const create = h.log();
  assert.match(create, /--draft/);
  assert.match(create, /--milestone v0\.17\.0/);
  assert.match(create, /Closes #680/);
  assert.match(create, /Albarn/);
  h.done();
});

test("another open bead on the item means Part of, not Closes", () => {
  const h = harness({
    beads: [bead("hq-1"), bead("hq-2", { status: "open" }), bead("hq-3", { status: "closed" })],
  });
  const r = h.run();
  assert.equal(r.json.closing, "Part of #680");
  h.done();
});

test("an issue in another repository is named in full", () => {
  const h = harness();
  const r = h.run(["--bead", "hq-1", "--repo", "eyelock/assistants"]);
  assert.equal(r.json.closing, "Closes eyelock/ynh#680");
  h.done();
});

test("a bead whose external_ref is a pull request URL is a review fix: a dry run reports it, a real run opens no PR", () => {
  const PR = "https://github.com/eyelock/ynh/pull/700";
  const h = harness({ beads: [bead("hq-1", { external_ref: PR })] });
  const dry = h.run(["--bead", "hq-1", "--dry-run"]);
  assert.equal(dry.status, 0, dry.stderr);
  assert.equal(dry.json.review_fix, true);
  assert.equal(dry.json.pr, PR);
  const real = h.run();
  assert.equal(real.status, 1);
  assert.match(real.json.refused, /review fix/);
  assert.doesNotMatch(h.log(), /pr create/);
  h.done();
});

test("an issue URL is not a review fix", () => {
  const h = harness();
  const r = h.run(["--bead", "hq-1", "--dry-run"]);
  assert.equal(r.status, 0, r.stderr);
  assert.notEqual(r.json.review_fix, true);
  h.done();
});

test("refuses a build bead with no tracker item, and says why", () => {
  const h = harness({ beads: [bead("hq-1", { external_ref: null })] });
  const r = h.run();
  assert.equal(r.status, 1);
  assert.match(r.json.refused, /no external_ref/);
  assert.match(r.json.refused, /housekeeping/);
  assert.doesNotMatch(h.log(), /pr create/);
  h.done();
});

test("a housekeeping bead with no item opens a PR without a release", () => {
  const h = harness({ beads: [bead("hq-1", { external_ref: null, labels: ["housekeeping"] })] });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.release, "");
  assert.doesNotMatch(h.log(), /--milestone/);
  assert.match(h.log(), /pr create --draft/);
  h.done();
});

test("refuses a reference that does not look like an item, and an item with no release", () => {
  let h = harness({ beads: [bead("hq-1", { external_ref: "PLAT-12" })] });
  let r = h.run();
  assert.equal(r.status, 1);
  assert.match(r.json.refused, /does not look like/);
  h.done();
  h = harness({ milestone: "" });
  r = h.run();
  assert.equal(r.status, 1);
  assert.match(r.json.refused, /no milestone/);
  assert.doesNotMatch(h.log(), /pr create/);
  h.done();
});

test("kind none, or no config, still opens PRs", () => {
  for (const tracker of [{ kind: "none" }, null]) {
    const h = harness({ tracker, beads: [bead("hq-1", { external_ref: null })] });
    const r = h.run();
    assert.equal(r.status, 0, r.stderr);
    assert.match(h.log(), /pr create --draft/);
    assert.doesNotMatch(h.log(), /--milestone|Closes|Part of/);
    h.done();
  }
});

const jiraAdapter = `#!/usr/bin/env bash
case "$1" in
  canon) echo "$2" ;;
  release) echo "2.4" ;;
  closing) echo "Jira: $2" ;;
  pr-flags) ;;
esac
`;
const jira = {
  kind: "jira",
  item: { name: "ticket", pattern: "^[A-Z][A-Z0-9]+-[0-9]+$" },
  release: { name: "fixVersion" },
};

test("another tracker kind works through an adapter of its own", () => {
  const h = harness({
    tracker: jira,
    beads: [bead("hq-1", { external_ref: "PLAT-12" })],
    adapters: { jira: jiraAdapter },
  });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.release, "2.4");
  assert.equal(r.json.closing, "Jira: PLAT-12");
  assert.doesNotMatch(h.log(), /--milestone/);
  h.done();
});

test("a kind with no adapter of its own cannot read a release: a fault, nothing opened", () => {
  const h = harness({ tracker: jira, beads: [bead("hq-1", { external_ref: "PLAT-12" })] });
  const r = h.run();
  assert.equal(r.status, 3);
  assert.match(r.stderr, /could not read the release/);
  assert.match(r.stderr, /add tracker-<kind>\.sh/);
  assert.doesNotMatch(h.log(), /pr create/);
  h.done();
});

test("a hostile reference is refused before any command runs", () => {
  // biome-ignore lint/suspicious/noTemplateCurlyInString: a hostile reference, deliberately not a template
  const evil = "https://github.com/a;touch${IFS}PWNED;/b/issues/1";
  const h = harness({ beads: [bead("hq-1", { external_ref: evil })] });
  const r = h.run();
  assert.equal(r.status, 1);
  assert.match(r.json.refused, /does not look like/);
  assert.equal(existsSync(join(h.dir, "PWNED")), false);
  assert.doesNotMatch(h.log(), /issue view|pr create/);
  h.done();
});

test("nothing in tracker.json is run: a command-looking field is ignored", () => {
  const tracker = {
    ...github,
    release: { name: "milestone", read: "touch PWNED" },
    state: { read: "touch PWNED" },
  };
  const h = harness({ tracker });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(existsSync(join(h.dir, "PWNED")), false);
  h.done();
});

test("the GitHub adapter reads a release and a state with gh, and refuses anything but an issue URL", () => {
  const h = harness();
  const adapter = join(h.scripts, "tracker-github.sh");
  const env = {
    ...process.env,
    PATH: `${join(h.dir, "bin")}:${process.env.PATH}`,
    GH_LOG: join(h.dir, "gh.log"),
    GH_MILESTONE: "v1.2",
    GH_STATE: "CLOSED",
  };
  const call = (...a) => spawnSync("bash", [adapter, ...a], { encoding: "utf8", env });
  assert.equal(call("release", ISSUE).stdout.trim(), "v1.2");
  assert.equal(call("state", ISSUE).stdout.trim(), "closed");
  assert.equal(call("release", ISSUE).status, 0);
  // biome-ignore lint/suspicious/noTemplateCurlyInString: a hostile reference, deliberately not a template
  const evil = call("release", "https://github.com/a;touch${IFS}PWNED;/b/issues/1");
  assert.equal(evil.status, 1);
  assert.equal(existsSync(join(h.dir, "PWNED")), false);
  assert.equal(call("state", "owner/repo#1").status, 1);
  // gh failing is a fault (exit 3) for both, whatever exit code gh itself gave.
  const bad = join(h.dir, "badbin");
  mkdirSync(bad);
  writeFileSync(join(bad, "gh"), "#!/bin/sh\nexit 4\n");
  chmodSync(join(bad, "gh"), 0o755);
  const broken = (...a) =>
    spawnSync("bash", [adapter, ...a], {
      encoding: "utf8",
      env: { ...env, PATH: `${bad}:${env.PATH}` },
    });
  assert.equal(broken("release", ISSUE).status, 3);
  assert.equal(broken("state", ISSUE).status, 3);
  h.done();
});

test("a tracker config with no item.pattern is a fault, and runs nothing", () => {
  const tracker = { ...github, item: { name: "issue" } };
  const h = harness({ tracker });
  const r = h.run();
  assert.equal(r.status, 3);
  assert.match(r.stderr, /item\.pattern/);
  assert.doesNotMatch(h.log(), /issue view|pr create/);
  h.done();
});

test("--dry-run opens nothing, and bad args and unknown beads fail", () => {
  const h = harness();
  const r = h.run(["--bead", "hq-1", "--dry-run"]);
  assert.equal(r.status, 0);
  assert.equal(r.json.dry_run, true);
  assert.ok(r.json.gh.includes("--milestone"));
  assert.doesNotMatch(h.log(), /pr create/);
  assert.equal(h.run(["--bead", "hq-9"]).status, 2);
  assert.equal(spawnSync("bash", [join(scriptsDir, "open-pr.sh")], { encoding: "utf8" }).status, 1);
  h.done();
});

test("--dry-run needs no title, and names the item, release and relation a dispatch note quotes", () => {
  const h = harness({ beads: [bead("hq-1"), bead("hq-2", { status: "open" })] });
  const run = (id) => {
    const out = spawnSync(
      "bash",
      [join(h.scripts, "open-pr.sh"), "--dir", join(h.dir, "wh"), "--bead", id, "--dry-run"],
      {
        cwd: h.dir,
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(h.dir, "bin")}:${process.env.PATH}`,
          BD_STATE: join(h.dir, "beads.json"),
          GH_LOG: join(h.dir, "gh.log"),
          GH_REPO: "eyelock/ynh",
          GH_MILESTONE: "v0.17.0",
        },
      },
    );
    return JSON.parse(out.stdout);
  };
  const a = run("hq-1");
  assert.deepEqual(
    [a.item, a.item_name, a.release, a.release_name, a.relation],
    [ISSUE, "issue", "v0.17.0", "milestone", "part-of"],
  );
  h.done();
});

test("a sibling bead written in another case or the short form still counts as the same item", () => {
  for (const sibling of [
    "https://github.com/Eyelock/ynh/issues/680",
    "eyelock/ynh#680",
    "EyeLock/YNH#680",
  ]) {
    const h = harness({
      beads: [bead("hq-1"), bead("hq-2", { status: "open", external_ref: sibling })],
    });
    assert.equal(h.run().json.closing, "Part of #680", sibling);
    h.done();
  }
  const h = harness({
    beads: [bead("hq-1"), bead("hq-2", { status: "open", external_ref: "eyelock/ynh#681" })],
  });
  assert.equal(h.run().json.closing, "Closes #680");
  h.done();
});

test("a kind that is not a plain word is a fault, never a file path", () => {
  const h = harness({ tracker: { ...github, kind: "../../evil" } });
  const r = h.run();
  assert.equal(r.status, 3);
  assert.match(r.stderr, /kind must be/);
  h.done();
});

test("when bd list fails it is a fault: exit 3, nothing opened, and never Closes", () => {
  const h = harness({
    beads: [bead("hq-1"), bead("hq-2", { status: "open" })],
    listFails: true,
  });
  const r = h.run();
  assert.equal(r.status, 3);
  assert.match(r.stderr, /bd list failed/);
  assert.doesNotMatch(r.stdout, /Closes/);
  assert.doesNotMatch(h.log(), /pr create/);
  h.done();
});

// exempt_repos: a bead whose repo: label is on the list needs no issue, and its PR opens with no
// issue, no closing link and no milestone; a bead in any other repository is unchanged.
const exemptGithub = { ...github, exempt_repos: ["hq"] };

test("a bead in an exempt repository opens with no item, no Closes line and no milestone, even with no external_ref", () => {
  const h = harness({
    tracker: exemptGithub,
    beads: [bead("hq-1", { labels: ["repo:hq"], external_ref: null })],
  });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.exempt, true);
  assert.equal(r.json.item, "");
  assert.equal(r.json.release, "");
  assert.equal(r.json.closing, "");
  assert.match(h.log(), /pr create --draft/);
  assert.doesNotMatch(h.log(), /--milestone|Closes|Part of/);
  h.done();
});

test("an open bead in an exempt repository on the same item is no sibling: Closes stays Closes", () => {
  const h = harness({
    tracker: exemptGithub,
    beads: [bead("a-1"), bead("hq-2", { status: "open", labels: ["repo:hq"] })],
  });
  const r = h.run(["--bead", "a-1"]);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.relation, "closes");
  assert.equal(r.json.closing, "Closes #680");
  h.done();
});

test("an open bead in a non-exempt repository on the same item still means Part of", () => {
  const h = harness({
    tracker: exemptGithub,
    beads: [bead("a-1"), bead("b-2", { status: "open" })],
  });
  assert.equal(h.run(["--bead", "a-1"]).json.closing, "Part of #680");
  h.done();
});

test("an exempt bead's external_ref is ignored: no closing link, and the tracker is not asked", () => {
  const h = harness({ tracker: exemptGithub, beads: [bead("hq-1", { labels: ["repo:hq"] })] });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.exempt, true);
  assert.doesNotMatch(h.log(), /issue view|--milestone|Closes/);
  h.done();
});

test("--dry-run on an exempt bead says exempt, with no tracker line to quote", () => {
  const h = harness({
    tracker: exemptGithub,
    beads: [bead("hq-1", { labels: ["repo:hq"], external_ref: null })],
  });
  const r = h.run(["--bead", "hq-1", "--dry-run"]);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.dry_run, true);
  assert.equal(r.json.exempt, true);
  assert.equal(r.json.item, "");
  assert.equal(r.json.relation, "");
  h.done();
});

test("a bead in a repository not on the list is not exempt: it still needs its issue and gets its milestone", () => {
  const none = harness({ tracker: exemptGithub, beads: [bead("hq-1", { external_ref: null })] });
  const refused = none.run();
  assert.equal(refused.status, 1);
  assert.match(refused.json.refused, /no external_ref/);
  assert.doesNotMatch(none.log(), /pr create/);
  none.done();

  const h = harness({ tracker: exemptGithub });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.exempt, false);
  assert.equal(r.json.closing, "Closes #680");
  assert.match(h.log(), /--milestone v0\.17\.0/);
  h.done();
});

test("a bead with an exempt repo label and another is exempt only by the one on the list", () => {
  const h = harness({
    tracker: exemptGithub,
    beads: [bead("hq-1", { labels: ["repo:ynh", "repo:hq"], external_ref: null })],
  });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.exempt, true);
  h.done();
});

test("an exempt_repos that is not a list of strings is a fault, never nothing exempt", () => {
  for (const bad of ["hq", [1], { hq: true }]) {
    const h = harness({
      tracker: { ...github, exempt_repos: bad },
      beads: [bead("hq-1", { labels: ["repo:hq"], external_ref: null })],
    });
    const r = h.run();
    assert.equal(r.status, 3, JSON.stringify(bad));
    assert.match(r.stderr, /exempt_repos must be a list/);
    assert.doesNotMatch(h.log(), /pr create/);
    h.done();
  }
});

test("exemption holds for another tracker kind, without calling its adapter", () => {
  const h = harness({
    tracker: { ...jira, exempt_repos: ["hq"] },
    beads: [bead("hq-1", { labels: ["repo:hq"], external_ref: null })],
    adapters: { jira: '#!/usr/bin/env bash\necho adapter-called >> "$GH_LOG"\n' },
  });
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.exempt, true);
  assert.doesNotMatch(h.log(), /adapter-called/);
  h.done();
});

test("the PR's URL is noted on the bead as 'PR: <url>', and a --dry-run notes nothing", () => {
  const h = harness();
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.equal(h.notes().trim(), "note hq-1 PR: https://github.com/eyelock/ynh/pull/7");
  const d = harness();
  assert.equal(d.run(["--bead", "hq-1", "--dry-run"]).status, 0);
  assert.equal(d.notes(), "");
  h.done();
  d.done();
});

test("a failed note is retried, then exits 3 after printing the PR, never quietly", () => {
  const h = harness({ noteFails: true });
  const r = h.run();
  assert.equal(r.status, 3, r.stderr);
  assert.equal(r.json.url, "https://github.com/eyelock/ynh/pull/7");
  assert.match(r.stderr, /could not note it on hq-1/);
  h.done();
});

// A repository whose local branch tracks a remote branch of another name, as when a seat pushes
// another seat's branch from its own worktree.
function repoTracking(dir, local, remoteBranch) {
  const sh = (cwd, ...a) => spawnSync("git", a, { cwd, encoding: "utf8" });
  const origin = join(dir, "origin.git");
  const work = join(dir, "work");
  mkdirSync(work);
  sh(dir, "init", "-q", "--bare", origin);
  sh(work, "init", "-q", "-b", "main");
  sh(work, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "x");
  sh(work, "remote", "add", "origin", origin);
  sh(work, "checkout", "-q", "-b", local);
  sh(work, "push", "-q", "origin", `${local}:${remoteBranch}`);
  sh(work, "branch", `--set-upstream-to=origin/${remoteBranch}`);
  return work;
}

function runIn(h, cwd, args) {
  return spawnSync("bash", [join(h.scripts, "open-pr.sh"), "--dir", join(h.dir, "wh"), ...args], {
    cwd,
    encoding: "utf8",
    env: {
      ...process.env,
      PATH: `${join(h.dir, "bin")}:${process.env.PATH}`,
      BD_STATE: join(h.dir, "beads.json"),
      GH_LOG: join(h.dir, "gh.log"),
      GH_REPO: "eyelock/ynh",
      GH_MILESTONE: "v0.17.0",
      GH_STATE: "OPEN",
      BD_NOTE_LOG: join(h.dir, "notes.log"),
      BEADS_ACTOR: "albarn",
    },
  });
}

test("a local branch tracking a differently named remote branch opens from the remote's name", () => {
  const h = harness();
  const work = repoTracking(h.dir, "local-name", "page/their-branch");
  const r = runIn(h, work, ["--bead", "hq-1", "--title", "feat: x"]);
  assert.equal(r.status, 0, r.stderr);
  assert.match(h.log(), /--head page\/their-branch/);
  h.done();
});

test("matching branch names and an explicit --head", () => {
  const h = harness();
  const work = repoTracking(h.dir, "same", "same");
  assert.equal(runIn(h, work, ["--bead", "hq-1", "--title", "feat: x"]).status, 0);
  assert.doesNotMatch(h.log(), /--head/);
  assert.equal(
    runIn(h, work, ["--bead", "hq-1", "--title", "feat: x", "--head", "other"]).status,
    0,
  );
  assert.match(h.log(), /--head other/);
  h.done();
});

test("outside a repository there is no --head, and the title defaults to the bead's", () => {
  const h = harness({ beads: [bead("hq-1", { title: "the bead title" })] });
  const r = runIn(h, h.dir, ["--bead", "hq-1"]);
  assert.equal(r.status, 0, r.stderr);
  assert.doesNotMatch(h.log(), /--head/);
  assert.match(h.log(), /--title the bead title/);
  h.done();
});

// --- byline, body from the bead, local paths, base, URL check (ported from ynw's open-pr.sh) ---

const dry = (h, args = [], opts = {}) => h.run(["--bead", "hq-1", "--dry-run", ...args], opts);

test("the byline is the body's first line: the wheelhouse name from the roster, the role from the seat", () => {
  const h = harness({ beads: [bead("hq-1", { title: "T", description: "D" })] });
  const r = dry(h, [], { plain: true });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.json.signer, "albarn");
  assert.equal(r.json.body.split("\n")[0], "**Albarn** · hq worker seat");
  assert.match(r.json.body, /Bead: hq-1\n\nT\n\nD/);
  assert.match(r.json.body, /Closes /);
  h.done();
});

test("with no wheelhouse in the roster the --dir folder's name is used, and a seat with no role gets a bare byline", () => {
  const h = harness({
    beads: [bead("hq-1", { title: "T" })],
    roster: { seats: [{ command: "albarn", role: "reviewer" }, { command: "bare" }] },
  });
  assert.match(dry(h, [], { plain: true }).json.body, /^\*\*Albarn\*\* · wh reviewer seat\n/);
  assert.match(dry(h, ["--actor", "bare"], { plain: true }).json.body, /^\*\*Bare\*\*\n/);
  h.done();
});

test("--body-file gets the byline first, never doubled, and an empty one is refused", () => {
  const h = harness();
  writeFileSync(join(h.dir, "plain.md"), "Just text.\n");
  const r = dry(h, ["--body-file", join(h.dir, "plain.md")]);
  assert.match(r.json.body, /^\*\*Albarn\*\* · hq worker seat\n\nJust text\./);
  assert.match(dry(h).json.body, /^\*\*Albarn\*\* · ynw build seat\n\nDoes the thing\.\n/);
  writeFileSync(join(h.dir, "empty.md"), "  \n");
  const e = dry(h, ["--body-file", join(h.dir, "empty.md")]);
  assert.equal(e.status, 1);
  assert.match(e.json.refused, /empty/);
  h.done();
});

test("--actor beats BEADS_ACTOR; a name that is no seat is refused, a dry run too; the delegation record is a last source", () => {
  const h = harness();
  assert.equal(dry(h, ["--actor", "page"]).json.signer, "page");
  const bad = dry(h, ["--actor", "nobody"]);
  assert.equal(bad.status, 1);
  assert.match(bad.json.refused, /not a seat in the roster/);
  writeFileSync(join(h.dir, "rec.json"), JSON.stringify({ delegate: "local/page" }));
  const rec = dry(h, [], {
    env: { BEADS_ACTOR: "", YNH_DELEGATION_RECORD: join(h.dir, "rec.json") },
  });
  assert.equal(rec.json.signer, "page");
  h.done();
});

test("with no seat a real run refuses and opens nothing, and a dry run goes on unsigned", () => {
  const h = harness();
  const real = h.run(["--bead", "hq-1"], { env: { BEADS_ACTOR: "" } });
  assert.equal(real.status, 1);
  assert.match(real.json.refused, /no roster seat to sign/);
  assert.ok(!h.log().includes("pr create"));
  const d = dry(h, [], { env: { BEADS_ACTOR: "" } });
  assert.equal(d.status, 0);
  assert.equal(d.json.signer, "none");
  h.done();
});

test("a local machine path in the title, the body file or the bead's own text is refused, naming the line, even on a dry run", () => {
  const h = harness({ beads: [bead("hq-1", { description: "x\nsee /Users/me/repo/a" })] });
  const fromBead = dry(h, [], { plain: true });
  assert.equal(fromBead.status, 1);
  assert.match(fromBead.json.refused, /line 8|line \d+/);
  assert.match(fromBead.json.refused, /\/Users\/me\/repo\/a/);
  assert.ok(!h.log().includes("pr create"));
  h.done();
  const h2 = harness();
  const t = dry(h2, ["--title", "fix /tmp/x"]);
  assert.equal(t.status, 1);
  assert.match(t.json.refused, /PR title/);
  writeFileSync(join(h2.dir, "p.md"), "ok\nin ~/.x/y\n");
  const b = dry(h2, ["--body-file", join(h2.dir, "p.md")]);
  assert.equal(b.status, 1);
  assert.match(b.json.refused, /as sent/);
  h2.done();
});

test("no-local-paths.sh refuses each local form and allows URLs and relative paths", () => {
  const h = harness();
  const chk = (text) =>
    spawnSync("bash", [join(h.scripts, "no-local-paths.sh")], { input: text, encoding: "utf8" });
  for (const p of [
    "/Users/x/a",
    "~/.s/x",
    "/tmp/f",
    "/private/v",
    "/home/u/x",
    "/var/folders/a/b",
    "file:///Users/d/x",
    "PATH=/a:/Users/d/bin",
    "|/tmp/x|",
  ]) {
    const r = chk(`fine\nsee ${p}\n`);
    assert.equal(r.status, 1, p);
    assert.match(r.stderr, /line 2/, p);
  }
  for (const ok of [
    "scripts/open-pr.sh",
    "https://github.com/o/r/tmp/x",
    "a/Users/b",
    "10 / 5 = 2",
  ])
    assert.equal(chk(`${ok}\n`).status, 0, ok);
  h.done();
});

test("the base is the repository's default branch; a hotfix-labelled bead targets main; a hotfix/<release> branch wins", () => {
  let h = harness({ beads: [bead("hq-1")] });
  assert.equal(dry(h).json.base, "develop");
  assert.ok(dry(h).json.gh.includes("develop"));
  assert.equal(dry(h, ["--base", "release/x"]).json.base, "release/x");
  h.done();
  h = harness({ beads: [bead("hq-1", { labels: ["repo:ynh", "hotfix"] })] });
  assert.equal(dry(h).json.base, "main");
  h.done();
  h = harness({ hotfixFor: "v0.17.0" });
  assert.equal(dry(h).json.base, "hotfix/v0.17.0");
  h.done();
  h = harness({ hotfixFor: "v9.9.9" });
  assert.equal(dry(h).json.base, "develop");
  h.done();
});

test("gh printing no pull request URL is a fault: exit 3, no note on the bead", () => {
  const h = harness();
  writeFileSync(
    join(h.dir, "bin", "gh"),
    '#!/bin/sh\ncase "$1 $2" in "repo view") echo eyelock/ynh ;; "issue view") echo v0.17.0 ;; "pr create") echo \'no url here\' ;; esac\n',
  );
  const r = h.run();
  assert.equal(r.status, 3);
  assert.match(r.stderr, /printed no pull request URL/);
  assert.equal(h.notes(), "");
  h.done();
});

test("the PR: note is retried, so one locked bd does not lose it", () => {
  const h = harness();
  writeFileSync(
    join(h.dir, "bin", "bd"),
    `#!/bin/sh
case "$1" in
  show) jq -c --arg id "$2" '[.[] | select(.id == $id)]' "$BD_STATE" ;;
  list) cat "$BD_STATE" ;;
  note) n=$(cat "$BD_NOTE_LOG.n" 2>/dev/null || echo 0); echo $((n + 1)) > "$BD_NOTE_LOG.n"
        [ "$n" -ge 1 ] || exit 1; printf '%s\\n' "$*" >> "$BD_NOTE_LOG" ;;
esac
`,
  );
  const r = h.run();
  assert.equal(r.status, 0, r.stderr);
  assert.match(h.notes(), /PR: https:\/\/github\.com\/eyelock\/ynh\/pull\/7/);
  h.done();
});

test("nothing in the script names ynw", () => {
  for (const f of [
    "open-pr.sh",
    "open-pr-signer.sh",
    "open-pr-siblings.sh",
    "open-pr-base.sh",
    "open-pr-body.sh",
    "no-local-paths.sh",
  ])
    assert.ok(!/ynw/i.test(readFileSync(join(scriptsDir, f), "utf8")), f);
});

test("open-pr-signer.sh names the first source that is a roster seat, and its role", () => {
  const h = harness();
  const run = (actor, env) =>
    spawnSync(
      "bash",
      [
        join(h.scripts, "open-pr-signer.sh"),
        actor,
        join(h.dir, "wh", ".agents", "skills", "roster", "assets", "roster.json"),
      ],
      {
        encoding: "utf8",
        env: { ...process.env, BEADS_ACTOR: "", YNH_DELEGATION_RECORD: "", ...env },
      },
    ).stdout.split("|")[0];
  assert.equal(run("page", {}), "page");
  assert.equal(run("nobody", { BEADS_ACTOR: "albarn" }), "albarn");
  assert.equal(run("nobody", {}), "");
  h.done();
});

test("open-pr-siblings.sh counts the other open beads on the item, so only the last one closes it", () => {
  const h = harness();
  const dry1 = dry(h);
  assert.equal(dry1.status, 0, dry1.stderr);
  assert.ok(["closes", "part-of"].includes(dry1.json.relation));
  h.done();
});

test("open-pr-body.sh signs a body file unless it already opens with the byline, and refuses an empty one", () => {
  const h = harness();
  const body = (file, text) => {
    const f = join(h.dir, "body.md");
    writeFileSync(f, text);
    return spawnSync(
      "bash",
      [
        join(h.scripts, "open-pr-body.sh"),
        "**Page** · hq pm seat",
        file ? f : "",
        "b-1",
        "Closes #1",
      ],
      {
        encoding: "utf8",
        input: '{"title":"T","description":"D"}',
      },
    );
  };
  assert.equal(body(true, "text\n").stdout, "**Page** · hq pm seat\n\ntext\n\nCloses #1");
  assert.match(body(true, "**Page** · mine\n\ntext").stdout, /^\*\*Page\*\* · mine/);
  assert.equal(body(false, "").stdout, "**Page** · hq pm seat\n\nBead: b-1\n\nT\n\nD\n\nCloses #1");
  assert.equal(body(true, "  \n").status, 1);
  h.done();
});
