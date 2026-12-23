---
"@eyelock-assistants/sweep": minor
"@eyelock-assistants/respond": minor
---

Two harnesses that compose the platform harnesses by delegation. `sweep` asks the GitHub, Slack, Gmail, Google Calendar and Google Drive harnesses what is waiting on you and what you are waiting on, and merges the answers into one list. `respond` drafts replies in the voices you define and combine, shaped for each platform; it only drafts and sends nothing.

A `before_tool` hook keeps each parent to reading local files, loading skills and asking its delegates. It holds on Claude Code only (Codex drops it) and does not reach into a delegate's session. Both work on Claude Code only, and have not been run end to end against live platforms.
