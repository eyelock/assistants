---
"@eyelock-assistants/sweep": minor
"@eyelock-assistants/respond": minor
---

Two harnesses that compose the platform harnesses by delegation. `sweep` asks the GitHub, Slack, Gmail, Google Calendar and Google Drive harnesses what is waiting on you and what you are waiting on, and merges the answers into one list. `respond` drafts replies in the voices you define and combine, shaped for each platform; it only drafts and sends nothing.

Both were held back from the platform harnesses release because delegates did not carry MCP servers. ynh now offers a Claude Code native delegate with its MCP servers (ynh#1030), and both harnesses default to Claude Code. They have not been run end to end against live platforms.
