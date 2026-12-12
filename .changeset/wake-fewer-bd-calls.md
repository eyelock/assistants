---
"@eyelock-assistants/wheelhouse": minor
---

A seat starts faster when bd is busy (assistants #396). The wake reads the work graph with two `bd` calls, not four: one list of the seat's closed and in-progress beads (the 50 updated most recently) and one `bd ready --limit 0` for everyone, split by assignee in the script. A worker's wake no longer runs the Dolt-remote check or `bd sync` (`sync.sh --no-work-sync`, passed by `wake.sh` for the `workers` group): the patrol's push and every session's end sync keep the work graph's remote current, and `bd sync` was 22.6 s under load; its memory still syncs. `wake.sh --sync` or `WAKE_WORKER_SYNC=1` puts the work sync back, and the desk and the crew sync as before. The wake's documented worst case falls from 584 to 544 seconds. Worker wakes are not staggered: the per-Wheelhouse bd queue already serialises seats that start together, and a fixed delay would add wait without removing any.
