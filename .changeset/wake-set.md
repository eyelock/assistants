---
"@eyelock-assistants/wheelhouse": minor
---

`wake.sh --seat <command> --set small|medium|large` prints as JSON what the seat would receive at a wake of that size: the wake block, ynm's block for the namespaces its session-start hook names, the work beside them, and each memory's id and reason. It only reads: no hold, no sync, no memory or bead changed (assistants #526).
