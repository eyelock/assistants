---
"@eyelock-assistants/wheelhouse": patch
---

The script coverage test matches a script's file name literally, escaping every regular expression character and not only the dot. A test-only change (code scanning alert 6).
