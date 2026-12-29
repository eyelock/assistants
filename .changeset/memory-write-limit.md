---
"@eyelock-assistants/wheelhouse": patch
---

`memory.sh` gives ynm writes (`remember`, `supersede`, `pin`, `forget`) their own limit, `WL_YNM_WRITE_SECS` (120), because a `ynm remember` takes about 30s and was killed at the 30s read limit, failing `ask.sh` reports and notes. `wl_capture` now says "timed out: the call hit its time limit" when a call is killed at its limit, instead of an empty error (assistants #490).
