---
"@eyelock-assistants/media-management": patch
---

Scripts no longer feed `grep -q` from a pipe (shellcheck 0.12 SC2337: under pipefail the writer can take SIGPIPE and flip the status); they read it with `<<<` or `< <(cmd)` instead (assistants #357).
