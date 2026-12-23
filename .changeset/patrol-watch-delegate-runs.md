---
"@eyelock-assistants/wheelhouse": minor
---

The patrol watch reports the watching session's own delegate runs. The patrol-watch skill ships `delegate-runs.sh`, which `watch.sh` runs on every tick (`DELEGATE_SH` overrides it): it reads `ynh ps` only, and prints one `delegate-ended` line for each run that stops (`ended`, `dead` or `orphaned`) and one `delegate-question` line for each open question. Its first run saves the runs already stopped and prints any open question; a missing or unknown session id, or a failed `ynh ps`, prints one `delegate-runs failed` line for a run of failures. `watch.sh --delegates-only` runs that check alone, for a session that does not hold the patrol, and `--owner` names the session when `YNH_SESSION_ID` is not its own (assistants #507).
