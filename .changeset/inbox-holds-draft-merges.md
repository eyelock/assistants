---
"@eyelock-assistants/wheelhouse": patch
---

A merge item whose pull request went back to draft no longer stays in the human's inbox. `inbox.sh show` asks gh about each merge item's pull request and, when it is back in draft, closed, merged or conflicting with its base, leaves it out of `beads` and lists it under `held` with the reason (the relay line tells the desk to say it is held, not to ask for it); it returns by itself once the pull request is ready, and nothing is written to the graph. An item whose state gh cannot read is kept, never hidden on a guess. `inbox.sh assign --kind merge` now ends the merge bead's description with what happens when the pull request re-enters draft, so a reader of the bead knows. A Wheelhouse's own `ready-for-merge.sh` files its merge bead through `inbox.sh assign`, so it gets the note once it runs the updated script (assistants #395).
