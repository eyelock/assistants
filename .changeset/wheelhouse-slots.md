---
"@eyelock-assistants/wheelhouse": minor
---

One count of free sessions. `slots.sh` in the work-graph skill prints
`{wheelhouse: {live, limit}, machine: {live, limit}, free}` from one `ynh ps`, and a failed read gives no free
session. `wheelhouse.json` gains `limits` (`sessions`, default 9, and `reviewers`, default 3). The dispatcher
template, the desk's charter text and the work-graph skill's dispatching steps now start no more sessions than
`free`.

To take it up in an existing Wheelhouse, add the same rule to the desk's and the dispatcher's charters, and have
any script that counts sessions call `slots.sh`.
