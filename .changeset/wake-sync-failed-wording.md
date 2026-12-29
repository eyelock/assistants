---
"@eyelock-assistants/wheelhouse": patch
---

A wake whose ynm sync or bd sync failed now says plainly "Sync failed, showing local state", gives the ynm sync's own reason beside "Not synced" (its exit code and first line, as bd sync's already was, and both when both fail), and no longer reads an empty local memory as a first session when the memory sync failed: it says the memory sync failed and the seat may not be new, and points the seat to recall by hand instead of the birth skill. The cause of the failures reported in assistants #407 is not one thing in the plugin: the contention (many headless seats syncing one Dolt remote) is already met by the bd queue, and a worker's wake leaves the work-graph sync out; a ynm sync in a session with no terminal may fail on git credentials (a seat reported this, not reproduced here), which the plugin cannot fix and the wake now names (assistants #407).
