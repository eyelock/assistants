---
"@eyelock-assistants/wheelhouse": minor
---

The wake block prints the seat's scratch home (`<scratch_root>/<seat>`, `~` and `$HOME` expanded) when the Wheelhouse's `worktrees.json` has a `scratch_root`, and gives it as `scratchHome` in the JSON (null without one), so a headless seat with no Claude scratchpad learns where to work (assistants #419).
