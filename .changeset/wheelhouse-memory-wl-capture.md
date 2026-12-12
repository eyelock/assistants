---
"@eyelock-assistants/wheelhouse": patch
---

`memory.sh` calls `wl_capture` from `wheelhouse-lib.sh` instead of keeping its own copy of `capture()`, and rule 5 of the `wheelhouse-scripts` skill now names `wl_capture` (assistants #383).
