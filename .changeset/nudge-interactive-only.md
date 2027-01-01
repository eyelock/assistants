---
"@eyelock-assistants/wheelhouse": patch
---

`ask.sh open` gives the address of a live interactive session only. A seat with just a headless run live (a delegate or a one-shot) gets an empty `session` and a `nudge` line that says not to message it, since the message is held for approval and not delivered. The line, its help, and the comms, work-graph and seat-conduct skills now say the same rule, and that a `delegate_to_<seat>` task is not a nudge (assistants [#519](https://github.com/eyelock/assistants/issues/519)).
