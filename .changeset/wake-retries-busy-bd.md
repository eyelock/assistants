---
"@eyelock-assistants/wheelhouse": patch
---

A wake no longer gives up on its first fast failure when bd is busy for a moment (seats woken together contend on bd): the Dolt-remote check, bd sync, the four work-graph reads and the session bead's read and take are tried again, up to three times with a growing pause, inside their existing limits (`wl_retry`, in the work-graph skill's `wheelhouse-lib.sh`; a call that gave up at its limit or hit a stale guard is not tried again). A sync that still fails now says why beside "Not synced" (the check gave up, or bd sync's exit code and first line) (assistants #363).
