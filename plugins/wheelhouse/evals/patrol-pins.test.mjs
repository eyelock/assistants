// patrol.sh reports a pin bump due: harness manifests include a GitHub repository pinned to
// a release commit, and the repository has a newer release. Each case runs the real patrol.sh in a
// scratch Wheelhouse with a gh stub (quiet) and a git stub that answers `git ls-remote --tags` from a
// file the test writes; every other git command goes to the real git. patrol.sh runs patrol-pins.sh,
// which does the pin reading; the last case runs patrol-pins.sh by itself.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const patrolSh = join(plugin, "skills", "patrol", "scripts", "patrol.sh");
const pinsSh = join(plugin, "skills", "patrol", "scripts", "patrol-pins.sh");

const sha = (c) => c.repeat(40);
const A = sha("a");
const B = sha("b");
const C = sha("c");

const ghStub = `#!/bin/sh
case "$1 $2" in
  "pr list"|"issue list"|"run list") echo '[]' ;;
  "repo view") echo main ;;
  *) echo "gh stub: unexpected $*" >&2; exit 1 ;;
esac
`;

// git: `ls-remote --tags <url>` prints $TAGS_DIR/<last path segment> (fails for a file named *.fail,
// and logs each call to $GIT_LOG); anything else runs the real git.
const gitStub = (realGit) => `#!/bin/sh
if [ "$1 $2" = "ls-remote --tags" ]; then
  printf '%s\\n' "$3" >> "$GIT_LOG"
  name=$(basename "$3")
  [ -f "$TAGS_DIR/$name.fail" ] && { echo "fatal: repository not found" >&2; exit 128; }
  cat "$TAGS_DIR/$name" 2>/dev/null
  exit 0
fi
exec ${realGit} "$@"
`;

const manifest = (includes) => JSON.stringify({ name: "x", includes }, null, 2);
const inc = (repo, ref) => ({ git: `https://github.com/${repo}`, ref });
const tag = (commit, name) => `${commit}\trefs/tags/${name}`;

function harness() {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-pins-"));
  mkdirSync(join(dir, "bin"));
  mkdirSync(join(dir, "tags"));
  const realGit = spawnSync("sh", ["-c", "command -v git"], { encoding: "utf8" }).stdout.trim();
  writeFileSync(join(dir, "bin", "gh"), ghStub);
  writeFileSync(join(dir, "bin", "git"), gitStub(realGit));
  chmodSync(join(dir, "bin", "gh"), 0o755);
  chmodSync(join(dir, "bin", "git"), 0o755);
  const wh = join(dir, "wh");
  mkdirSync(join(wh, ".agents", "harness"), { recursive: true });
  const seat = (name, includes) => {
    const d = join(wh, "harnesses", name, ".agents", "harness");
    mkdirSync(d, { recursive: true });
    writeFileSync(join(d, "plugin.json"), manifest(includes));
  };
  return {
    dir,
    wh,
    desk: (includes) =>
      writeFileSync(join(wh, ".agents", "harness", "plugin.json"), manifest(includes)),
    seat,
    tags: (name, lines) => writeFileSync(join(dir, "tags", name), `${lines.join("\n")}\n`),
    fail: (name) => writeFileSync(join(dir, "tags", `${name}.fail`), ""),
    patrol: (args = []) => {
      const out = spawnSync(
        "bash",
        [patrolSh, "--repo", "example/widget", "--no-sensors", ...args],
        {
          cwd: wh,
          encoding: "utf8",
          env: {
            ...process.env,
            PATH: `${join(dir, "bin")}:${process.env.PATH}`,
            TAGS_DIR: join(dir, "tags"),
            GIT_LOG: join(dir, "git.log"),
            WHEELHOUSE_REPOS: "",
          },
        },
      );
      let json = null;
      try {
        json = JSON.parse(out.stdout);
      } catch {}
      return { ...out, json };
    },
    pins: (out) => out.json.filter((c) => c.kind === "pin-bump-due"),
    done: () => rmSync(dir, { recursive: true, force: true }),
  };
}

