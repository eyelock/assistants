---
"@eyelock-assistants/apple-calendar": patch
---

The read-only guard now holds on Codex as well as Claude Code. Its matcher used a negative look-ahead, which Codex cannot parse, so Codex dropped the hook and ran on. The matcher now covers every tool of the server, and the hook's command lets only the six read tools through, blocking whenever it cannot read the tool's name (it needs `jq`, which macOS ships). The harness says it is not supported on other vendors.
