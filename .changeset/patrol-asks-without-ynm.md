---
"@eyelock-assistants/wheelhouse": patch
---

The patrol's ask-overdue read no longer depends on ynm: `ask.sh show` takes `--no-reports`, which leaves the desk's report notes out and never reads ynm, and `patrol.sh` passes it, so a slow or missing ynm cannot fail the patrol's ask check or add its wait to each tick. The plugin's seat-conduct, patrol, worker-conduct and wake skills now say a report is a ynm note the desk retires, and that a worker reports only what no sensor sees (assistants #459).
