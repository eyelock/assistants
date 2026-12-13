---
"@eyelock-assistants/wheelhouse": patch
---

Make the wl_retry "seats calling together" test's no-queue control stop depending on the scheduler's timing, with a stand-in that holds its gate for 1.5s. A failure now names the half that failed (queued or control), every call's exit code and the stand-in's gate log.