test("a release newer than a seat's pin is a pin bump due, shown once, and again if it comes due again", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", B)]);
    h.seat("hynde", [inc("example/tool", A), inc("example/tool", B)]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(B, "v1.1.0"), tag(C, "v1.2.0")]);
    const first = h.patrol();
    assert.equal(first.status, 0, first.stderr);
    const due = h.pins(first).sort((x, y) => x.pinned.localeCompare(y.pinned));
    assert.deepEqual(
      due.map((c) => [c.repo, c.pinned, c.pinned_tag, c.tag, c.commit, c.seats]),
      [
        ["example/tool", A, "v1.0.0", "v1.2.0", C, ["hynde"]],
        ["example/tool", B, "v1.1.0", "v1.2.0", C, ["desk", "hynde"]],
      ],
      "one entry for each include URL and pin, whatever seats hold it",
    );
    assert.equal(due[0].title, "Bump example/tool pin to v1.2.0");
    assert.equal(due[0].url, "https://github.com/example/tool");
    assert.deepEqual(due[0].manifests, ["harnesses/hynde/.agents/harness/plugin.json"]);
    assert.deepEqual(due[1].manifests, [
      ".agents/harness/plugin.json",
      "harnesses/hynde/.agents/harness/plugin.json",
    ]);

    assert.deepEqual(h.pins(h.patrol()), [], "the same tag does not show again");

    h.tags("tool", [tag(A, "v1.0.0"), tag(B, "v1.1.0"), tag(C, "v1.2.0"), tag(sha("d"), "v1.3.0")]);
    assert.equal(h.pins(h.patrol()).length, 2, "a newer tag shows");
  } finally {
    h.done();
  }
});

test("a pin at the latest release, and one at no release, are not due", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", C), inc("example/other", A)]);
    h.seat("hynde", [inc("example/tool", sha("e"))]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(C, "v1.2.0")]);
    h.tags("other", [tag(B, "v2.0.0")]);
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(out.json, []);
  } finally {
    h.done();
  }
});

test("an annotated tag's commit is its peeled one; pre-releases and other tag families don't count", () => {
  const h = harness();
  try {
    h.desk([inc("example/mono", A)]);
    h.tags("mono", [
      `${sha("1")}\trefs/tags/@x/core@1.0.0`,
      `${A}\trefs/tags/@x/core@1.0.0^{}`,
      tag(sha("2"), "@x/core@2.0.0-rc.1"),
      tag(sha("3"), "@x/other@9.0.0"),
    ]);
    assert.deepEqual(h.patrol().json, [], "only an rc and another package are newer");
    h.tags("mono", [
      `${sha("1")}\trefs/tags/@x/core@1.0.0`,
      `${A}\trefs/tags/@x/core@1.0.0^{}`,
      `${sha("4")}\trefs/tags/@x/core@1.1.0`,
      `${B}\trefs/tags/@x/core@1.1.0^{}`,
      tag(sha("3"), "@x/other@9.0.0"),
    ]);
    const due = h.pins(h.patrol());
    assert.deepEqual(
      due.map((c) => [c.pinned_tag, c.tag, c.commit]),
      [["@x/core@1.0.0", "@x/core@1.1.0", B]],
    );
  } finally {
    h.done();
  }
});

test("an include pinned to a branch or a tag name is skipped, and so is a repository outside GitHub", () => {
  const h = harness();
  try {
    h.desk([
      inc("example/tool", "develop"),
      inc("example/tool", "v1.0.0"),
      { git: "https://example.com/example/tool", ref: A },
      { path: "../.." },
    ]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(C, "v2.0.0")]);
    const out = h.patrol();
    assert.equal(out.status, 0, out.stderr);
    assert.deepEqual(out.json, []);
    let log = "";
    try {
      log = readFileSync(join(h.dir, "git.log"), "utf8");
    } catch {}
    assert.equal(log, "", "no repository was read");
  } finally {
    h.done();
  }
});

test("a repository is read once however many seats pin it, and --dry-run does not mark a bump as reported", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", A)]);
    h.seat("hynde", [inc("example/tool", A)]);
    h.seat("weller", [inc("example/tool", A)]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(C, "v1.1.0")]);
    assert.equal(h.pins(h.patrol(["--dry-run"])).length, 1);
    assert.equal(h.pins(h.patrol(["--dry-run"])).length, 1, "a dry run reports again");
    assert.equal(
      readFileSync(join(h.dir, "git.log"), "utf8").trim().split("\n").length,
      2,
      "one read for each run",
    );
    assert.equal(h.pins(h.patrol()).length, 1);
    assert.equal(h.pins(h.patrol()).length, 0);
  } finally {
    h.done();
  }
});

