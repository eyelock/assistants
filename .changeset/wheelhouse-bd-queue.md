---
"@eyelock-assistants/wheelhouse": patch
---

Seats that wake together no longer lose their bd reads to "bd busy". bd lets one process in at a time and makes the rest wait inside the call: measured against a 20-second limit, a read waited about 1 second alone, up to 8 seconds at 6 seats and up to 42 seconds at 10, so the limit cut off the late ones. `wl_retry` now makes each call wait its turn in a queue (one lock folder per Wheelhouse, `.beads/wl-bd.lock`, for at most `WL_QUEUE_SECS`, 60) before its limit starts, and its pauses between tries carry up to a second of jitter. `ask.sh show` reads through `wl_retry` too, and the wake's wait for the desk's asks is 90 seconds (`WAKE_ASK_SECS`) so it covers the queue (assistants #387).
