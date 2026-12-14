---
name: vendor-adapters
description: Master cross-vendor reference for Claude Code, Codex, Copilot CLI and OpenCode (Cursor deprecated) harness formats — support matrix, manifest and marketplace paths, marketplace source types, documentation URLs, and the verified known-gaps table (including where a vendor's own docs are wrong). Use when comparing vendors, porting a plugin from one vendor to another, or keeping the references current.
---

This is the single source of truth for how harness artifacts map across Claude Code, Codex, GitHub Copilot CLI and OpenCode. Cursor is deprecated (it is being renamed Grok Build) and is no longer actively tracked; see references/cursor.md. OpenCode is a supported *run target* with no plugin manifest or marketplace, so only the matrix applies to it. Use it when comparing vendor behavior, checking format compatibility, or running a vendor sync update.

## Vendor Documentation URLs

### Claude Code (Anthropic)

| Area | URL |
|------|-----|
| CLI Reference | https://code.claude.com/docs/en/cli-reference |
| Plugins Overview | https://code.claude.com/docs/en/plugins |
| Plugins Reference | https://code.claude.com/docs/en/plugins-reference |
| Plugin Marketplaces | https://code.claude.com/docs/en/plugin-marketplaces |
| Hooks Guide | https://code.claude.com/docs/en/hooks-guide |
| MCP Servers | https://code.claude.com/docs/en/mcp |
| Settings Reference | https://code.claude.com/docs/en/settings-reference (the keys moved here from `/settings`) |
| Subagents | https://code.claude.com/docs/en/sub-agents |
| Official Plugins Repo | https://github.com/anthropics/claude-plugins-official |

### OpenAI Codex

| Area | URL |
|------|-----|
| Plugins Overview | https://developers.openai.com/codex/plugins (redirects to learn.chatgpt.com/docs/*) |
| Plugin Build Guide | https://developers.openai.com/codex/plugins/build (served directly, not redirected) |
| Hooks | https://developers.openai.com/codex/hooks (redirects to learn.chatgpt.com/docs/*) |
| CLI Reference | https://developers.openai.com/codex |
| GitHub Repo | https://github.com/openai/codex |
| Hook Schemas | https://github.com/openai/codex/tree/main/codex-rs/hooks/schema/generated |

### Cursor (deprecated)

Cursor is deprecated and no longer actively tracked; `cursor.com/docs/*` now redirects to `docs.grok.com` (branded Grok Build). See references/cursor.md.

| Area | URL |
|------|-----|
| Plugin Template | https://github.com/cursor/plugin-template |
| Official Plugins Repo | https://github.com/cursor/plugins |
| Marketplace | https://cursor.com/marketplace |
| Plugins Reference | https://cursor.com/docs/reference/plugins |
| MCP Servers | https://cursor.com/docs/context/mcp |
| Rules (.mdc) | https://cursor.com/docs/context/rules |
| Hooks | https://cursor.com/docs/hooks |
| Subagents | https://cursor.com/docs/subagents |
| CLI | https://cursor.com/cli |
| Forum: .agents/ support | https://forum.cursor.com/t/support-for-agent-folder-compatibility/154167 |

### GitHub Copilot CLI

| Area | URL |
|------|-----|
| Product Page | https://github.com/features/copilot/cli |
| About CLI Plugins | https://docs.github.com/en/copilot/concepts/agents/copilot-cli/about-cli-plugins |
| Creating a Plugin | https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-creating |
| Creating a Marketplace | https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/plugins-marketplace |
| Plugin Reference | https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-plugin-reference |
| Command Reference | https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference |
| Programmatic Reference | https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-programmatic-reference |
| Config Directory Reference | https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference |
| Hooks Reference | https://docs.github.com/en/copilot/reference/hooks-reference |
| Custom Agents Configuration | https://docs.github.com/en/copilot/reference/custom-agents-configuration |
| Agent Skills | https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills |
| Custom Instructions | https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-custom-instructions |
| MCP Servers | https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-mcp-servers |
| Issue Tracker | https://github.com/github/copilot-cli |

### OpenCode (2.x only)

| Area | URL |
|------|-----|
| Docs | https://opencode.ai/v2/docs (subpages: config, agents, skills, commands, mcp-servers, plugins, build/plugins/server, rules, permissions, cli, migrate-v1) |
| Changelog | https://opencode.ai/changelog |
| Releases | https://github.com/anomalyco/opencode/releases |

### Cross-Vendor Standards

| Area | URL |
|------|-----|
| Agent Skills | https://agentskills.io |
| AGENTS.md Spec | https://github.com/agentsmd/agents.md |
| .agents/ Folder Spec | https://github.com/agentsfolder/spec |
| MCP Spec | https://modelcontextprotocol.io/specification/2025-03-26 |
| Agent Plugins 1.0 (Open Plugin Spec) | https://github.com/agentplugins/agent-plugins-spec |

## Vendor Support Matrix

Quick-lookup: what each vendor supports. For format details see references/.

Provenance: cells reflect vendor documentation read on 2026-12-13, not binary probes, except for the Copilot CLI
behaviour recorded in references/copilot.md "Verified Behaviour", which was probed on v1.0.80 (2026-08-24, now
stale). On 2026-12-13 the marketplace source types and `copilot plugins list` were re-probed on v1.0.117 and
v1.0.125 (add and browse only, installs not tested), and the source-type table below quotes those results.
references/known-gaps.md says which rows still need a re-probe. Cursor is deprecated and its column is from a doc-level scan only. OpenCode (v2.5.1) was probed model-free against a local binary; what needs a model call is marked unverified in references/opencode.md.

| Artifact | Claude Code | Cursor (deprecated) | Codex | Copilot CLI | OpenCode 2.x |
|----------|-------------|--------|-------|-------------|-------------|
| Skills | ✓ full | ✓ full | ✓ full | ✓ full (also reads `.claude/skills`) | ✓ `skills/`; also reads `.claude/skills`, `.agents/skills` |
| SubAgents | ✓ full | ✓ full (`name`+`description`) | ✗ not in plugins | ✓ full (`agents/*.md` or `*.agent.md`) | ✓ `agents/*.md`, strict frontmatter (`model` must be `provider/model`, comma-string `tools:` skips the agent) |
| MCP | ✓ stdio + HTTP + WS (SSE deprecated) | ✓ stdio + SSE + OAuth | ✓ stdio; HTTP documented in `config.toml`, unconfirmed in plugin `mcp.json` | ✓ stdio/local + HTTP + SSE | ✓ `mcp.servers` local + remote (Streamable HTTP); Code Mode by default |
| Hooks | ✓ 35 events, 5 types | ✓ 21 events, flat format | ✓ 14 events, `command` + `mcp_tool` | ✓ 14 events, 3 types, `version: 1` | ✗ no declarative hooks; TypeScript plugin API (`.opencode/plugins/`) |
| Startup Context | ✓ CLAUDE.md + rules/ | ✓ .cursor/rules/*.mdc | ✓ AGENTS.md only | ✓ AGENTS.md + CLAUDE.md + copilot-instructions.md | ✓ AGENTS.md (CLAUDE.md fallback) + `instructions` key |
| Rules in plugins | ✓ .claude/rules/*.md | ✓ .mdc with frontmatter | ✗ not supported | ~ `*.instructions.md` with `applyTo` | ✗ no rules concept |
| Commands | ✓ legacy (prefer skills) | ✓ commands/*.md | ✗ not supported | ~ manifest field only, format undocumented | ✓ `commands/*.md` |
| LSP | ✓ .lsp.json | ✗ | ✗ | ✓ lsp.json / .github/lsp.json | not checked |

## Manifest and Marketplace Path Resolution

Copilot CLI reads Claude Code's manifest paths as a fallback, which is why a Claude plugin
often installs into Copilot unchanged.

| Vendor | Plugin manifest | Marketplace index |
|--------|-----------------|-------------------|
| Claude Code | `.claude-plugin/plugin.json` | `.claude-plugin/marketplace.json` |
| Cursor | `.cursor-plugin/plugin.json` | `.cursor-plugin/marketplace.json` |
| Codex | root `plugin.json` (Agent Plugins; `.codex-plugin/plugin.json` is a non-merged fallback) | `.agents/plugins/marketplace.json` (`.claude-plugin/marketplace.json` accepted as a legacy fallback) |
| Copilot CLI | `.plugin/` → `plugin.json` → `.github/plugin/` → `.claude-plugin/` | `marketplace.json` → `.plugin/` → `.github/plugin/` → `.claude-plugin/` |
| OpenCode 2.x | none (no manifest; a config directory via `OPENCODE_CONFIG_DIR` or `.opencode/`; plugin *code* installs with `opencode plugin add`) | none; does not read Agent Plugins |

## Marketplace Source Types — the Claude ↔ Copilot trap

Copilot CLI will read `.claude-plugin/marketplace.json`, but the two vendors do not accept
the same `source` discriminators. An unrecognised type fails **the whole index**, not just
that entry, so one bad row makes every plugin in the marketplace uninstallable from Copilot.

| `source` type | Claude Code | Copilot CLI (tested, v1.0.80) |
|---------------|-------------|-------------------------------|
| relative path string | ✓ | ✓ |
| `github` object | ✓ (no `path`) | ✓ (supports `path`) |
| `url` object | ✓ (no `path`) | ✓ |
| `git-subdir` object | ✓ (only Claude type with `path`) | ✗ **rejected — fails whole file** on v1.0.80; ✓ accepted on v1.0.117 and v1.0.125 (add/browse only, 2026-12-13) |
| `npm` object | ✓ | ✗ **rejected** |
| `archive` object | ✓ | ✗ **rejected** on v1.0.80 and v1.0.117; ✓ accepted on v1.0.125 (https required; add/browse only) |
| `command` object | ✓ | ✗ **rejected** |

Copilot accepted exactly three on v1.0.80: relative path, `github`, `url`. On v1.0.125 it also accepts `git-subdir` and `archive`; `npm` and `command` are still rejected (2026-12-13, add/browse only, install not tested).

Plugin names must be kebab-case for Copilot; a dot (e.g. `wordpress.com`) also fails the whole
index unless the plugin opts into Open Plugin Spec via `$schema`.

Portable choice: relative paths. For a git subdirectory, Copilot wants
`{"source": "github", "repo": "o/r", "path": "sub/dir"}` (or the `OWNER/REPO:PATH` install
string) while Claude wants `{"source": "git-subdir", "url": …, "path": …}` — no single row
satisfies both, so publish a Copilot-safe `.github/plugin/marketplace.json` alongside the
Claude one.

See references/copilot.md for the full detail and the upstream issues.

## Format Mapping Tables

(See references/ directory for full format details — anthropic.md, cursor.md (deprecated), codex.md, copilot.md, opencode.md)

## Known Gaps

All gaps live in one table: references/known-gaps.md. Each gap entry:
- Priority: HIGH / MED / LOW
- Description: what's wrong or missing
- Vendor: which vendor
- Status: OPEN / RESOLVED / MITIGATED / WITHDRAWN / PARTIAL / DEPRECATED (with a dated note); a short qualifier may follow after a comma, such as `OPEN, RE-PROBE NEEDED` or `OPEN, PARTLY DONE`

## Update Workflow

When vendor documentation changes:

1. Use fetch-vendor-docs skill to retrieve current docs from URLs above
2. Compare against stored references in this skill's references/ directory
3. Identify: what changed, what's new, what was removed
4. Update affected reference files
5. Use flag-vendor-gaps skill to update gap table
