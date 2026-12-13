---
"@eyelock-assistants/vendor-harness": minor
---

Refresh every vendor reference from a full second-pass sync (2026-12-13), add OpenCode as a supported run target, and deprecate Cursor.

OpenCode (2.x only) gets `references/opencode.md` and a fifth column in the support matrix. It is a run target, not a publishing target: no plugin manifest, no marketplace, no Agent Plugins support. The reference was checked model-free against a local v2.5.1 binary in an isolated config; anything needing a model call is marked unverified. It also records nine places where ynh's own OpenCode reference is stale against 2.5.1.

Cursor is deprecated and no longer actively tracked. `cursor.com/docs/*` now redirects to `docs.grok.com` (Grok Build), and the changelog says "Cursor is now Grok Build". `cursor.md` keeps a doc-level scan and a deprecation banner.

Codex: the portable root `plugin.json` is primary and `.codex-plugin/plugin.json` a non-merged fallback; `apps`, `hooks` and `interface` live under `extensions.com.openai`; 14 hook events and the `mcp_tool` type; new AGENTS.md, skills and custom-agent notes. Claude Code: 35 hook events and new handler fields, plugin subagents ignore `hooks`, `mcpServers` and `permissionMode`, `agents` takes `.md` files only. Copilot: Agent Plugins 1.0 layout, corrected skill precedence, and new format sections.

Copilot marketplace guidance is now version-aware. Re-probed on the installed CLI with `marketplace add` and `browse`: `git-subdir` was rejected on 1.0.80 but is accepted on 1.0.117 and 1.0.125, `archive` is accepted on 1.0.125 only, and `npm` and `command` are still rejected. Install was not tested. `AGENTS.md`, `plugin-audit` and two evals are updated to match; this repo's own Copilot index is unchanged. `copilot plugins list` now works.

Everything else is read from vendor documentation and labelled doc-level in the references. The evals were reworded where they asserted the old facts and were not re-run.
