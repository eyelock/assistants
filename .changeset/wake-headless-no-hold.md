---
"@eyelock-assistants/wheelhouse": patch
---

A headless delegate run no longer takes the seat's session hold or is refused by it: wake.sh skips the hold when ynh marks the run as a delegate (`YNH_DELEGATION_RECORD`, or `WAKE_HEADLESS=1`), reporting `session.state: headless`, and `--end` releases nothing. Several headless runs of one seat (the desk's parallel reviews, the dispatcher's parallel workers) proceed together, while an interactive session still takes the hold and refuses a second interactive one (assistants #410).
