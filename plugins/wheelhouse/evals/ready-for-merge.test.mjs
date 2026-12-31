// ready-for-merge.sh: after a review's verdict, label the pull request, take it out of draft and write the
// verdict as a note on the work bead (no merge bead). gh and bd are stand-ins that log their calls: nothing here touches a real pull
// request or work graph. The merge methods and their labels are read from wheelhouse.json's merge_labels.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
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

const scripts = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "skills",
  "work-graph",
  "scripts",
);
const url = "https://github.com/example/widget/pull/129";

const bdStub = `#!/bin/sh
echo "bd $*" >>"$LOG"
if [ "$1" = list ]; then echo "\${BD_LIST:-[]}"; fi
if [ "$1" = show ]; then case "$PWD" in */wh) ;; *) echo "Error: no beads database found" >&2; exit 1 ;; esac; if [ -n "\${BD_SHOW:-}" ]; then printf '%s\\n' "$BD_SHOW"; else echo '[{"id":"w-1","notes":"PR: https://github.com/example/widget/pull/129"}]'; fi; fi
exit 0
`;
const ghStub = `#!/bin/sh
echo "gh $*" >>"$LOG"
[ "$1 $2" = "label list" ] && printf '%s\\n' "\${GH_LABELS-merge: squash
merge: merge commit}"
[ "$1 $2" = "pr view" ] && echo "\${GH_STATE:-OPEN true abc1234}"
[ "$1 $2" = "pr edit" ] && [ -n "\${GH_EDIT_FAIL:-}" ] && exit 1
exit 0
`;
const inboxStub = `#!/bin/sh
echo "inbox $*" >>"$LOG"
echo '{"id":"x-1"}'
`;

