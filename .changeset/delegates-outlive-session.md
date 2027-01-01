---
"@eyelock-assistants/wheelhouse": patch
---

The `handoff`, `work-graph` and `wake` skills say that a ynh `delegate_to_<seat>` run outlives the session that woke it. A seat records each task id when it starts one (`memory.sh`, new kind `delegation`) and retires the record once it has relayed the result, so the next session of that seat in the same folder relays only the unrelayed runs and any waiting on an answer; the wake does not list delegations and nothing announces them. `ynh ps` shows such a run as `orphaned` while it works, and `ynh reap` stops it (assistants [#604](https://github.com/eyelock/assistants/issues/604)).
