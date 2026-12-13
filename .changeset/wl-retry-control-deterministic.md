---
"@eyelock-assistants/wheelhouse": patch
---

Make the wl_retry "seats calling together" test's no-queue control deterministic: the bd stand-in's gate is released only by the call that took it, even when cut off, and the control makes one try per call.
