---
"@eyelock-assistants/wheelhouse": patch
---

The wl_retry test "seats calling together each get their turn" no longer flakes on ubuntu. Its no-queue control raced four calls for a mkdir gate, and on a loaded runner three calls could hold the stand-in's gate at once, so none was cut off. The control is now one call against a bd that outlasts its limit, which is cut off (142) every time. Closes #426.
