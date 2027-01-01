---
"@eyelock-assistants/wheelhouse": patch
---

The doctor now checks what every seat and the desk load from ynm at session start. It reports an error for any `ynm hook session-start` with no `--namespace` (which loads every seat's notes, even beside a correct hook), for a harness that does not load `seat/<command>` or loads another seat's notes, for no block size and for a Wheelhouse with no name. It does not check the namespace a seat saves in.

An existing Wheelhouse will see these errors until its harnesses are mended: leave each one hook, `ynm hook session-start --namespace seat/<command> --namespace common=15% --namespace user=10%`, and set `context.size` in `.ynm/config.json`.
