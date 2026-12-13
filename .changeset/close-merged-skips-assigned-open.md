---
"@eyelock-assistants/wheelhouse": patch
---

The patrol's close-merged.sh no longer fails on every tick for an open bead that is assigned to someone but not claimed (bd refuses the close to anyone but the assignee). It names the bead as skipped, with the reason, and leaves it to its assignee: a merged pull request on such a bead, an acceptance bead for one, may not mean the work is done.