test("a repository git cannot read is an error, exit 3, once for the repository; its reported bumps are kept", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", A)]);
    h.seat("hynde", [inc("example/tool", A)]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(C, "v1.1.0")]);
    assert.equal(h.pins(h.patrol()).length, 1);
    h.fail("tool");
    const out = h.patrol();
    assert.equal(out.status, 3);
    assert.deepEqual(
      out.json.map((c) => [c.kind, c.repo]),
      [["error", "example/tool"]],
    );
    assert.match(out.json[0].detail, /ls-remote/);
    rmSync(join(h.dir, "tags", "tool.fail"));
    assert.deepEqual(h.patrol().json, [], "what was reported before the outage stays reported");
  } finally {
    h.done();
  }
});

test("patrol-pins.sh run by itself prints one grouped line for each include URL and pin, nothing when none is behind", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", A)]);
    h.seat("hynde", [inc("example/tool", A)]);
    h.seat("weller", [inc("example/tool", A)]);
    h.tags("tool", [tag(A, "v1.0.0"), tag(C, "v1.1.0")]);
    const run = () =>
      spawnSync("bash", [pinsSh], {
        cwd: h.wh,
        encoding: "utf8",
        env: {
          ...process.env,
          PATH: `${join(h.dir, "bin")}:${process.env.PATH}`,
          TAGS_DIR: join(h.dir, "tags"),
          GIT_LOG: join(h.dir, "git.log"),
        },
      });
    const r = run();
    assert.equal(r.status, 0, r.stderr);
    const lines = r.stdout
      .split("\n")
      .filter(Boolean)
      .map((l) => JSON.parse(l));
    assert.equal(lines.length, 1, "three seats, one pin, one entry");
    assert.deepEqual(lines[0].seats, ["desk", "hynde", "weller"]);
    assert.equal(lines[0].manifests.length, 3);
    h.tags("tool", [tag(A, "v1.0.0")]);
    assert.equal(run().stdout, "");
  } finally {
    h.done();
  }
});

test("a develop-commit pin is due once a release at or above the exception's version exists, and not before; with no setting it is skipped", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", C)]);
    h.tags("tool", [tag(A, "v0.5.0"), tag(B, "v0.6.0")]);
    assert.deepEqual(h.pins(h.patrol()), [], "no setting: skipped, as before");

    writeFileSync(
      join(h.wh, "wheelhouse.json"),
      JSON.stringify({ pin_exceptions: { "example/tool": { from: "0.6.0" } } }),
    );
    h.tags("tool", [tag(A, "v0.5.0")]);
    assert.deepEqual(h.pins(h.patrol()), [], "the set release has not shipped yet");

    h.tags("tool", [tag(A, "v0.5.0"), tag(B, "v0.6.0")]);
    const due = h.pins(h.patrol());
    assert.deepEqual(
      due.map((c) => [c.repo, c.pinned, c.pinned_tag, c.tag, c.commit, c.seats]),
      [["example/tool", C, "", "v0.6.0", B, ["desk"]]],
    );
    assert.equal(due[0].title, "Bump example/tool pin to v0.6.0");
    assert.deepEqual(h.pins(h.patrol()), [], "shown once");
  } finally {
    h.done();
  }
});

test("a pin exception names its tag family, and covers only its own repository", () => {
  const h = harness();
  try {
    h.desk([inc("example/tool", C), inc("example/other", C)]);
    h.tags("tool", [tag(A, "v9.0.0"), tag(B, "@scope/tool@0.6.0")]);
    h.tags("other", [tag(A, "v0.6.0")]);
    writeFileSync(
      join(h.wh, "wheelhouse.json"),
      JSON.stringify({
        pin_exceptions: { "example/tool": { prefix: "@scope/tool@", from: "0.6.0" } },
      }),
    );
    const due = h.pins(h.patrol());
    assert.deepEqual(
      due.map((c) => [c.repo, c.tag]),
      [["example/tool", "@scope/tool@0.6.0"]],
      "another family's v9.0.0 and another repository's release do not end it",
    );
  } finally {
    h.done();
  }
});

test("a malformed pin_exceptions is a wheelhouse.json problem", () => {
  const h = harness();
  try {
    writeFileSync(
      join(h.wh, "wheelhouse.json"),
      JSON.stringify({ pin_exceptions: { "example/tool": { from: "soon" } } }),
    );
    const r = spawnSync(
      "bash",
      [
        "-c",
        `. "${plugin}/skills/work-graph/scripts/wheelhouse-lib.sh"; wl_conf_problems "${h.wh}"`,
      ],
      { encoding: "utf8" },
    );
    assert.notEqual(r.status, 0);
    assert.match(r.stdout, /pin_exceptions: must map each repository/);
  } finally {
    h.done();
  }
});
