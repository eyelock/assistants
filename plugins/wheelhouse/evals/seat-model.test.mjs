// A seat's model comes from the roster: its own tier word, else its group's default, or a per-vendor
// direct override, by add-seat's model.sh (ynh resolves a tier word); the starter-team templates carry
// the tiers (workers and watchers cheaper, designers, reviewers and dispatchers stronger); and
// the doctor warns about a seat with none. Each case runs the real scripts on a small roster.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const plugin = join(dirname(fileURLToPath(import.meta.url)), "..");
const modelSh = join(plugin, "skills", "add-seat", "scripts", "model.sh");
const checkSh = join(plugin, "skills", "doctor", "scripts", "check.sh");
const team = join(plugin, "skills", "add-seat", "assets", "starter-team");

const seat = (command, group, extra = {}) => ({
  name: command,
  group,
  command,
  harness: `harnesses/${command}`,
  mandate: "m",
  ...extra,
});

function withRoster(roster, fn) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-seat-model-"));
  try {
    mkdirSync(join(dir, ".agents", "skills", "roster", "assets"), { recursive: true });
    writeFileSync(
      join(dir, ".agents", "skills", "roster", "assets", "roster.json"),
      JSON.stringify(roster),
    );
    fn(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const model = (dir, ...args) =>
  spawnSync("bash", [modelSh, "--dir", dir, ...args], { encoding: "utf8" });

const roster = {
  models: {
    groups: { crew: "deep", workers: "balanced" },
  },
  seats: [
    seat("okafor", "workers"),
    seat("gore", "crew"),
    seat("quick", "workers", { model: "balanced", models: { claude: "haiku" } }),
    seat("tharg", "standing", { model: "deep" }),
    seat("dredd", "standing"),
  ],
};

test("a seat's value is its tier word, its group's, or its vendor override, and a tier needs no table", () => {
  withRoster(roster, (dir) => {
    assert.equal(model(dir, "--seat", "okafor").stdout.trim(), "balanced");
    assert.equal(model(dir, "--seat", "gore").stdout.trim(), "deep");
    assert.equal(model(dir, "--seat", "tharg").stdout.trim(), "deep");
    assert.equal(model(dir, "--seat", "quick").stdout.trim(), "haiku");
    assert.equal(model(dir, "--seat", "quick", "--vendor", "codex").stdout.trim(), "balanced");
    assert.equal(model(dir, "--seat", "gore", "--vendor", "codex").stdout.trim(), "deep");
    assert.equal(
      model(dir, "--seat", "okafor", "--format", "flag").stdout.trim(),
      "--model=balanced",
    );
  });
});

// A stand-in ynh that answers `ynh info <path> --format json` from <dir>/<basename of path>.json.
function withYnh(files, fn) {
  const dir = mkdtempSync(join(tmpdir(), "wheelhouse-ynh-"));
  try {
    for (const [name, body] of Object.entries(files)) {
      if (name === "version") writeFileSync(join(dir, "version.out"), JSON.stringify(body));
      else writeFileSync(join(dir, `${name}.json`), JSON.stringify(body));
    }
    const stub = join(dir, "ynh");
    writeFileSync(
      stub,
      `#!/usr/bin/env bash\nif [ "$1" = version ]; then cat "${dir}/version.out" 2>/dev/null || exit 1; exit 0; fi\nn=$(basename "$2"); [ "$n" = . ] && n=desk\nf="${dir}/$n.json"\n[ -f "$f" ] && cat "$f" || exit 1\n`,
      { mode: 0o755 },
    );
    fn({ ...process.env, PATH: `${dir}:${process.env.PATH}` });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test("model.sh json carries the model ynh resolves for the seat's harness, and null when ynh cannot say", () => {
  withRoster(roster, (dir) => {
    withYnh({ gore: { harness: { default_model: "opus", default_model_tier: "deep" } } }, (env) => {
      const r = spawnSync("bash", [modelSh, "--dir", dir, "--seat", "gore", "--format", "json"], {
        encoding: "utf8",
        env,
      });
      const j = JSON.parse(r.stdout);
      assert.equal(j.tier, "deep");
      assert.equal(j.model, "deep");
      assert.deepEqual(j.resolved, { model: "opus", tier: "deep" });
      const none = spawnSync(
        "bash",
        [modelSh, "--dir", dir, "--seat", "okafor", "--format", "json"],
        {
          encoding: "utf8",
          env,
        },
      );
      assert.equal(JSON.parse(none.stdout).resolved, null);
    });
  });
});

test("a seat with no tier or no place in the roster exits 4", () => {
  withRoster(roster, (dir) => {
    for (const args of [
      ["--seat", "dredd"],
      ["--seat", "nobody"],
    ]) {
      const r = model(dir, ...args);
      assert.equal(r.status, 4, args.join(" "));
      assert.equal(r.stdout, "");
      assert.match(r.stderr, /no model for seat/);
    }
  });
});

test("the starter team puts workers and watchers on the balanced tier, and designers, reviewers, verifiers and dispatchers on the stronger", () => {
  const tier = Object.fromEntries(
    readdirSync(team).map((f) => [
      f.replace(/\.md$/, ""),
      /^model:\s*(\S+)$/m.exec(readFileSync(join(team, f), "utf8"))?.[1],
    ]),
  );
  assert.deepEqual(tier, {
    "ci-watcher": "balanced",
    designer: "deep",
    dispatcher: "deep",
    "programme-manager": "deep",
    releaser: "balanced",
    reviewer: "deep",
    "specialist-worker": "balanced",
    verifier: "deep",
    worker: "balanced",
  });
});

test("the doctor warns about a seat with no model, and not when every seat has one", () => {
  const find = (dir) => {
    const r = spawnSync("bash", [checkSh, "--dir", dir], { encoding: "utf8" });
    return JSON.parse(r.stdout).checks.find((c) => c.name === "seat models");
  };
  withRoster(roster, (dir) => {
    const c = find(dir);
    assert.equal(c.ok, false);
    assert.equal(c.level, "warn");
    assert.match(c.detail, /dredd/);
    assert.doesNotMatch(c.detail, /okafor|gore|quick|tharg/);
  });
  withRoster({ ...roster, seats: roster.seats.filter((s) => s.command !== "dredd") }, (dir) => {
    assert.equal(find(dir).ok, true);
  });
});

test("the verifier is an optional standing role on the desk's seating, with a verify focus, and resolves to the deep tier", () => {
  const text = readFileSync(join(team, "verifier.md"), "utf8");
  const front = /^---\n([\s\S]*?)\n---/.exec(text)[1];
  for (const line of [
    "group: standing",
    "model: deep",
    "focus: verify",
    "seated-by: desk",
    "optional: true",
  ]) {
    assert.match(front, new RegExp(`^${line}$`, "m"));
  }
  assert.match(text, /^\*\*Mandate:\*\*/m);
  assert.match(text, /^\*\*Focus prompt:\*\*/m);
  assert.match(text, /^## Ask$/m);
  withRoster(
    {
      models: { groups: { standing: "deep" } },
      seats: [seat("may", "standing", { model: "deep" })],
    },
    (dir) => {
      assert.equal(model(dir, "--seat", "may").stdout.trim(), "deep");
    },
  );
});

const driftCheck = (dir, env, name = "model drift") => {
  const r = spawnSync("bash", [checkSh, "--dir", dir], { encoding: "utf8", env });
  return JSON.parse(r.stdout).checks.find((c) => c.name === name);
};

const tiered = {
  models: { groups: { crew: "deep", workers: "balanced" } },
  seats: [
    seat("okafor", "workers"),
    seat("gore", "crew"),
    seat("quick", "workers", { models: { claude: "haiku" } }),
    seat("desk", "desk", { harness: "." }),
  ],
};
const resolvesAs = (m, tier) => ({
  harness: { default_model: m, default_model_tier: tier, delegates_to: [] },
});

test("the doctor's model drift check passes when each harness resolves to the roster's tier or override", () => {
  withRoster({ ...tiered }, (dir) => {
    withYnh(
      {
        okafor: resolvesAs("sonnet", "balanced"),
        gore: resolvesAs("opus", "deep"),
        quick: resolvesAs("haiku"),
        desk: {
          harness: {
            default_model: "opus",
            default_model_tier: "deep",
            delegates_to: [
              { path: "harnesses/gore", model: "opus", model_tier: "deep", model_from: "entry" },
            ],
          },
        },
      },
      (env) => {
        const c = driftCheck(dir, env);
        assert.equal(c.ok, true, c.detail);
      },
    );
  });
});

test("the doctor warns when a harness's default_model, or the desk's delegates_to entry, resolves to a different tier than the roster names", () => {
  withRoster({ ...tiered }, (dir) => {
    withYnh(
      {
        okafor: resolvesAs("haiku", "fast"),
        gore: resolvesAs("opus", "deep"),
        quick: resolvesAs("sonnet"),
        desk: {
          harness: {
            default_model: "opus",
            default_model_tier: "deep",
            delegates_to: [
              {
                path: "harnesses/gore",
                model: "sonnet",
                model_tier: "balanced",
                model_from: "entry",
              },
            ],
          },
        },
      },
      (env) => {
        const c = driftCheck(dir, env);
        assert.equal(c.ok, false);
        assert.equal(c.level, "warn");
        assert.match(c.detail, /okafor\(roster balanced, harness fast\)/);
        assert.match(c.detail, /quick\(roster haiku, harness sonnet\)/);
        assert.match(c.detail, /desk>gore\(roster deep, harness balanced\)/);
        assert.doesNotMatch(c.detail, / gore\(/);
      },
    );
  });
});

test("the doctor warns when a seat's tier is unmapped for its vendor, which ynh returns as the word named", () => {
  withRoster({ ...tiered }, (dir) => {
    withYnh(
      {
        okafor: { harness: { default_model: "balanced", delegates_to: [] } },
        gore: resolvesAs("opus", "deep"),
        quick: resolvesAs("haiku"),
        desk: resolvesAs("opus", "deep"),
      },
      (env) => {
        const c = driftCheck(dir, env);
        assert.equal(c.ok, false);
        assert.match(c.detail, /no model on their vendor.*okafor\(balanced\)/);
        assert.doesNotMatch(c.detail, /different model tier/);
      },
    );
  });
});

test("the doctor flags a roster that still names models.tiers", () => {
  withRoster(
    { ...tiered, models: { ...tiered.models, tiers: { deep: { claude: "opus" } } } },
    (dir) => {
      const c = driftCheck(dir, process.env, "roster model tiers");
      assert.equal(c.ok, false);
      assert.equal(c.level, "warn");
      assert.match(c.detail, /models\.tiers/);
      assert.match(c.fix ?? c.hint ?? JSON.stringify(c), /balanced/);
    },
  );
  withRoster({ ...tiered }, (dir) => {
    assert.equal(driftCheck(dir, process.env, "roster model tiers").ok, true);
  });
});

test("the doctor warns when the installed ynh predates model tiers, and is silent when it cannot say", () => {
  withRoster({ ...tiered }, (dir) => {
    withYnh({ version: { capabilities: "0.12.0" } }, (env) => {
      const c = driftCheck(dir, env, "ynh model tiers");
      assert.equal(c.ok, false);
      assert.match(c.detail, /predates model tiers/);
      assert.match(JSON.stringify(c), /v0\.20\.0/);
    });
    withYnh({ version: { capabilities: "0.13.0" } }, (env) => {
      assert.equal(driftCheck(dir, env, "ynh model tiers").ok, true);
    });
    withYnh({}, (env) => {
      assert.equal(driftCheck(dir, env, "ynh model tiers"), undefined);
    });
  });
});
