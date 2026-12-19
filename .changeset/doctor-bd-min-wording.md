---
"@eyelock-assistants/wheelhouse": patch
---

The doctor's "beads version" error and row, and the `WL_BD_MIN` comment, no longer say a session hold relies on `bd update --if-assignee` and `--if-status`: the hold is a local file, and only the claim, ask and close-merged scripts use the guards.