// Runs the script in a scratch copy; returns {status, out, log}.
const run = (args, { env = {}, conf, from = "hannett" } = {}) => {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-rfm-"));
  try {
    mkdirSync(join(dir, "bin"));
    mkdirSync(join(dir, "wh", "scripts"), { recursive: true });
    for (const f of ["ready-for-merge.sh", "wheelhouse-lib.sh"])
      copyFileSync(join(scripts, f), join(dir, "wh", "scripts", f));
    for (const [where, name, body] of [
      ["bin", "bd", bdStub],
      ["bin", "gh", ghStub],
      ["wh/scripts", "inbox.sh", inboxStub],
    ]) {
      writeFileSync(join(dir, where, name), body);
      chmodSync(join(dir, where, name), 0o755);
    }
    if (conf) writeFileSync(join(dir, "wh", "wheelhouse.json"), JSON.stringify(conf));
    const log = join(dir, "log");
    writeFileSync(log, "");
    const r = spawnSync(
      "bash",
      [
        join(dir, "wh", "scripts", "ready-for-merge.sh"),
        "--dir",
        join(dir, "wh"),
        ...(from ? ["--from", from] : []),
        ...args,
      ],
      {
        encoding: "utf8",
        env: {
          ...process.env,
          BEADS_ACTOR: "",
          ...env,
          LOG: log,
          PATH: `${join(dir, "bin")}:${process.env.PATH}`,
        },
      },
    );
    return {
      status: r.status,
      out: r.stdout + r.stderr,
      log: readFileSync(log, "utf8"),
    };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
};
const base = ["--url", url, "--bead", "w-1"];

test("a draft pull request is labelled, readied and its merge bead filed, in that order", () => {
  const r = run([...base, "--method", "squash"]);
  assert.equal(r.status, 0, r.out);
  assert.match(r.log, new RegExp(`^gh pr edit ${url} --add-label merge: squash$`, "m"));
  assert.match(r.log, new RegExp(`^gh pr ready ${url}$`, "m"));
  assert.match(r.log, /^bd note w-1 review abc1234 ✅ merge:squash --actor hannett$/m);
  assert.ok(r.log.indexOf("gh pr ready") < r.log.indexOf("bd note"));
  assert.doesNotMatch(r.log, /pr merge|^inbox |bd create/m);
  assert.deepEqual(JSON.parse(r.out), { bead: "w-1", note: "review abc1234 ✅ merge:squash" });
});

test("a ready pull request is not readied again", () => {
  const r = run([...base, "--method", "merge commit"], {
    env: { GH_STATE: "OPEN false abc1234" },
  });
  assert.equal(r.status, 0, r.out);
  assert.doesNotMatch(r.log, /gh pr ready/);
  assert.match(r.log, /merge: merge commit/);
});

test("an open merge bead refuses, changing nothing", () => {
  const r = run([...base, "--method", "squash"], {
    env: { BD_LIST: '[{"id":"ynw-etiy"}]' },
  });
  assert.equal(r.status, 1);
  assert.match(r.out, /ynw-etiy/);
  assert.doesNotMatch(r.log, /gh pr (edit|ready)|^bd note /m);
});

test("a merged or closed pull request is refused", () => {
  for (const state of ["MERGED false abc1234", "CLOSED false abc1234"]) {
    const r = run([...base, "--method", "squash"], {
      env: { GH_STATE: state },
    });
    assert.equal(r.status, 1, state);
    assert.doesNotMatch(r.log, /^bd note /m);
  }
});

test("a second ✅ at the same head is refused, but a moved head is written", () => {
  const show = (head) =>
    JSON.stringify([{ id: "w-1", notes: `PR: ${url}\nreview ${head} ✅ merge:squash` }]);
  const same = run([...base, "--method", "squash"], { env: { BD_SHOW: show("abc1234") } });
  assert.equal(same.status, 1, same.out);
  assert.match(same.out, /not written twice/);
  assert.doesNotMatch(same.log, /gh pr (edit|ready)|^bd note /m);
  const moved = run([...base, "--method", "squash"], { env: { BD_SHOW: show("0000000") } });
  assert.equal(moved.status, 0, moved.out);
  assert.match(moved.log, /^bd note w-1 review abc1234 ✅/m);
  const fixed = JSON.stringify([{ id: "w-1", notes: "review abc1234 ❌ fixes:x-2" }]);
  assert.equal(run([...base, "--method", "squash"], { env: { BD_SHOW: fixed } }).status, 0);
});

test("a back-merge's ✅ on the release bead names its own pull request", () => {
  const release = "https://github.com/example/widget/pull/127";
  const show = JSON.stringify([
    { id: "w-1", notes: `PR: ${release}\nreview 0000000 ✅ merge:merge commit` },
  ]);
  const r = run([...base, "--method", "merge commit"], { env: { BD_SHOW: show } });
  assert.equal(r.status, 0, r.out);
  assert.deepEqual(JSON.parse(r.out), {
    bead: "w-1",
    note: `PR: ${url}\nreview abc1234 ✅ merge:merge commit`,
  });
  assert.match(
    r.log,
    new RegExp(
      `^bd note w-1 PR: ${url}\nreview abc1234 ✅ merge:merge commit --actor hannett$`,
      "m",
    ),
  );
});

test("a missing argument, an unknown method or a bad URL is refused", () => {
  assert.equal(run(base).status, 1, "no --method");
  assert.equal(run([...base, "--method", "rebase"]).status, 1, "rebase");
  assert.equal(run(["--url", url, "--method", "squash"]).status, 1, "no --bead");
  assert.equal(run(["--url", "not-a-url", "--bead", "w-1", "--method", "squash"]).status, 1);
});

test("a failed label stops before the bead is filed", () => {
  const r = run([...base, "--method", "squash"], {
    env: { GH_EDIT_FAIL: "1" },
  });
  assert.equal(r.status, 3);
  assert.doesNotMatch(r.log, /^bd note /m);
});

test("a missing label refuses, pointing at labels.tf, and never creates one", () => {
  const r = run([...base, "--method", "squash"], { env: { GH_LABELS: "bug" } });
  assert.equal(r.status, 1);
  assert.match(r.out, /labels\.tf/);
  assert.doesNotMatch(r.log, /gh pr (edit|ready)|^bd note |label create/m);
});

test("merge_labels in wheelhouse.json sets the methods and their labels", () => {
  const conf = { merge_labels: { rebase: "land: rebase" } };
  const ok = run([...base, "--method", "rebase"], {
    conf,
    env: { GH_LABELS: "land: rebase" },
  });
  assert.equal(ok.status, 0, ok.out);
  assert.match(ok.log, /--add-label land: rebase/);
  const no = run([...base, "--method", "squash"], { conf });
  assert.equal(no.status, 1);
  assert.match(no.out, /'rebase'/);
});

test("with no --from and no BEADS_ACTOR it refuses before any gh call", () => {
  const r = run([...base, "--method", "squash"], { from: "" });
  assert.equal(r.status, 1, r.out);
  assert.match(r.out, /--from <seat>, or set BEADS_ACTOR/);
  assert.doesNotMatch(r.log, /gh /);
  assert.doesNotMatch(r.log, /pr edit|pr ready/);
});

test("BEADS_ACTOR stands in for --from", () => {
  const r = run([...base, "--method", "squash"], { from: "", env: { BEADS_ACTOR: "rev" } });
  assert.equal(r.status, 0, r.out);
  assert.match(r.log, /^bd note w-1 .* --actor rev$/m);
});
