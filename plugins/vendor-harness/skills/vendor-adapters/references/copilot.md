# GitHub Copilot CLI — Vendor Reference

> **Version caveat (2026-12-13).** Latest stable is **1.0.125** (pre-releases to 1.0.126-3). Every probe in this
> file was run on **v1.0.80 (2026-08-24), about 45 releases ago**, except the marketplace `source` types and
> `copilot plugins list`, re-probed on v1.0.125 on 2026-12-13 (see the source-type section; no install or model call
> was made). Items marked *doc-level* come from the
> 2026-12-13 docs/changelog read and have **not** been probed. Items marked *COULD-NOT-VERIFY* were not
> readable. Re-probe on 1.0.125 before filing anything upstream.

## Documentation URLs

- Product page: https://github.com/features/copilot/cli
- About CLI plugins: https://docs.github.com/en/copilot/concepts/agents/copilot-cli/about-cli-plugins
- Creating a plugin: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-creating
- Creating a marketplace: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-marketplace
- Plugin reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-plugin-reference
- Command reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference
- Programmatic reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference
- Config directory reference: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference
- Hooks reference: https://docs.github.com/en/copilot/reference/hooks-reference
- Custom agents configuration: https://docs.github.com/en/copilot/reference/custom-agents-configuration
- Add agent skills: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills
- Add custom instructions: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-custom-instructions
- Add MCP servers: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-mcp-servers
- Issue tracker: https://github.com/github/copilot-cli
- Agent Plugins (Open Plugin Spec) 1.0: https://github.com/agentplugins/agent-plugins-spec

## Plugin Format

Manifest: `plugin.json`. Copilot CLI resolves it from the first of these that exists:

1. `.plugin/plugin.json`
2. `plugin.json` (plugin root — canonical for Agent Plugins 1.0)
3. `.github/plugin/plugin.json`
4. `.claude-plugin/plugin.json`  ← **a Claude Code plugin already resolves without changes**

*Doc-level (2026-12-13):* for an Agent Plugins manifest (`$schema` v1.0.0 or v1.1.0) only the root `plugin.json`
is used, and a root manifest targeting Agent Plugins takes precedence over `.plugin/` and `.claude-plugin/`.
Unsupported schema versions are rejected. `copilot plugin install` shows why a manifest was rejected (changelog 1.0.115).
The about-cli-plugins page advises **Agent Plugins 1.0 for new plugins** unless you need configurable component
paths; the legacy form is for existing plugins and is not called deprecated.

Required: `name` only — kebab-case, letters/numbers/hyphens, max 64 chars. Dots (`acme.tools`)
are rejected **unless** the plugin opts into Open Plugin Spec semantics by setting `$schema`
to the canonical Agent Plugins v1.0.0 schema URL
(`https://agent-plugins.org/schemas/1.0.0/plugin.schema.json`; `1.1.0` likewise).

Optional metadata: `$schema`, `description` (max 1024), `version`, `author` (`{name, email?, url?}`),
`homepage`, `repository`, `license`, `keywords`, `category`, `tags`.

Component pointers in manifest (all optional):

| Field | Type | Default | Notes |
|-------|------|---------|-------|
| `agents` | string \| string[] | `agents/` | `*.agent.md` **or** plain `*.md` — both register |
| `skills` | string \| string[] | `skills/` | `SKILL.md` per subdirectory |
| `commands` | string \| string[] | — | file format not documented as of 2026-08-24 — prefer skills |
| `hooks` | string \| object | — | path to hooks config, or inline hooks object |
| `extensions` | string \| string[] \| object | — | `{paths, exclusive}` — `exclusive: true` suppresses built-in extensions |
| `mcpServers` | string \| object | — | path to `.mcp.json`, or inline server map |
| `lspServers` | string \| object | — | path to `lsp.json`, or inline server map |

### Agent Plugins 1.0 form (doc-level, 2026-12-13; not probed against a binary)

