# Claude Code (Anthropic) — Vendor Reference

> Second-pass refresh 2026-12-13: doc-level only (code.claude.com pages fetched), not probed against a binary.
> Not read: per-event hook input/output schemas, hooks-in-skills limits, the plugins/loading and plugin CLI pages.

## Documentation URLs

- CLI Reference: https://code.claude.com/docs/en/cli-reference
- Plugins Overview: https://code.claude.com/docs/en/plugins
- Plugins Reference: https://code.claude.com/docs/en/plugins-reference
- Plugin Marketplaces: https://code.claude.com/docs/en/plugin-marketplaces (as of 2026-12-13 this page links out to the split pages below)
- Marketplace Reference: https://code.claude.com/docs/en/plugins/marketplace-reference.md (entry fields, source types, reserved names)
- Create a Marketplace: https://code.claude.com/docs/en/plugins/create-marketplace.md
- Hooks Guide: https://code.claude.com/docs/en/hooks-guide
- MCP Servers: https://code.claude.com/docs/en/mcp
- Skills: https://code.claude.com/docs/en/skills
- Manifest Reference: https://code.claude.com/docs/en/plugins/manifest-reference (same content as plugins-reference)
- Hooks Reference: https://code.claude.com/docs/en/hooks
- Settings: https://code.claude.com/docs/en/settings-reference (the keys moved here; `/docs/en/settings` no longer lists them as of 2026-12-13)
- Subagents: https://code.claude.com/docs/en/sub-agents
- Official Plugins: https://github.com/anthropics/claude-plugins-official

## Plugin Format

Manifest: `.claude-plugin/plugin.json`
Only `name` is required. Optional: `version`, `description`, `author`, `homepage`, `repository`, `license`, `keywords`,
`displayName`, `metadata`, `$schema`, `dependencies`, `defaultEnabled`, `channels`, `userConfig`,
`experimental.themes`, `experimental.monitors`.
New as of 2026-12-13: `engines` (`{"claude-code": semver}`; v2.0.15–2.1.75 reject it), `network.hosts` (v2.1.328+),
`icon`, `documentationUrl`, `supportUrl`, `privacyPolicyUrl`, `termsOfServiceUrl` (directory listing only),
`types` (mods), `experimental.evals`.
Unknown top-level keys are stripped with a validate warning. Unknown keys inside `userConfig`, `channels`,
`lspServers` or `monitors` entries are **fatal**: the plugin does not load.

Component pointers in manifest (paths relative to plugin root):
- `skills` — path to skills directory; ADDS TO the default `skills/` scan
- `commands` — path to commands directory (legacy, prefer skills); REPLACES default scan. Also accepts an object map of name to `source` or `content`
- `agents` — path or array of **`.md` file paths only; directories are not accepted** (corrected 2026-12-13); REPLACES default scan
- `workflows` — path to workflows directory; REPLACES default scan
- `outputStyles` — path to output styles; REPLACES default scan
- `hooks` — file path, inline object, or an array of either; MERGES with `hooks/hooks.json`. A hooks *file* needs the top-level `"hooks"` wrapper; an inline object must not have it
- `mcpServers` — `.json` path, `.mcpb`/`.dxt` bundle path or URL, inline map, or an array of these; MERGES with default; later server names replace earlier
- `lspServers` — path to LSP config or inline object; MERGES with default
- `userConfig` — user-configurable options (substituted into configs)
- `skills` also accepts `"."` for the plugin root

Single-skill plugin convention: a `SKILL.md` at the plugin root (no `skills/` dir) is auto-loaded.
`claude plugin init` scaffolds a skills-directory plugin that auto-loads without a marketplace/install step.

## Plugin Directory Structure

