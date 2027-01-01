---
"@eyelock-assistants/wheelhouse": patch
---

The patrol judges only the newest result of each check on a pull request, so a superseded run (cancelled or failed, then passed) no longer keeps it red. `push` and `pull_request` runs of one job stay two checks (assistants #578).
