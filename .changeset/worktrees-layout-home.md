---
"@eyelock-assistants/wheelhouse": minor
---

The worktrees skill's `worktrees.json` layout expands a leading `~/` or `$HOME/` to the home directory, so a layout can name a home-relative scratch root outside every checkout (assistants #419). Before, a tilde stayed literal and the layout was taken as relative to the checkouts' parent.
