# OpenAI Codex — Vendor Reference

## Documentation URLs

- Plugins Overview: https://learn.chatgpt.com/docs/plugins (developers.openai.com/codex/plugins redirects here)
- Plugin Build Guide: https://developers.openai.com/codex/plugins/build (re-checked 2026-12-13; earlier copy at learn.chatgpt.com/docs/plugins/build)
- Hooks: https://learn.chatgpt.com/docs/hooks (developers.openai.com/codex/hooks redirects here)
- CLI Reference: https://developers.openai.com/codex
- GitHub Repo: https://github.com/openai/codex
- Hook Schemas: https://github.com/openai/codex/tree/main/codex-rs/hooks/schema/generated

## Plugin Format

Manifest (as of 2026-12-13): portable `plugin.json` at the plugin root, using the Agent Plugins schema.
OpenAI-specific settings go under `extensions.com.openai`.
`.codex-plugin/plugin.json` is now only a **compatibility fallback**: it is used when the inline
`extensions.com.openai` object is absent, and the two are **not merged**.

Portable `plugin.json` fields (VERIFIED 2026-12-13, developers.openai.com/codex/plugins/build):
`$schema`, `name` (kebab-case), `version`, `description`, `author` (`name`/`email`/`url`), `homepage`,
`repository`, `license`, `keywords`, `extensions`. Nothing else is documented at the top level.

Codex-specific settings live under `extensions.com.openai`, **not** at the top level:
- `apps` — path to app config (e.g. `"./.app.json"`, "registered MCP server mappings" tied to a connection ID
  registered in ChatGPT; full schema not on the page). Codex-specific, no equivalent in Claude/Cursor
- `hooks` — path, array of paths, inline object, or array of inline objects. If omitted, Codex looks for
  `hooks/hooks.json`. (The hooks page also mentions a `hooks` entry in the legacy `.codex-plugin/plugin.json`.)
- `onboardingSkill` — path to a packaged `SKILL.md`
- `interface` — marketplace display metadata: `displayName`, `shortDescription`, `longDescription`,
  `developerName`, `category`, `capabilities` (e.g. Read, Write), `websiteURL`, `privacyPolicyURL`,
  `termsOfServiceURL`, `defaultPrompt` (array), `brandColor`, `composerIcon`, `logo`

Skills need no manifest field: root `skills/` is discovered. The build page documents root `mcp.json` as a
component file but names no manifest pointer for it.

Legacy `.codex-plugin/plugin.json` form (documented 2026-08; used only when `extensions.com.openai` is absent):
required `name`, `version`, `description`; top-level `skills`, `mcpServers`, `apps`, `interface`, `developerName`,
`capabilities`, `websiteURL`, `privacyPolicyURL`, `termsOfServiceURL`, `composerIcon`, `defaultPrompt`.
Not re-verified in this pass.

## Plugin Directory Structure

```
plugin-root/
  plugin.json                   (manifest; Agent Plugins schema, `extensions.com.openai` for OpenAI settings)
  .codex-plugin/plugin.json     (legacy fallback manifest, used only if extensions.com.openai is absent)
  skills/<name>/SKILL.md        (agent skills)
  mcp.json                      (MCP servers; see MCP section for the `.mcp.json` caveat)
  hooks/hooks.json              (plugin hooks, see caveat below)
  .app.json                     (app connectors — Codex-specific)
  assets/                       (icons, logos, screenshots)
```

## Hook Config Paths

- Repo-level: `<repo>/.codex/hooks.json`
- User-level: `~/.codex/hooks.json`
- System-level (added 2026-12): `/etc/codex/hooks.json` (macOS/Linux), `%ProgramData%\OpenAI\Codex\hooks.json` (Windows)
- `$CODEX_HOME/hooks.json`
- Inline in `config.toml` under `[hooks]`, or in `requirements.toml` for managed hooks
- Non-managed hooks must be trusted through `/hooks` before they run.
- Plugin hooks: `hooks/hooks.json` at the plugin root, or a `hooks` entry (path, array of paths, inline object
  or array of inline objects) under `extensions.com.openai`; a `hooks` entry also works in the legacy
  `.codex-plugin/plugin.json`. Per the build guide they are supported only for plugins
  installed manually in the Codex desktop app, and such plugins are not eligible for the public directory.
- Status: **Enabled by default**. Disable via `[features] hooks = false` in `config.toml`.
  (Flag was previously named `codex_hooks`; renamed to `hooks`. `codex_hooks` still works as a **deprecated alias**.)
  Admins can force hooks off with `[features] hooks = false` in `requirements.toml`.

## Hook Events (14)

SessionStart, SessionEnd, PreToolUse, PostToolUse, UserPromptSubmit, Stop,
SubagentStart, SubagentStop, PermissionRequest, PreCompact, PostCompact,
PreModelRequest, PostModelRequest, Interrupt (last three new as of 2026-12-13)

## Hook Types

