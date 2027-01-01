---
"@eyelock-assistants/wheelhouse": patch
---

`ask.sh show` reads blockers with `bd dep list` only for asks whose `bd list` row has `dependent_count` above 0, so a graph with 157 open asks costs 3 `bd` calls instead of 158 and no longer queues them all at bd's gate (assistants #452). The output is unchanged; a row with no count is still read.
