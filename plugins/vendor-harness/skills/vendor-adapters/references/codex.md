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

Fields below were documented for the `.codex-plugin/plugin.json` form (2026-08) and have not been
re-verified against the root `plugin.json` schema:
Required: `name`, `version`, `description`.
Optional: `author`, `homepage`, `repository`, `license`, `keywords`, `skills`, `mcpServers`, `apps`, `interface`,
`developerName`, `capabilities`, `websiteURL`, `privacyPolicyURL`, `termsOfServiceURL`, `composerIcon`, `defaultPrompt`.

Component pointers in manifest:
- `skills` — path to skills directory (e.g. `"./skills/"`); optional, root `skills/` is discovered by default
- `mcpServers` — path to MCP config (e.g. `"./mcp.json"`; was `./.mcp.json` before 2026-12)
- `apps` — path to app config (e.g. `"./.app.json"`) — Codex-specific, no equivalent in Claude/Cursor
- `interface` — display metadata for marketplace (displayName, shortDescription, category, brandColor, logos, screenshots)

## Plugin Directory Structure

```
plugin-root/
  plugin.json                   (manifest; Agent Plugins schema, `extensions.com.openai` for OpenAI settings)
  .codex-plugin/plugin.json     (legacy fallback manifest, used only if extensions.com.openai is absent)
  skills/<name>/SKILL.md        (agent skills)
  mcp.json                      (MCP servers; was `.mcp.json`)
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
- Plugin hooks live at `hooks/hooks.json`. Per the build guide they are supported only for plugins
  installed manually in the Codex desktop app, and such plugins are not eligible for the public directory.
- Status: **Enabled by default**. Disable via `[features] hooks = false` in `config.toml`.
  (Flag was previously named `codex_hooks`; renamed to `hooks`.)

## Hook Events (14)

SessionStart, SessionEnd, PreToolUse, PostToolUse, UserPromptSubmit, Stop,
SubagentStart, SubagentStop, PermissionRequest, PreCompact, PostCompact,
PreModelRequest, PostModelRequest, Interrupt (last three new as of 2026-12-13)

## Hook Types

`command` and `mcp_tool` (`server`, `tool`, `input`). `prompt` and `agent` types are parsed but silently skipped (not executed).
New handler fields: `async`; `additionalContextLimit` (default 2500).
`timeout` defaults to 600 seconds, or 1 for `SessionEnd` and `Interrupt` (maximum 3).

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

Extra fields vs Claude: `statusMessage` (display text), `timeoutSec` (alias for timeout).
Matchers: PreToolUse/PostToolUse filter on tool_name. SessionStart filters on source (startup|resume). UserPromptSubmit/Stop: matcher not supported.
Multiple matching hooks run **concurrently** (not sequentially).
Output **must** be JSON on stdout when exit 0.

## MCP Format (mcp.json at plugin root; `.mcp.json` before 2026-12)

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
Per-server install-time policies can also be set via `plugins.<name>.mcp_servers.<server>` in user config.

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

Source types (documented 2026-12-13; only `local` was stored before):
- `local` — `path`
- `url`
- `git-subdir` — with `ref` or `sha`
- `npm` — `version`, `registry`

Index paths:
- Repo: `$REPO_ROOT/.agents/plugins/marketplace.json`
- Personal: `~/.agents/plugins/marketplace.json`
- Legacy-compatible fallback: `.claude-plugin/marketplace.json`
- Plugin cache: `~/.codex/plugins/cache/$MARKETPLACE/$PLUGIN/$VERSION/`

Note: Different format from Claude/Cursor — uses `source` object with `source`/`path`, has `policy` object.

## Key CLI Details

- Binary: `codex`
- Non-interactive: `codex exec "prompt"`
- Requires git working tree — use `--skip-git-repo-check` to bypass
- Plugin on/off: `~/.codex/config.toml` under `[plugins."name@marketplace"]`
- User config: `~/.codex/config.toml` or `config.yaml` or `config.json`

## What Codex Does NOT Support (in plugins)

- Agents/subagents — NOT supported in plugin format
- Rules — NOT supported in plugin format
- Commands — NOT supported (use skills)
- Delegates — NOT supported
- LSP servers — NOT documented

## Known ynh Discrepancies (as of 2026-08-19)

> **Partly superseded as of 2026-12-13.** The entries below were verified against ynh on 2026-08-19,
> before Codex moved to a root `plugin.json` and `mcp.json`. Checked against ynh `develop`
> (750fa109, 2026-12-13):
> - The default Codex export (`internal/vendor/codex.go`) still writes the legacy
>   `.codex-plugin/plugin.json` with `mcpServers: ./.mcp.json` and `hooks: hooks/codex.json`.
>   Codex now treats these as a fallback / old names.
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