Per the plugin reference, an Agent Plugins 1.0 `plugin.json` requires `$schema` and `name`. Allowed top-level fields:
`$schema, name, version, description, author, homepage, repository, license, keywords, extensions`.
- Unknown top-level fields are **reported and ignored**, not rejected (an earlier note here said "closed
  schema" too strongly).
- `category` and `tags` are **not** in the 1.0 list (legacy form only).
- `extensions` in 1.0 means client-specific data keyed by reverse-domain namespace — a different meaning from
  the legacy `extensions` field in the table above.
- The component fields in the table above (`agents`, `skills`, `hooks`, `mcpServers`, `lspServers`) are not
  part of the 1.0 manifest; the table describes the legacy form.
- Copilot-specific components go under a `com.github.copilot/` directory: `agents/`, `commands/`, `rules/`,
  `hooks/hooks.json`, `lsp.json`.
- MCP is a root `mcp.json`, which cannot be overridden in `plugin.json`.
- Skills are only immediate subdirectories of `skills/` containing `SKILL.md`; no root fallback.
- Names: 1-64 chars, lowercase letters/digits/hyphens/periods, alphanumeric start and end, no `--` or `..`.
- Legacy form: `author.name` is required if `author` is set.
- ynh's Agent Plugins export already writes this layout (see `com.github.copilot/agents/` in
  ynh's `internal/marketplace/agentplugin_build_test.go`).
- *COULD-NOT-VERIFY:* the plugin reference's LSP section says `lsp-config/servers.json` while its file table says `lsp.json`.

Plugin env vars (doc-level): `${PLUGIN_DATA}` with aliases `${COPILOT_PLUGIN_DATA}` and `${CLAUDE_PLUGIN_DATA}`;
changelog 1.0.111 adds `${COPILOT_PLUGIN_ROOT}` expansion in plugin hook working directories and env values,
and in LSP commands (*COULD-NOT-VERIFY* whether this replaces the `${PLUGIN_ROOT}` LSP interpolation below).

Hook details from hooks-reference, to check against the stored hook notes (not probed): `exec` plus `args`
for command entries; `http` hooks on `preToolUse` and `permissionRequest` require `https://`; a top-level
`disableAllHooks` (managed-policy hooks still run); `timeoutSec` defaults to 30; a bad `version` or invalid JSON
rejects the whole file, while malformed individual items are dropped. The docs list 14 events and types
`command`, `http` and `prompt` (`prompt` only on `sessionStart`). Changelog: 1.0.118 `COPILOT_HOOK_DIR` for
command hooks; 1.0.115 Claude Code hooks with an empty matcher now run for every matching event; 1.0.119
plugin and `--plugin-dir` hooks run in untrusted folders. `.github/hooks/` repo hooks load alongside user hooks.

## Plugin Directory Structure

```
plugin-root/
  plugin.json                   (manifest — see resolution order above)
  agents/<name>.agent.md        (custom agents — plain <name>.md also works)
  skills/<name>/SKILL.md        (agent skills)
  hooks.json                    (hook config — or hooks/hooks.json)
  .mcp.json                     (MCP servers — or .github/mcp.json)
  lsp.json                      (LSP servers — or .github/lsp.json)
```

## Marketplace Format

Index resolution order (first found wins):

1. `marketplace.json`
2. `.plugin/marketplace.json`
3. `.github/plugin/marketplace.json`  ← recommended when a Claude marketplace also exists
4. `.claude-plugin/marketplace.json`

```json
{
  "name": "my-marketplace",
  "owner": {"name": "Your Organization", "email": "plugins@example.com"},
  "metadata": {"description": "Curated plugins", "version": "1.0.0", "pluginRoot": "./plugins"},
  "plugins": [
    {
      "name": "frontend-design",
      "description": "...",
      "version": "2.1.0",
      "source": "./plugins/frontend-design"
    }
  ]
}
```

Top-level: `name` (required, kebab-case, max 64), `owner` (required, `{name, email?}`),
`plugins` (required), `metadata` (optional — `{description?, version?, pluginRoot?}`).

Plugin entry: `name` + `source` required. Optional: `description`, `version`, `author`,
`homepage`, `repository`, `license`, `keywords`, `category`, `tags`, `commands`, `agents`,
`skills`, `hooks`, `mcpServers`, `lspServers`, `strict`.

`strict` defaults to `true` — the entry must conform to the full schema. `strict: false`
relaxes validation, useful for legacy or direct installs.

Doc-level (2026-12-13): the `copilot-plugins` marketplace is **no longer built in** — add it with
`copilot plugin marketplace add github/copilot-plugins`; about-cli-plugins names awesome-copilot
(github.com/github/awesome-copilot) as the built-in one. Name collisions resolve: built-in first-party, then
managed entry (replaces the whole user entry), then user entry. Changelog: 1.0.110 `marketplace add ./name`,
`../name`, `~/name` for local directories; 1.0.111 fixed `/plugin marketplace` for repo-local marketplaces from
a subdirectory; 1.0.112 team plugins install from a branch, tag or subfolder (team/org level — unclear if the
source schema changed).

## Marketplace Source Types — the Claude Code incompatibility

**This is the single biggest cross-vendor trap.** Copilot CLI and Claude Code share a
marketplace file format and Copilot will happily read `.claude-plugin/marketplace.json` —
but their `source` discriminated unions are **not** the same set.

All rows below are tested, not inferred from docs: the `Copilot CLI` column is v1.0.80 (2026-08-24) unless a row says
otherwise. **Re-probed 2026-12-13 on v1.0.117** (see the note below): `git-subdir` is now accepted.

> **2026-12-13 re-probe on v1.0.125** (latest stable; local `copilot`, `marketplace add` and `marketplace browse`
> only, isolated `COPILOT_HOME`, **no install attempted**):
>
> | `source` | v1.0.80 (Aug) | v1.0.117 | v1.0.125 |
> |---|---|---|---|
> | relative path, `github`, `url` | accepted | accepted | accepted |
> | `git-subdir` | rejected | accepted | accepted |
> | `archive` (`{url, sha256}`) | rejected | rejected | **accepted** |
> | `npm` | rejected | rejected | rejected |
> | `command` | rejected | rejected | rejected |
>
> On 1.0.125 `archive` needs an `https://` URL (`Archive URLs must use https://`) and `sha256`, if present, must be
> a 64-character hex digest; `sha256` was optional, and a `sha` key was also accepted (probably ignored; not tested).
> A `{url}` entry pointing at a `.zip` was accepted. A mixed index of relative path + `git-subdir` + `archive`
> loaded and browsed all three; relative path + `git-subdir` + `npm` still failed as a whole at the `npm` entry. The
> 1.0.121 changelog line ("install marketplace plugins from HTTPS ZIP archives, with optional SHA-256") fits the
> `archive` change. **Not tested:** installing a plugin from any of these sources, which release changed each type
> (`git-subdir` between 1.0.80 and 1.0.117; `archive` between 1.0.117 and 1.0.125), and the `command` shape beyond one
> form. The docs still list only relative path, `github` and `url`, so they are not a reliable guide to the accepted set.

| `source` type | Claude Code | Copilot CLI |
|---------------|-------------|-------------|
| relative path string (`"./plugins/x"`) | ✓ | ✓ tested |
| `{"source": "github", "repo": …}` | ✓ (no `path`) | ✓ tested (**`path` supported**, tested) |
| `{"source": "url", "url": …}` | ✓ (no `path`) | ✓ tested |
| `{"source": "git-subdir", "url": …, "path": …}` | ✓ (only Claude type with `path`) | ✗ rejected on v1.0.80; ✓ **accepted on v1.0.117 and v1.0.125** (add + browse only) |
| `{"source": "npm", "package": …}` | ✓ | ✗ **rejected** (tested) |
| `{"source": "archive", "url": …, "sha256": …}` | ✓ | ✗ rejected on v1.0.80 and v1.0.117; ✓ **accepted on v1.0.125** (https required; add + browse only) |
| `{"source": "command", "command": …}` | ✓ | ✗ **rejected** (tested) |

On v1.0.80 Copilot's accepted set was exactly three: relative path, `github`, `url`; on v1.0.125 it is those plus `git-subdir` and `archive` (2026-12-13 probe). `npm` and `command` still fail the whole index. Note `npm` in particular — it is widely repeated as
Copilot-supported (including in anthropics/claude-plugins-official#1205), and it is not:
`{"source":"npm","package":"@scope/x"}` yields `plugins.N.source: Invalid input` (still true on 1.0.125).

Both vendors accept `ref` (branch/tag) and `sha` (full 40-char commit SHA) on git-backed
object sources; `sha` overrides `ref` and pins against force-pushes and moved tags.

**Failure mode:** an unrecognised `source` type does **not** skip that one entry. Copilot
validates the whole index against a discriminated union and aborts the entire marketplace:

```
Failed to add marketplace: Invalid marketplace.json: plugins.2.source: Invalid input,
  plugins.5.source: Invalid input, plugins.12.source: Invalid input, ...
```

One entry whose type the user's Copilot version rejects (`git-subdir` on v1.0.80; `npm`/`command` on every probed version)
therefore makes every plugin in the marketplace uninstallable from Copilot CLI. Same fail-whole-file behaviour for a non-kebab-case plugin name:

```
plugins.120.name: Plugin name must be kebab-case (letters, numbers, and hyphens)
```

Real-world instance: `anthropics/claude-plugins-official` — 14 `git-subdir` plugins plus
`wordpress.com` broke the whole index for Copilot CLI users
(https://github.com/anthropics/claude-plugins-official/issues/1205, and
https://github.com/anthropics/claude-plugins-official/issues/585 for the older-Claude-client
half of the same problem).

**Portability rules:**

1. Prefer relative-path sources for plugins living in the marketplace repo — universally supported.
2. Never emit `npm` or `command` in a file that Copilot may read (rejected on every probed version, up to v1.0.125).
   `git-subdir` (rejected on v1.0.80, accepted on v1.0.117+) and `archive` (accepted only on v1.0.125) are
   version-dependent: emit them only if you will require a minimum Copilot version, otherwise keep them out of
   anything Copilot reads. For `git-subdir` the capability is available to
   Copilot as `{"source": "github", "repo": "owner/repo", "path": "tools/plugin"}` — it is the
   `git-subdir` *discriminator* Copilot rejects, not the subdirectory concept. Claude Code does
   not accept `path` on its `github`/`url` types, so a single file cannot express a git
   subdirectory for both vendors.
3. When both are needed, ship two indexes: keep `git-subdir` entries in
   `.claude-plugin/marketplace.json` and publish a Copilot-safe `.github/plugin/marketplace.json`.
   Copilot finds `.github/plugin/` first, Claude only looks at `.claude-plugin/`.
4. Keep every plugin name kebab-case unless you opt into the Open Plugin Spec via `$schema`.

## Install Specifications

| Format | Example |
|--------|---------|
| Marketplace | `plugin@marketplace` |
| GitHub repo root | `OWNER/REPO` |
| GitHub subdirectory | `OWNER/REPO:PATH/TO/PLUGIN` |
| Git URL | `https://github.com/o/r.git` |
| Local path | `./my-plugin` or `/abs/path` |

`copilot plugin marketplace add` accepts the same shapes plus a **local path** —
`copilot plugin marketplace add /abs/path/to/repo` registers the repo's index in place. This is
the only way to validate a marketplace index before pushing it, and it exercises the real
resolution order and schema validation. Verified working on v1.0.80; documented in
`marketplace add --help` but not on the web docs.

`OWNER/REPO:PATH` is the imperative-install equivalent of the `path` key — it works today
and is the simplest way to install one plugin out of a monorepo.

## File Locations

| Component | Path |
|-----------|------|
| Config directory | `~/.copilot` (override with `COPILOT_HOME`) |
| Installed plugins (marketplace) | `~/.copilot/installed-plugins/MARKETPLACE/PLUGIN-NAME` |
| Installed plugins (direct) | `~/.copilot/installed-plugins/_direct/SOURCE-ID/` |
| Marketplace cache | macOS `~/Library/Caches/copilot/marketplaces/`, Linux `~/.cache/copilot/marketplaces/`, Windows `%LOCALAPPDATA%/copilot` (override `COPILOT_CACHE_HOME`) |
| User agents / skills / hooks | `~/.copilot/agents/`, `~/.copilot/skills/`, `~/.copilot/hooks/` (skills also `~/.agents/skills/`) |
| User MCP / LSP | `~/.copilot/mcp-config.json` (under `mcpServers`), `~/.copilot/lsp-config.json` |
| Project MCP | `.mcp.json`, `.github/mcp.json` (loaded only after folder trust) |
| User instructions | `~/.copilot/copilot-instructions.md`, `~/.copilot/instructions/**/*.instructions.md` |
| User settings | `~/.copilot/settings.json` |
| Repo settings | `.github/copilot/settings.json`, `.github/copilot/settings.local.json` |
| Plugin data | `${PLUGIN_DATA}` (aliases `${COPILOT_PLUGIN_DATA}`, `${CLAUDE_PLUGIN_DATA}`) |
| LSP path interpolation | `${PLUGIN_ROOT}` (see `${COPILOT_PLUGIN_ROOT}` note above) |

`config.json` (auth, installed plugins, trusted folders), `permissions-config.json`, `session-state/`,
`session-store.db`, `logs/`, `command-history-state/`, `installed-plugins/`, `plugin-data/`, `ide/`,
`mcp-oauth-config/` and `mcp-secrets/` under `~/.copilot` are machine-managed — do not hand-edit.
Other entries (doc-level): `extensions/`, `providers.json`, `settings.json` (JSONC allowed).
`COPILOT_HOME` replaces the whole path (config is not carried over); `COPILOT_CACHE_HOME` overrides the cache.
Copilot also reads `.claude/settings.json` and `.claude/settings.local.json` for a shared subset (hooks,
`enabledPlugins`, `disableAllHooks`).

## Loading Order and Precedence

**Agents — first-found-wins** (doc-level, 2026-12-13; dedupe by ID derived from filename):

1. Built-in (cannot be overridden)
2. User — `~/.copilot/agents/`
3. Project `.github/agents/`, then parent `.github/agents/`
4. Project `.claude/agents/`, then parent `.claude/agents/`
5. `--add-dir` `.github/agents/`
6. Plugin `agents/`
7. Remote organization / enterprise

**Skills — first-found-wins** (doc-level; dedupe by the `name` frontmatter field). **Project is above user**,
the reverse of agents — the earlier version of this file had it wrong:

1. Project `.github/skills/`, `.agents/skills/`, `.claude/skills/`, then parent equivalents
2. User `~/.copilot/skills/`, then `~/.agents/skills/`
3. Plugin `skills/`
4. `COPILOT_SKILLS_DIRS` and config-listed directories

`.claude/commands/` follows; skills override commands. Project and personal agents and skills take precedence over
plugin ones, and plugins cannot override them.

**MCP servers — last-wins:** user config → plugin configs → `--additional-mcp-config` flag (highest). A duplicate
server name from a second plugin replaces the first, with a warning. Doc-level addition: project `.mcp.json` /
`.github/mcp.json` override user-level `~/.copilot/mcp-config.json` on a name conflict (the add-mcp-servers and
config-dir pages say so; the plugin reference does not list them). Within a directory `.mcp.json` beats
`.github/mcp.json`; files closer to the cwd win. Project MCP servers load only after folder trust
(`GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP=true` loads them from untrusted folders in prompt mode). Project files
may use a bare format (top-level keys are server names) as well as `mcpServers`. `.vscode/mcp.json` is not read.

## Settings Priority

Built-in defaults → MDM managed settings → user `~/.copilot/settings.json` →
repository `.github/copilot/settings.json` → local `.github/copilot/settings.local.json` →
environment variables → command-line flags.

Seven tiers confirmed (doc-level). Managed `sandbox` values set a floor and
`permissions.disableBypassPermissionsMode: "disable"` always wins. Repo-level `autoUpdate` is ignored
(user/managed only); `COPILOT_AUTO_UPDATE=false` disables auto-update. The settings-key table was only
partly readable (*COULD-NOT-VERIFY* the full list; also seen: `extensions.enabled`, `strictPluginOnlyCustomization`,
`allowedUrls`, `askUser`; new in 1.0.126-3: `reasoningSummary`).

Harness-relevant keys: `enabledPlugins`, `extraKnownMarketplaces`, `strictKnownMarketplaces`
(managed only), `disableAllHooks`, `hooks`, `disabledSkills`, `skillDirectories`,
`disabledMcpServers`, `enabledMcpServers`, `subagents.agents`, `subagents.disabledSubagents`,
`sandbox.enabled`, `permissions.disableBypassPermissionsMode`, `model`, `effortLevel`,
`autoUpdate`.

## Key CLI Details

- Install: `npm install -g @github/copilot` (also Homebrew, WinGet, or the install script at https://gh.io/copilot-install)
- Binary: `copilot`
- Non-interactive: `copilot -p "prompt"` (add `-s` to strip stats/decoration for piping)
- Permission flags: `--allow-all`/`--yolo`, `--allow-all-tools`, `--allow-all-paths`,
  `--allow-all-urls`, `--allow-tool=TOOL`, `--deny-tool=TOOL`, `--allow-url=URL`, `--add-dir=DIRECTORY`
- Selection flags: `--model=MODEL`, `--agent=AGENT`, `--no-ask-user`, `--secret-env-vars=VAR`
- Transcript: `--share=PATH`, `--share-gist`
- Commands: `copilot app|completion|config|help|init|instruction|login|lsp|mcp|memories|plugin|sandbox|skill|update|version|workflow`
  (doc-level; `config`, `instruction list`, `lsp list`, `memories`, `sandbox ca`, `workflow run` are new vs 1.0.80;
  1.0.125 adds `copilot sessions list [--json]`)
- `copilot plugin` is primary; `copilot plugins` is documented as a **legacy alias** for it. `--kind`, `--scope`,
  `--mcp`, `--skill` were removed from it — use `copilot mcp|skill|instruction|lsp` instead.
  `copilot plugin list --json` emits a flat array `{name, marketplace?, version?, enabled, source, installedFrom?}`.
- Plugin subcommands: `install`, `uninstall`, `list`, `update [--all]`, `enable`, `disable`,
  `marketplace add|list|browse|update|refresh|remove [--force]`
- Inspection: `copilot plugin list`, `copilot skill list|add|enable|disable`, `copilot mcp add|list|get|remove|disable|enable`,
  `copilot instruction list`
- `--plugin-dir <directory>` loads a plugin from a local directory for the session, repeatable
  — the direct equivalent of Claude's flag
- `--config-dir=DIRECTORY` overrides `~/.copilot` for a single invocation — **deprecated** (doc-level) on all
  `copilot plugin` subcommands, `instruction list` and `lsp list`; use `COPILOT_HOME`
- `-C <directory>` changes working directory before anything else (*COULD-NOT-VERIFY*: options table not read)
- Newer flags (doc-level): `--deny-url` (beats `--allow-url`), `--available-tools`, `--excluded-tools`,
  `--output-format=text|json` (JSONL), `--assisted-approval`, `--trust-folder`, `--attachment`, `--no-auto-update`,
  `--disable-client-telemetry`, `--additional-mcp-config` (still exists per changelog). Token precedence
  `COPILOT_GITHUB_TOKEN` > `GH_TOKEN` > `GITHUB_TOKEN`. Exit codes 130 (Ctrl+C), 143 (SIGTERM).
- Slash commands: `/plugin` (install/update/uninstall, `list`/`ls`, `marketplace add|remove|list|browse|update`),
  `/agent`, `/skills` (picker; doc uses `get`, not `info`), `/instructions`, `/mcp`, `/autopilot` (also `/goal`),
  `/add-dir`, `/permissions` (`/allow-all`, `/yolo` aliases), `/new`, `/clear`, `/reset`, `/changelog`, `/env`.
  *COULD-NOT-VERIFY* in the 2026-12-13 read: `/fleet`, `/context`, `/compact`, `/diagnose`, `/skills list|reload|add|remove`.

To iterate on a local plugin, use `copilot --plugin-dir ./my-plugin` — it loads from the
directory each run, so edits are picked up without reinstalling. `copilot plugin install`
copies into `~/.copilot/installed-plugins/` instead, and that copy is a snapshot: an in-place
edit to the source directory is not picked up, so an installed plugin must be reinstalled
after every change.

Direct installs (`owner/repo`, URLs, local paths) emit a deprecation warning as of v1.0.80
(*COULD-NOT-VERIFY* in docs 2026-12-13: not mentioned, and plugins-creating still recommends
`copilot plugin install ./my-plugin`; changelog 1.0.120 still updates direct installs):
"Direct plugin installs (repos, URLs, local paths) are deprecated. Only plugin@marketplace
installs will be supported in a future release." Prefer registering a marketplace.

## Copilot Cloud Agent (vs CLI)

The cloud agent supports declarative installation only — `enabledPlugins` and
`extraKnownMarketplaces` in `.github/copilot/settings.json`. No `copilot plugin install`.
It reads hooks only from `.github/hooks/*.json` in the cloned repository.

## What Copilot CLI Supports

| Artifact | Support |
|----------|---------|
| Skills | ✓ full — plus reads `.claude/skills` and `.agents/skills` |
| Custom agents | ✓ full — `agents/*.agent.md` or `agents/*.md`, on par with Claude |
| MCP | ✓ stdio (`local`) + streamable HTTP + legacy SSE |
| Hooks | ✓ 14 events, 3 types, Claude-compatible PascalCase aliases |
| LSP | ✓ `lsp.json` / `.github/lsp.json` |
| Startup context | ✓ reads `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, and `copilot-instructions.md` natively |
| Rules | ~ modelled as `*.instructions.md` with `applyTo` globs |
| Commands | ~ `commands` manifest field exists; format undocumented — prefer skills |
| Marketplace | ✓ but see the `git-subdir` incompatibility above |

## Agent, Skill, Instruction and MCP Formats (doc-level, 2026-12-13; not probed)

**Custom-agent frontmatter** (custom-agents-configuration): `description` required; `name` optional display name;
`target` (`vscode` | `github-copilot`; unset = both); `tools` (list or comma string; unset = all, `["*"]` all,
`[]` none, unrecognised names ignored; MCP tools as `server/tool` or `server/*`); `model`;
`disable-model-invocation` (default false; same as `infer: false`, wins if both set); `user-invocable` (default true);
`infer` retired; `mcp-servers`, `metadata` unused in IDE agents; `argument-hint`, `handoffs` ignored on GitHub.com.
Prompt body max 30,000 chars. The page does not say where agent files live or whether `.agent.md` is required.

**Tool aliases** (case-insensitive): `execute` (shell, Bash, powershell), `read` (Read, NotebookRead), `edit` (Edit,
MultiEdit, Write, NotebookEdit), `search` (Grep, Glob), `agent` (custom-agent, Task), `web` (WebSearch, WebFetch),
`todo` (TodoWrite). The docs table is unchanged, but changelog **1.0.117** adds explicit tool exposure for custom
agents and makes subagents respect the tool list in their agent file. This may change the behaviour behind the
known-gaps rows on non-working aliases and on Claude-only tool names — **re-probe both on 1.0.125**.

**Skills** (add-skills): locations in the precedence list above; extra via `/skills add DIR` or
`copilot skill add <FILE|URL|DIRECTORY>`. `name` and `description` required, `license` optional. 1.0.123 warns when
skill info is shortened or omitted (skill budget) and counts the skills a plugin actually loads.

**Instructions** (add-custom-instructions): `~/.copilot/copilot-instructions.md`,
`~/.copilot/instructions/**/*.instructions.md`, `.github/copilot-instructions.md`,
`.github/instructions/**/*.instructions.md`, `AGENTS.md`, `CLAUDE.md` (and `.claude/CLAUDE.md`), `GEMINI.md`.
Extra directories via `COPILOT_CUSTOM_INSTRUCTIONS_DIRS` (comma-separated). Frontmatter: `applyTo` (comma-separated
globs), `excludeAgent` (`code-review` | `cloud-agent`; the CLI also ignores `cloud-agent`). `@path` references work
in `copilot-instructions.md`, `AGENTS.md` and `CLAUDE.md`, not in `GEMINI.md` or `*.instructions.md`. Applicable files
are combined with no defined precedence; identical duplicates are removed. Inspect with `copilot instruction list`
or `/instructions`.

**MCP** (add-mcp-servers): JSON examples use `"local"` and `"http"`; `--transport` accepts `stdio|http|sse` (default
`stdio`). *COULD-NOT-VERIFY* whether `"stdio"` or `"sse"` are valid JSON `type` values, so the existing
`local`-vs-`stdio` gap row is unchanged. Fields: `command`, `args`, `env`, `url`, `headers`, `tools` (`*` default).
Env syntax `$VAR`, `${VAR}`, `${VAR:-default}`; `${{ secrets.NAME }}` / `${{ vars.NAME }}` are agent YAML only.
Changelog: 1.0.122 `workspaceIndependent: true`, 1.0.124 `oauthScopes`, 1.0.118 warns on deprecated nested OAuth
settings, 1.0.125 MCP servers from repository plugins and project agents can no longer read stored MCP secrets.

## Cross-Vendor Notes

- Copilot CLI is the most Claude-compatible of the non-Anthropic vendors: it reads
  `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `.claude/skills`,
  `.claude/CLAUDE.md`, PascalCase hook event names, Claude tool names in hook matchers, and
  `${CLAUDE_PLUGIN_DATA}`. An existing Claude Code plugin usually loads unchanged.
- The exceptions that bite are all at the *marketplace index* layer, not the plugin layer:
  `git-subdir`, `archive`, and `command` source types, and non-kebab-case plugin names.
- Agent Plugins 1.0 (the Open Plugin Spec) is the emerging shared standard behind Copilot's
  format — published 2026-08-06 with AWS, Anysphere, Microsoft, OpenAI, Vercel, and Google.
  It standardises only `plugin.json` and `mcp.json` + `skills/`; everything else (agents,
  hooks, LSP) is a vendor extension. Anthropic is not listed as an adopter.

## Verified Behaviour (Copilot CLI v1.0.80, 2026-08-24)

> **These probes are about 45 releases old (latest stable is 1.0.125, 2026-12-11).** Treat every row as
> "true on 1.0.80" until re-probed. Marketplace source types and `plugins list` were re-probed on 1.0.125 (see the
> source-type section). Still to re-probe: tool aliases and Claude tool names in `tools:` (changelog 1.0.117, needs a
> model call), bare `agents/*.md`, `--plugin-dir`, hook behaviour, and installing from `git-subdir` / `archive` sources.

Checked directly against the binary, not just the docs. Re-verify on version bumps — several
of these contradict the published documentation.

| Claim | Result |
|-------|--------|
| `copilot plugin marketplace add <absolute-local-path>` | ✓ works. `marketplace add --help` documents "owner/repo for GitHub, URL, or local path"; the web docs only show `owner/repo`. Registers as `Local: /abs/path`. The best way to test a marketplace index before pushing. |
| `.github/plugin/marketplace.json` wins over `.claude-plugin/marketplace.json` | ✓ confirmed. With a `git-subdir` entry present in `.claude-plugin/` only, the add succeeded and listed the Copilot index's plugins — the Claude index was never parsed. |
| `git-subdir` fails the whole index | ✓ confirmed on v1.0.80 (**no longer reproduces for `git-subdir` on v1.0.117**, which accepts it; the whole-index failure itself still reproduces on 1.0.117 with an `npm` entry). With `.github/plugin/` removed so it fell back: `Failed to add marketplace: Error: Invalid marketplace.json: plugins.8.source: Invalid input`, exit code 1. No plugins registered. Removing that one entry made the same file load all 8 plugins. |
| `.claude-plugin/plugin.json` resolves with no root `plugin.json` | ✓ confirmed — a plugin carrying only `.claude-plugin/plugin.json` installed and registered its skills. |
| Bare `agents/<name>.md` registers | ✓ **yes** — contrary to earlier assumption. A probe plugin with both `plain-style.md` and `suffixed-style.agent.md` registered *both*. Bare-`.md` plugin agents also ran successfully via `--agent`. |
| Agent addressing | Namespaced `plugin-name:agent-name`. A bare name is rejected with `No such agent: X, available: ...` listing the qualified names. |
| `--plugin-dir <directory>` | ✓ exists, repeatable, undocumented on the web docs. Loads from the directory each run, so edits apply without reinstalling. |
| `copilot plugins list` (plural, with `--kind`/`--scope`/`--json`) | ✗ **does not exist** in v1.0.80 — "The plugins command is not available." The real commands are `copilot plugin list` (no flags) and `copilot skill list`. The published command reference was wrong here. *Doc-level 2026-12-13:* the docs now call `copilot plugins` a legacy alias of `copilot plugin` and use `plugin list` everywhere, so this is likely fixed upstream at doc level; the binary was re-probed on v1.0.125 on 2026-12-13: `copilot plugins list` runs and prints the same listing as `copilot plugin list` (flags not tested). |
| Install output counts | Reports skills only ("Installed 12 skills"). Agents, hooks, and MCP servers are not counted — a zero-agent message does not mean agents failed to load. |
| Direct local/repo/URL installs | Work, but warn: deprecated in favour of `plugin@marketplace`. |

## Known ynh Discrepancies (as of 2026-08-24)

ynh has no Copilot adapter — Copilot is not in the vendor list, so no `plugin.json`,
marketplace index, hook config, MCP config, or instruction files are generated for it.
See references/known-gaps.md for the tracked entries.