`command` and `mcp_tool` (`server`, `tool`, `input`). `prompt` and `agent` types are parsed but silently skipped (not executed).
Handler fields: `async` (default false); `additionalContextLimit` (default 2500); `commandWindows` (alias
`command_windows`, a Windows-specific command).
`timeout` defaults to 600 seconds (including `mcp_tool` handlers), or 1 for `SessionEnd` and `Interrupt` (maximum 3).
The schema directory has only `*.command.*` input schemas (no `mcp_tool` schema); `PreModelRequest` and
`PostModelRequest` appear to share one `model-request` input schema (not opened, so not independently proven).

## Hook Format (.codex/hooks.json)

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "/path/to/script.py",
            "statusMessage": "Checking command",
            "timeout": 600
          }
        ]
      }
    ],
    "SessionStart": [
      {
        "matcher": "startup|resume",
        "hooks": [
          {"type": "command", "command": "/path/to/init.py", "statusMessage": "Loading session"}
        ]
      }
    ]
  }
}
```

Extra fields vs Claude: `statusMessage` (display text), `timeoutSec` (alias for timeout) — **not found in the
current docs in the 2026-12-13 pass (unverified)**; they were documented in 2026-08.
Matchers: PreToolUse/PostToolUse filter on tool_name. SessionStart filters on source (startup|resume). UserPromptSubmit/Stop: matcher not supported.
Multiple matching hooks run **concurrently** (not sequentially).
Output **must** be JSON on stdout when exit 0.

## MCP Format (mcp.json at plugin root)

`mcp.json` is the documented root file. The build guide warns against simply renaming `.mcp.json` to
`mcp.json`, and the plugin-creator scaffold still emits `.mcp.json` — so treat `.mcp.json` as still seen in
the wild, not as removed.

```json
{
  "mcpServers": {
    "name": {
      "command": "npx",
      "args": ["-y", "@scope/server"],
      "env": {"KEY": "value"}
    }
  }
}
```

A second wrapped shape is also accepted: `{"mcp_servers": {...}}` instead of a direct server map.
Per-server install-time policies can also be set via `plugins.<name>.mcp_servers.<server>` in user config
(`enabled`, `enabled_tools`, `disabled_tools`, per-tool `approval_mode`).

Transports: stdio was the only one documented for plugins in 2026-08. **Possibly outdated:** the config reference
documents `mcp_servers.<id>.url` (streamable HTTP) and `oauth.*` for user `config.toml`. Whether a plugin's
`mcp.json` accepts HTTP is unconfirmed.

## Marketplace Format (.agents/plugins/marketplace.json)

```json
{
  "name": "local-example-plugins",
  "interface": {"displayName": "Local Example Plugins"},
  "plugins": [
    {
      "name": "my-plugin",
      "source": {"source": "local", "path": "./plugins/my-plugin"},
      "policy": {"installation": "AVAILABLE", "authentication": "ON_INSTALL"},
      "category": "Productivity"
    }
  ]
}
```

Source types (documented 2026-12-13 in the first pass; **not re-verified in the second pass**; only `local` was stored before):
- `local` — `path`
- `url`
- `git-subdir` — with `ref` or `sha`
- `npm` — `version`, `registry`

Index paths:
- Repo: `$REPO_ROOT/.agents/plugins/marketplace.json`
- Personal: `~/.agents/plugins/marketplace.json`
- Legacy-compatible fallback: `.claude-plugin/marketplace.json`
- Plugin cache: `~/.codex/plugins/cache/$MARKETPLACE/$PLUGIN/$VERSION/`
- Config-registered marketplaces: `marketplaces.<name>.{source, source_type (git|local), ref, sparse_paths}`,
  in system, cloud-managed, user or trusted-project config. A marketplace root "must contain
  `.agents/plugins/marketplace.json`".

Note: Different format from Claude/Cursor — uses `source` object with `source`/`path`, has `policy` object.

## Key CLI Details

- Binary: `codex`
- Non-interactive: `codex exec "prompt"`
- Requires git working tree — use `--skip-git-repo-check` to bypass
- Plugin on/off: `~/.codex/config.toml` under `[plugins."name@marketplace"]` (`enabled`);
  `plugins._default.enabled` sets the default, an explicit per-plugin value overrides it; trusted-project
  settings can override user, cloud-managed and system defaults. Marketplace refresh can still install or
  update configured plugins while they are disabled.
- User config: `~/.codex/config.toml` (`config.yaml` / `config.json` were stored in 2026-08 but every page read
  in 2026-12 mentions only `config.toml` — unverified)
- Plugin commands: `codex plugin add <plugin[@marketplace]>` (`-m`, `--json`), `list` (`--available` requires
  `--json`), `remove`, `marketplace` (`add <source>` with `--ref`/`--sparse`, `list`, `remove`, `upgrade [name]`).
  In the TUI, `/plugins` browses and installs. A new session is needed after install before skills/tools appear.
- `codex exec` flags seen (2026-12): `--dangerously-bypass-hook-trust`, `--ignore-user-config`, `--ignore-rules`,
  `--trust`, `--ephemeral`, `--output-schema`, `--output-last-message/-o`, `--json`, `--worktree`,
  `--approve-for-me/--not-so-yolo`, `--sandbox/-s`, `--profile`, `--oss`; plus `codex exec resume` and `fork`.
- Feature flags (config reference): `hooks`, `apps` (connectors, on by default), `multi_agent` (on by default),
  `goals`, `memories`, `remote_plugin`, `mcp_lazy_stdio_startup`, `network_proxy`, others.

## AGENTS.md, Skills and Custom Agents (not plugin-bundled)

AGENTS.md (agents-md page): global scope is `~/.codex` or `$CODEX_HOME`, the first non-empty of
`AGENTS.override.md` or `AGENTS.md`. Project scope walks from the project root down to the cwd; per directory
at most one file, in order `AGENTS.override.md`, `AGENTS.md`, then `project_doc_fallback_filenames`. Files are
concatenated root-down (deeper wins). Combined cap `project_doc_max_bytes` (default 32 KiB);
`project_root_markers` is also a config key.

Skills (build-skills page): repo `.agents/skills` (cwd up to repo root), user `$HOME/.agents/skills`, admin
`/etc/codex/skills`, plus bundled system skills. `SKILL.md` requires `name` and `description`. Optional
`agents/openai.yaml` sets UI metadata, `policy.allow_implicit_invocation` (default true) and
`dependencies.tools`. Disable via `[[skills.config]]` `enabled = false` by `path` or `name` (last match wins);
`[skills.bundled]` can be disabled per project.

Custom agents (subagents page): standalone TOML files in `~/.codex/agents/` and `.codex/agents/`. Required
`name`, `description`, `developer_instructions`; optional `model`, `model_reasoning_effort`,
`model_reasoning_summary`, `model_verbosity`. The config reference also documents
`agents.<name>.config_file` (TOML layer for that agent role, relative to the declaring config file),
`agents.<name>.description` and `agents.enabled`; the subagents page does not mention `config_file`.

## What Codex Does NOT Support (in plugins)

**Inferred from omission, not stated.** No page read in 2026-12 says plugins cannot bundle these; they are
simply not listed. The plugins overview lists skills, MCP servers, **browser extensions** and hooks (and apps,
via `extensions.com.openai`) as bundle parts.

- Agents/subagents — not listed for plugins (custom agents are standalone TOML, see above)
- Rules — not listed
- Commands — not listed (use skills)
- Delegates — not listed
- LSP servers — not documented

## Coverage gaps (2026-12-13 second pass)

Not read, so anything below may be stale: Oct-Nov 2026 codex-cli release notes (releases page showed only
10-12 Dec, v0.176.1 to 0.178.0-alpha.5); the last ~10k of the CLI reference and ~66k of the config reference
(truncated); hook schemas other than `pre-tool-use` (directory listing may itself be truncated);
`learn.chatgpt.com/docs/plugins/build`, `/config-advanced` and `/subagents` returned 404 (the
`developers.openai.com` forms worked). The `github.com/openai/codex` README has nothing on plugins or hooks.

## Known ynh Discrepancies (as of 2026-08-19)

> **Partly superseded as of 2026-12-13.** The entries below were verified against ynh on 2026-08-19,
> before Codex moved to a root `plugin.json` and `mcp.json`. Checked against ynh `develop`
> (750fa109, 2026-12-13):
> - The default Codex export (`internal/vendor/codex.go`) still writes the legacy
>   `.codex-plugin/plugin.json` with `mcpServers: ./.mcp.json` and `hooks: hooks/codex.json`.
>   Codex treats the `.codex-plugin/plugin.json` form as a fallback. The `.mcp.json` name is a soft
>   difference: the build guide documents a root `mcp.json`, but its own scaffold still emits `.mcp.json`.
> - A separate Agent Plugins export (`internal/agentplugin/`, `internal/exporter/agentplugin.go`,
>   `AgentPlugin: true` on marketplace build) writes the portable layout: root `plugin.json`,
>   `skills/`, root `mcp.json`. For Codex it sets `extensions.com.openai.hooks` to
>   `./com.openai/hooks/hooks.json`, only when the harness has hooks. No other Codex settings are written.
> - ynh keeps its own copy of this reference under `.claude/skills/vendor-adapters/references/`.
>   It is staler than this one (still "Experimental", `codex_hooks` flag, 12 events, "command only").

All previously tracked discrepancies are resolved — verified against `develop` (see
eyelock/ynh#186, and confirmed again via eyelock/ynh#192-#195):

- `.codex-plugin/plugin.json` manifest generation — FIXED (`internal/vendor/codex.go`
  `GeneratePluginManifest`, writes `name`/`version`/`description` plus optional fields)
- Skills export path — FIXED (`Codex.ExportArtifactDirs()` writes `skills/<name>/SKILL.md`
  at plugin root, not `.agents/skills/`; covered by `exporter_codex_test.go`)
- MCP config format — FIXED (`Codex.GenerateMCPConfig` writes JSON `.mcp.json` at
  plugin root, not `.codex/config.toml`)
- Codex marketplace generation — FIXED (`internal/marketplace/marketplace.go` includes
  `codex` in the default vendor list; `Codex.GenerateMarketplaceIndex` emits the
  Codex-specific shape)
- ynh hook format matches Codex spec — OK
- ynh hook path `.codex/hooks.json` matches Codex spec — OK
