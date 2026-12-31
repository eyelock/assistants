---
"@eyelock-assistants/wheelhouse": patch
---

`wl_capture` splits a command's output by position, so capturing large output takes well under a second on macOS bash 3.2. Its `${var#pattern}` expansions took quadratic time there: a 1.2 MB memory recall did not finish in 200 s.
