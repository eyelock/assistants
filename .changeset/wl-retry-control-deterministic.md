---
"@eyelock-assistants/wheelhouse": patch
---

Make the wl_retry "seats calling together" test's no-queue control deterministic: the bd stand-in holds its gate for 1.5s, so only the first of four calls can finish inside the 2s limit however the scheduler delays them. A failure now names the half that failed (queued or control), every call's exit code and the stand-in's gate log.