```
plugin-root/
  .claude-plugin/plugin.json    (manifest, only name required)
  skills/<name>/SKILL.md        (agent skills)
  commands/<name>.md            (legacy skills)
  agents/<name>.md              (subagents)
  workflows/<name>.js           (workflows; was listed as .json — docs say .js as of 2026-12-13)
  output-styles/                (output styles)
  themes/                       (theme JSON files, new)
  monitors/monitors.json        (background monitors)
  hooks/hooks.json              (hook config)
  .mcp.json                     (MCP servers)
  .lsp.json                     (LSP servers)
  bin/                          (executables added to PATH)
  settings.json                 ("agent" and "subagentStatusLine" keys supported — UNVERIFIED, see Known Limitations)
```

A `CLAUDE.md` at the plugin root is not loaded (validate warns). `bin/` is on PATH while the plugin is enabled.

## Hook Events (35)

SessionStart, Setup, UserPromptSubmit, UserPromptExpansion, PreToolUse, PermissionRequest, PermissionDenied,
PostToolUse, PostToolUseFailure, PostToolBatch, Notification, SubagentStart, SubagentStop,
TaskCreated, TaskCompleted, Stop, StopFailure, TeammateIdle, InstructionsLoaded,
ConfigChange, CwdChanged, DirectoryAdded, FileChanged, WorktreeCreate, WorktreeRemove,
PreCompact, PostCompact, Elicitation, ElicitationResult, MessageDisplay, SessionEnd,
PreSkillShellCommand, Interrupt, PreModelSwitch, PostModelSwitch (last four new as of 2026-12-13)

`PreSkillShellCommand` can block a skill's injected shell command; `PreModelSwitch` can block a model switch;
plain stdout on `PostModelSwitch` is added as context.

## Hook Types

command, http, prompt, agent, mcp_tool

Hooks can also be declared directly in Skill frontmatter and Subagent frontmatter,
not just hooks.json/settings.json. Hooks from settings, managed settings and plugins also run inside subagents.

Handler fields (2026-12-13): common `type`, `if` (one permission-rule string), `timeout` (seconds), `statusMessage`,
`once` (honoured only in skill frontmatter).
- `command`: `args` (exec form: no shell, `${CLAUDE_PLUGIN_ROOT}` substituted per element; without it, shell form),
  `async`, `asyncRewake` (wakes Claude on exit 2), `shell` (bash|powershell), `onFailure` (continue|block, v2.1.295+)
- `http`: `url`, `headers`, `allowedEnvVars`, `onFailure`. 2xx + JSON body is parsed; 2xx plain text, non-2xx and
  connection failures are non-blocking unless `onFailure: "block"`
- `mcp_tool`: `server`, `tool`, `input`, `onFailure`. A plugin-bundled server must use the scoped name
  `plugin:<plugin>:<server>`. Skipped on SessionStart at launch and on every Setup (MCP not yet connected)
- `prompt` / `agent`: `prompt`, `model`; `$ARGUMENTS` is the input placeholder. Agent hooks are still experimental
- Env vars in hook commands: `CLAUDE_PROJECT_DIR`, `CLAUDE_PLUGIN_ROOT`, `CLAUDE_PLUGIN_DATA`. In plugin hooks
  `${user_config.*}` works only in exec form; in shell form use `$CLAUDE_PLUGIN_OPTION_<KEY>`

Exit codes: 0 success (JSON on stdout applied); 2 blocking error (stderr is the reason; which events can block varies);
other = non-blocking error. `PreToolUse` stays blocked on exit 2 even if the JSON says allow. `WorktreeCreate`: any
non-zero fails creation. JSON must be a single object on stdout. Universal JSON fields: `continue`, `stopReason`,
`suppressOutput` (documented "no effect"), `systemMessage`, `terminalSequence` (new). `additionalContext`,
`systemMessage`, `initialUserMessage` are capped at 10,000 characters each.

Governance: `allowManagedHooksOnly`, `allowedHttpHookUrls`, `httpHookAllowedEnvVars`.

