---
"@eyelock-assistants/wheelhouse": minor
---

New `report` skill: `report.sh` prints the Wheelhouse's board from the record alone (what needs a human, what is blocked, what has stalled, the pull requests in play, what is done since the last report), with `--map` to append the initiative map and `--stalls` for the hourly check (exit 10 on new stalls, 11 when a read failed). `initiatives.sh` shows each open epic with its goal, its `stage:<designing|building|releasing|verifying|done>` label and beads done of total, lists open beads under no initiative, and `resolve <bead>` names a bead with its initiative. Both name roles, never seats, source `wheelhouse-lib.sh`, bound every `bd` and `ynh` call and make no temp file. The programme manager's starter-team charter now keeps the initiative map and leads its reports with initiatives. A Wheelhouse no longer needs its own copy.
