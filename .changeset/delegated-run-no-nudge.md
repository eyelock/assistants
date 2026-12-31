---
"@eyelock-assistants/wheelhouse": patch
---

A delegated run (`YNH_DELEGATION_RECORD` is set) sends no `SendMessage` nudge: what it sends is held and not delivered. It records the ask and names it in its final report. The comms, seat-conduct and work-graph skills and `ask.sh`'s help say so, and in a delegated run the `nudge` line of `ask.sh open` says that instead of giving an address to message (assistants [#579](https://github.com/eyelock/assistants/issues/579)).