## Hook Format (hooks/hooks.json or settings.json)

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {"type": "command", "command": "/path/to/script.sh", "timeout": 600}
        ]
      }
    ]
  }
}
```

## MCP Format (.mcp.json at plugin root or project root)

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

Transports (2026-12-13): stdio, http, sse (deprecated), ws (new; header auth only, no OAuth, no `claude mcp add --transport`).
A `url` entry with no `type` is read as stdio and **fails**: set `"type": "http"|"sse"|"ws"` explicitly.
Scopes: local, project (`.mcp.json`), user; precedence local, project, user, plugin, claude.ai connectors; the
`managedMcpServers` managed setting ranks above all (v2.1.259+).
New server fields: `headersHelper`, `timeout` (ms), `alwaysLoad`, `oauth` (`clientId`, `callbackPort`, ...);
`${VAR:-default}` expansion in `command`, `args`, `env`, `url`, `headers`. Credential vars such as `ANTHROPIC_API_KEY`
read as empty in remote `url`/`headers`.
Plugin servers register as `plugin:<plugin>:<server>`; tools are `mcp__plugin_<plugin>_<server>__<tool>`. Hook matchers
written against the bare server key never fire for plugin servers. `${CLAUDE_PLUGIN_ROOT}`, `${CLAUDE_PLUGIN_DATA}`,
`${CLAUDE_PROJECT_DIR}` are substituted in `command`/`args`/`env` and in `url`/`headers`/`headersHelper`.
Not checked: whether an unwrapped server map (no `mcpServers` key) is accepted.

## Subagent Frontmatter

Required: `name` (max 256 chars, no `:`, no leading `-`), `description`. Existing: `tools`, `model`, `permissionMode`,
`mcpServers`, `hooks`, `skills`. New as of 2026-12-13: `disallowedTools`, `maxTurns`, `autoCompactWindow`,
`memory` (user|project|local), `background`, `omitClaudeMd`, `effort` (low|medium|high|xhigh|max),
`isolation: worktree`, `color`, `initialPrompt`, `experimental.cacheTtl`.
`model`: sonnet, opus, haiku, fable, a full model ID, or `inherit`. `permissionMode`: default, acceptEdits, auto,
dontAsk, bypassPermissions, plan, or `manual` (alias for default). Unknown fields are silently ignored.

**Plugin subagents ignore `hooks`, `mcpServers`, `permissionMode` and `initialPrompt`** (a documented security
restriction). Ship hooks in the plugin's `hooks/hooks.json` and MCP servers in its `.mcp.json` instead. Plugin agents
are scoped `plugin:name` or `plugin:subdir:name`; subfolders of `agents/` are scanned recursively. Scope priority:
managed, `--agents` JSON, `.claude/agents`, `~/.claude/agents`, plugin. `--agents` JSON takes `prompt` plus the fields.

## Skill Frontmatter

All optional: `name`, `description`, `when_to_use`, `argument-hint`, `arguments`, `disable-model-invocation`,
`user-invocable`, `allowed-tools`, `disallowed-tools`, `model`, `effort`, `context` (fork), `agent`, `background`,
`hooks`, `paths`, `shell`, `metadata`, `license`, `compatibility`. Claude Code ignores unknown fields; claude.ai
uploads accept only `name`, `description`, `license`, `compatibility`, `metadata`, `allowed-tools` and fail hard on others.

## Marketplace Format (.claude-plugin/marketplace.json)

```json
{
  "name": "marketplace-name",
  "owner": {"name": "Org"},
  "plugins": [
    {"name": "plugin-name", "source": "./plugins/plugin-name", "description": "...", "version": "1.0.0"}
  ]
}
```

Added or clarified as of 2026-12-13 (doc-level, from plugins/marketplace-reference.md; not tested):
- Names: marketplace and plugin names allow `.`, `_` and `-`. The reserved-name list has grown.
- Entry fields: `engines` (`claude-code` semver range, v2.1.323+; Claude Code 2.0.15 to 2.1.75 **reject** a
  marketplace that has it), `defaultEnabled`, `displayName`, `relevance`, `dependencies`, `headers`, `headersHelper`.
- Top-level fields: `renames`, `forceRemoveDeletedPlugins`, `allowCrossMarketplaceDependenciesOn`.
- Source objects: `sha` is a full 40-char lowercase SHA and wins over `ref`. `archive` needs HTTPS.
  `npm` refuses git addresses and `file:` paths. Submodule-aware clone needs v2.1.295+.
- A marketplace-entry `hooks` field must be an inline object, not a file path.
- Source types are unchanged: relative path, `github`, `url`, `git-subdir`, `npm`, `archive`, `command`.

## Key CLI Flags

- `--plugin-dir <path>` — load a directory, a `.zip` archive, or a folder of plugins (v2.1.265+); one path per flag, repeatable
- `--add-dir <path>` — grants file read AND edit access (not read-only). Most `.claude/` config is not discovered from it, but `.claude/agents/` and skills are loaded
- `--append-system-prompt <text>` — inject instructions (sibling `--append-system-prompt-file` is new)
- `--bare` — skips hooks, skills, custom commands, subagents, MCP servers, auto memory and CLAUDE.md; skills in an `--add-dir` directory still load
- `--mcp-config <path>` — load MCP servers from JSON files or strings, space-separated
- `--permission-mode <mode>` — default, acceptEdits, plan, auto, dontAsk, bypassPermissions, manual (alias for default, v2.1.200+)
- `--dangerously-skip-permissions` — skip tool execution prompts
- `--plugin-url <url>` — load a hosted `.zip` plugin for the session (repeatable; also space-separated URLs)
- New and plugin/hook relevant: `--agents` (JSON), `--init`, `--init-only`, `--maintenance` (these three trigger Setup hooks),
  `--hook-label`, `--setting-sources`, `--settings`, `--disallowed-tools`, `--tools`. Many other new flags not catalogued

## Settings Governance Keys (new)

`strictKnownMarketplaces`, `blockedMarketplaces`, `allowedChannelPlugins`,
`disableCommandPluginSources`, `disableBundledSkills`, `disableAllHooks`
(all six confirmed still present on settings-reference, 2026-12-13). `strictKnownMarketplaces` also has the alias
`allowedMarketplaces`; `allowedChannelPlugins` entries may be `"plugin@marketplace"` strings (v2.1.267+);
`disableCommandPluginSources` defaults on under `allowManagedHooksOnly`; `disableAllHooks` cannot disable managed hooks.

New plugin-related keys: `allowManagedHooksOnly`, `strictPluginOnlyCustomization` (`.agents`, `.hooks`, `.mcp`, `.skills`),
`channelsEnabled`, `pluginTrustMessage`, `pluginConfigs`, `pluginSuggestionMarketplaces`, `appendPlugins`/`prependPlugins`
(org mods), `skillOverrides`, `disableSkillShellExecution`, `syncClaudeAiPlugins`, `syncClaudeAiSkills`,
`allowedHttpHookUrls`, `allowManagedMcpServersOnly`, `managedMcpServers`, `enabledPlugins`, `extraKnownMarketplaces`.

## Known Limitations for ynh

- UNVERIFIED (2026-12-13): `--plugin-dir` auto-activates skills/commands but NOT hooks/MCP (need `/plugin enable` + `/reload-plugins`). plugins/create only says the plugin "loads"; no fetched page supports or refutes the hooks/MCP limit
- UNVERIFIED (2026-12-13): plugin `settings.json` supports `agent` and `subagentStatusLine` keys (not hooks). Neither term appears on any fetched page and plugin-root `settings.json` is absent from the standard layout table; plugins/loading was not fetched
- Claude doesn't read AGENTS.md natively — export writes CLAUDE.md with `@AGENTS.md` import to bridge this
- Environment vars available: `${CLAUDE_PLUGIN_ROOT}`, `${CLAUDE_PLUGIN_DATA}`
