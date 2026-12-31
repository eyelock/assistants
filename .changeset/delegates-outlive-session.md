---
"@eyelock-assistants/wheelhouse": patch
---

The `handoff`, `work-graph` and `wake` skills say that a ynh `delegate_to_<seat>` run outlives the session that woke it. A seat may hand off while one runs, with its task id in the notes; the next session of that seat in the same folder finds it with `delegate_list`, since the wake does not list delegations and nothing announces them. `ynh ps` shows such a run as `orphaned` while it works, and `ynh reap` stops it (assistants [#604](https://github.com/eyelock/assistants/issues/604)).
