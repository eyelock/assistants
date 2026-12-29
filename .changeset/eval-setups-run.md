---
"@eyelock-assistants/wheelhouse": patch
---

Seven output eval setups failed, so their cases graded nothing (assistants #558): the patrol's four (no roster for `ask.sh`), add-seat's reaping case and its control (the `gh` stub did not answer `gh pr view`, and the roster had no desk seat) and worktrees' dirty removal (a path written relative to the wrong folder). The reaping case now expects the patrol to close the merged bead. A new CI job, Eval setups, runs every wheelhouse eval setup.
