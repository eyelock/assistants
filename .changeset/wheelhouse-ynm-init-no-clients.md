---
"@eyelock-assistants/wheelhouse": patch
---

A Wheelhouse is now set up with `ynm init --no-clients`. Plain `ynm init` also registered a ynm server for the Wheelhouse's folder and wrote ynm hooks, with no seat's settings; Claude Code used that server in place of the seat's, so a save by the memory tool that named no namespace went to `user/<id>`, which every seat loads (assistants [#634](https://github.com/eyelock/assistants/issues/634)). The doctor now reports such a server or hook as an error, with the command that removes it, and reports a user-scope Claude Code `ynm` server unless every harness sets `mcp_isolation`.

**A Wheelhouse made with 0.6.0 or earlier:** stop its seats, move it to this release, then run the doctor in the Wheelhouse and run each fix it prints, in your own terminal. By hand: in the Wheelhouse's folder, `claude mcp remove --scope local ynm`, and delete the `ynm hook` entries from `.claude/settings.local.json`. If you use OpenCode or Pi there, also remove `mcp.ynm` from `opencode.json` and delete `.pi/extensions/ynm.ts`. Then look in your own notes (`ynm recall --namespace user/<your id>`) for any a seat saved there, and move or retire them.
