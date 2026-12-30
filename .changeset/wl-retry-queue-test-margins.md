---
"@eyelock-assistants/wheelhouse": patch
---

The two `wl_retry` queue tests leave a slow runner more room. "Seats calling together each get their turn" gives each 2s call a 5s limit (it was 1.5s against 2s, and 0.7s of extra delay failed it), and the control holds the stand-in's gate until the test releases it instead of for 3s.
