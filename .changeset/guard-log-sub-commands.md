---
"@eyelock-assistants/wheelhouse": minor
---

The outward, pr, force and work-graph guards' (and the shared-checkout guard's) log mode now says enough to judge whether they can be enforced ([assistants #497](https://github.com/eyelock/assistants/issues/497)). A compound call (`&&`, `;`, `|`, a newline) is judged one sub-command at a time, and each guard line is `<time> <seat> <guard> <sub-command> | rule: <the rule that matched>`. The actor is the seat whose harness ran the call, read from the folder the hook was installed in, and only then the inherited `$YNH_LABELS`, so a delegate is no longer logged as the seat that delegated to it. A call no guard objects to is logged too, as `<time> <seat> inward <command>`, so the log shows it was judged; the guard-log sensor skips those lines. Block mode is unchanged.
