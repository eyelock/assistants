---
"@eyelock-assistants/wheelhouse": patch
---

The wl_retry test "seats calling together each get their turn" no longer flakes on ubuntu. Its no-queue control raced four calls for a stand-in's gate and on a loaded runner failed: the failing run showed three calls holding the gate at once (exit codes 0,0,0,142), and why they overlapped is not established. The control is now a separate two-call test that does not depend on how the scheduler orders late calls: the first call holds the gate, the second starts after it has the gate, and with the queue off the second is cut off (142) while with the queue on it finishes. Closes #426.
