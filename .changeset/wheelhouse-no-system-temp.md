---
"@eyelock-assistants/wheelhouse": patch
---

wake's `sync.sh` and work-graph's `ask.sh` no longer make temp files in `TMPDIR` or `/tmp` (wheelhouse-scripts rule 5): `sync.sh` takes its two syncs' results through one substitution, and `ask.sh` captures bd's error text with the new `wl_capture` in `wheelhouse-lib.sh`.
