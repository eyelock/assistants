# OpenCode — Vendor Reference

> **Not a publishing target.** OpenCode has no plugin manifest, no marketplace and no Agent Plugins support. It is a
> *supported run target*: a harness is delivered to it as a config directory. Treat it as a run-directory vendor, not
> a plugin-distribution vendor.
>
> Provenance (2026-12-13, OpenCode **v2.5.1**, installed locally): items are tagged **[probe]** (observed with the
> local binary in an isolated config, `--standalone`, no model call, no login), **[docs]** (opencode.ai/v2/docs),
> or **[unverified]** (needs a model call, a login, or touching the user's shared background service). Nothing here
> was tested with a model. The seed was ynh's own OpenCode reference, written against v2.0.27; where this file
> disagrees with it, see "Where ynh's reference is stale" at the end.

## Documentation URLs

- Docs (2.x): https://opencode.ai/v2/docs — config, agents, skills, commands, mcp-servers, plugins, build/plugins,
  rules, permissions, cli, migrate-v1
- Changelog: https://opencode.ai/changelog
- Releases: https://github.com/anomalyco/opencode/releases (the repo is `anomalyco/opencode`, not `sst/opencode`)

## Versions: only 2.x

2.x is a different product line from 1.x: different launch model, config schema and plugin API. Brew formula
`opencode-v2` (`brew install anomalyco/tap/opencode-v2`); `opencode --version` prints `opencode v2.5.1` [probe].
Other installs [docs]: curl, npm, bun, pnpm, mise (needs 2026.10.9+ or it installs 1.x), AUR `opencode-beta`, Docker
`ghcr.io/anomalyco/opencode:2.x`. 1.x and 2.x are "no longer installed side by side by default" and the 2.x curl
installer replaces the 1.x binary [docs]. V1 plugins do not run in V2; V2 reads V1-shaped config and normalizes it
[docs]. A preview Rust client, `opencode-native`, bundles the 2.5.1 server but is not the `opencode` binary [docs].

## Config directory and precedence

- `OPENCODE_CONFIG_DIR` is honoured by a **standalone** server [probe]: `opencode debug paths` shows `config` =
  that directory. It is not mentioned in the docs; it is present in the binary alongside `OPENCODE_CONFIG`,
  `OPENCODE_CONFIG_CONTENT` and `OPENCODE_DISABLE_PROJECT_CONFIG` [probe: `strings`].
- From that directory the server loaded `agents/*.md`, `skills/<n>/SKILL.md`, `commands/*.md`, `plugins/*.ts`,
  `AGENTS.md` and `opencode.jsonc` [probe]. A project `.opencode/` loads alongside it [probe].
- Documented locations [docs]: global `~/.config/opencode/`; project `opencode.json(c)` or `.opencode/opencode.json(c)`
  searched from cwd to the filesystem root (direct files merge first, then `.opencode` ones override); system config
  (macOS `/Library/Application Support/opencode`, Linux `/etc/opencode`, Windows `%ProgramData%\opencode`) has the
  highest precedence. Substitution is `{env:NAME}` and `{file:path}`; `$NAME` is **not** expanded.
- Top-level keys include `policies`, `providers`, `commands`, `plugins`, `references`, `instructions`; V1's
  `permission`, `agent` and `mcp.<name>` are normalized, not removed [docs].
- **The shared background service.** By default commands go through one per-user background service that owns
  sessions and configuration; `--standalone` runs a private server instead [docs, probe: help text]. A non-standalone
  command with a different env collided with an existing service [probe], which fits "the service does not take the
  client's env", but that claim was **not verified** without touching the live service. Persist env for the service
  with `opencode service set env`; `opencode service set disabled true` makes private servers the default [docs].

## Skills

Locations [docs]: global `~/.config/opencode/skills`, `~/.claude/skills`, `~/.agents/skills`; project
`.opencode/skills`, `.claude/skills`, `.agents/skills` (searched up to the root); a `skills` config array adds
directories or HTTP catalogs; MCP servers can supply skills. Loaded from the config dir, the project `.opencode/` and
`~/.claude/skills` [probe]. The skill ID is path-derived and `name` is a display label, **not** required to match the
directory [docs]. A skill without `description` is not advertised; `disable-model-invocation: true` or
`metadata.opencode/autoinvoke: false` hides it from the model; `license` and `compatibility` are accepted and ignored.
`OPENCODE_DISABLE_CLAUDE_CODE_SKILLS=1` removed a `~/.claude/skills` skill from the list [probe].

## Agents

Location `.opencode/agents/<name>.md` or `~/.config/opencode/agents/` (legacy `agent/`, `mode/`, `modes/` still read;
a nested path becomes part of the ID) [docs]. Frontmatter mirrors the JSON `agents.<id>` entry: `description`, `mode`
(`primary` | `subagent` | `all`, default primary), `model`, `permissions`, `steps`, `hidden`, `color`, `disabled`,
`request`; the body is the system prompt [docs]. Observed with `opencode debug agents` [probe]:

| Frontmatter | Result |
|---|---|
| `description`, `mode: subagent`, `model: anthropic/claude-haiku-4-5`, `permissions` block list | loaded; model parsed to provider and id |
| no `description` | **loaded** (mode subagent, empty description) |
| `model: sonnet` (bare alias) | **skipped**: must match `^[^/#]+\/[^#]+(?:#[^#]+)?$` (`provider/model[#variant]`) |
| `tools: Read, Grep` (comma string) | **skipped**: `tools` must be object, array or function |
| `name`, `tools`, `model: sonnet`, `color: blue` together | skipped (same errors; `color` must be `#rrggbb` or a theme name) |
| `color: blue` alone | loaded as primary (observed; odd given the colour rule) |
| `name: renamed-id` | loaded **with ID `renamed-id`**: `name` overrides the path-derived ID |
| JSON `agents.<id>` in `opencode.jsonc` | loaded |

A skipped agent is not silent: a WARN (`agent file skipped ... reason=frontmatter issue=...`) goes to the log
(`xdg/data/opencode/log/opencode.log`, or `--standalone --print-logs --log-level warn`); added in v2.2.7 [probe,
changelog]. Files that use `permissions`, `request`, `system` or `disabled` are read as V2 and V1 fields in them
(`tools`, `permission`, `temperature`) are ignored with a warning [docs]. Built-ins: `build`, `plan`, `general`,
`explore`, plus hidden `compaction`, `title`, `summary` [probe].

## Commands

`.opencode/commands/<name>.md` or `~/.config/opencode/commands/` (singular `command/` also read; nested paths become
`/team/review`) [docs]. Frontmatter `description`, `agent`, `model`, `subagent` (alias `subtask`); body is the
template with `$ARGUMENTS`, `$1..$n` and ``!`cmd` `` blocks; JSON form `commands.<name>` with required `template`
[docs]. `command.list` listed both Markdown commands and built-ins [probe] (the first one-shot call returned empty:
lazy load). Expansion of `/name` through the TUI or API was not driven [unverified].

## Instructions (no separate "rules")

`AGENTS.md`: global `~/.config/opencode/AGENTS.md`, then every `AGENTS.md` from the workspace up toward home;
nested files load when a read touches that area [docs]. The config-dir `AGENTS.md` is read and watched [probe].
Without an `AGENTS.md`, `CLAUDE.md` is read, and without a global one `~/.claude/CLAUDE.md` (restored in v2.3.1)
[docs, probe: watchers]. `OPENCODE_DISABLE_CLAUDE_CODE_PROMPT=1` skips every CLAUDE.md and `OPENCODE_DISABLE_CLAUDE_CODE=1`
also skips `.claude` skills [docs]; both strings are in the 2.5.1 binary [probe]. The `instructions` config key
(`[files | globs | https URLs]`, loaded after AGENTS.md) **is documented and resolves** (a file watcher appeared for
the listed file) [docs, probe]; that its content reaches the model is **[unverified]**. There is no rules concept:
AGENTS.md plus `instructions`. Plugins can also add keyed session instructions [docs].

## MCP

Config: `mcp.servers.<name>`; V2 does not accept server names directly under `mcp` [docs]. A local and a remote
entry parsed and listed (disabled) [probe]. Local: `type: "local"`, `command` (array), `cwd`, `environment`,
`disabled`, `codemode` (default true), `timeout`, `protocol` (auto | legacy | 2026-07-28), `pool` (default false).
Remote: `type: "remote"`, `url` (Streamable HTTP), `headers`, `oauth` (object or false), `disabled`, `codemode`,
`timeout`, `protocol`, `pool` (default true) [docs]. `timeout` is an **object** `{startup, catalog, execution}` in ms
(defaults 30 s, 30 s, 12 h; global default `mcp.timeout`). `{env:NAME}` substitution, not `${NAME}`. CLI:
`opencode mcp list|add|auth|logout`, `mcp add <name> [--url U] [--header k=v] [--env k=v] [--global] -- <cmd...>`
[docs, probe: help]. Tool names are `<server>_<tool>` with other characters replaced by `_`; by default **Code Mode**
exposes one `execute` tool and the model calls `tools.<server>.<tool>()`; `codemode: false` exposes native tools;
a deny on `execute` turns Code Mode off [docs]. That Code Mode appears, and that remote servers connect, is
**[unverified]**.

## Hooks and plugins

No declarative hooks format: only the TypeScript plugin API [docs]. Discovery: `.ts`/`.js` files and package
directories under `.opencode/plugins/` (and `plugin/`), `~/.config/opencode/plugins/`, plus a `plugins` config array
(npm names, `./dir`, `file://`, `{package, options}`); a `plugins/` beside a root `opencode.json` is not
auto-discovered [docs]. A plugin in the config dir loaded with `state.status: "active"` [probe]. Module shape:
`import { Plugin } from "@opencode/plugin"; export default Plugin.define({ id, setup(ctx){ ...; return cleanup } })`
[probe]. The context domains are singular (`ctx.tool`, `ctx.permission`, `ctx.session`, `ctx.shell`, `ctx.event`, ...)
[probe, docs]. Documented hooks: `session` (`prompt`, `fork`, `context`, `compaction`, `generate`, `title`,
`http.request/response`), `tool` (`execute.before`, `execute.after`), `permission` (`evaluate`; a configured deny is
final), `shell` (`create.before`) [docs]. A prompt hook cannot reject a prompt through a typed API [docs]. Events via
`ctx.event.subscribe`: `session.created`, `session.execution.started|succeeded|failed|interrupted`, `session.idle`,
`session.deleted`, `session.archived`, `session.compaction.*`, ...; the binary also contains `session.closed` and
`session.ended` strings whose meaning was not checked [docs, probe]. Whether hooks actually fire, and their payloads,
are **[unverified]**.

## Plugin manifest, marketplace, install

No plugin manifest (`plugin.json`) and no marketplace [docs, probe]. A plugin is an npm package or a local directory;
a package's `package.json` `exports` select `.`/`./server`, `./tui`, `./rpc` parts [docs]. `opencode plugin
list|add|check|update|remove` exists [probe: help]; `plugin add` accepts npm specifiers **and Git specifiers**
(`github:acme/plugin`, `git+ssh://...#main`, `github:acme/plugins#main::path:packages/x`) and writes to the global
config [docs]. That installs plugin *code*, not skills, agents or commands bundles. Policies can block an MCP server,
skill or plugin [docs]. No mention of Agent Plugins / agent-plugins.org anywhere in the docs (by absence, not an
exhaustive search). The nearest cross-vendor sharing is that `.agents/skills` and `.claude/skills` are read.

## CLI, sessions, models

`opencode --help` [probe]: `--standalone`, `--server`, `--auto`, `--continue/-c`, `--session/-s`, `--prompt/-p`,
`--print-logs`, `--log-level`; subcommands `run`, `serve`, `service`, `mcp`, `plugin`, `models`, `session`, `debug`,
`api`, `reload`, `acp`, `auth`, `stats`, others. `opencode run --help`: `-c`, `-s`, `--fork`, `--worktree/-w`,
`--model/-m provider/model#variant`, `--agent`, `--format default|json`, `--file/-f`, `--title`, `--archived`,
`--thinking`, `--auto`. `-s <id>` continues or creates; sessions live in SQLite (`opencode debug paths`); resume
with a prompt was not run [unverified]. Model-free introspection: `opencode debug config|agents|paths`, `opencode api
<operationId>`, `opencode reload` [probe]. `opencode models` listed `ollama/qwen3:latest` (detected locally) and
`opencode/*` entries such as `deepseek-v4.1-flash-free`; the free list changes, and `nemotron-3-ultra-free` was **not**
in it [probe]. Whether free models work without login is [unverified].

## Permissions

An ordered `permissions` array of `{action, resource, effect}` with effect allow | ask | deny; the last match wins;
wildcards `*` and `?` [docs]. Base policy for every agent is `* * allow` plus `.env` asks (`read *.env` ask,
`*.env.*` ask, `*.env.example` allow); the `build` agent also showed `browser *` and `skill browser` denies not in the
docs [docs, probe]. Actions include read, edit, glob, grep, shell, subagent, skill, question, webfetch, websearch,
external_directory, `<server>_<tool>`, `execute`. `external_directory` is allowed by default in V2 [docs]. An
agent's own rules are appended after the global array (observed for an edit-deny) [probe]. The CLI's `--auto` flag, per its help text, means the
run answers yes to any permission request that no deny rule covers [probe: help]. Run-time effect of denies is [unverified].

## Where ynh's reference is stale (vs 2.5.1)

ynh's `references/opencode.md` was written against v2.0.27. Disagreements found on 2026-12-13:
1. `instructions` key "accepted but ignored": documented as loaded and resolves in 2.5.1 (content delivery untested).
2. `OPENCODE_DISABLE_CLAUDE_CODE*` "gone": present and documented in 2.5.1.
3. Missing agent `description` "drops the agent": it loads.
4. `color: blue` "drops the agent": loads on its own; fails only alongside other invalid fields.
5. Dropped agents "silent": since v2.2.7 each logs a WARN.
6. Agent `name:` "harmless": it sets the agent ID (v2.4.3).
7. Skill `name` "must match the directory": the ID is path-derived, `name` is display only.
8. Plugin distribution "npm or local": Git specifiers also work.
9. MCP `timeout` is an object, and `protocol`/`pool` exist; the free-model pin `nemotron-3-ultra-free` is gone.
Still unverified in either direction: the service ignoring `OPENCODE_CONFIG_DIR`, hooks firing, and the absence of a
session-end event.
