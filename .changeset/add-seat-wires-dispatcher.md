---
"@eyelock-assistants/wheelhouse": minor
---

add-seat wires every seat into the `delegates_to` of the seat that wakes it, by roster group and role and never by name: the desk wakes every seat whose group is not `worker`, the seat whose role is `dispatcher` wakes every worker (found by role, so a renamed dispatcher works the same), and the desk wakes workers when there is no dispatcher. The new `add-seat/scripts/waker.sh` finds the waker and writes the entry (roster model, `auto_approve: all` for a worker), held back on a trial. The dispatcher starter-team template now carries the "wake only through `delegate_to_<worker>`" and clean-ending brief rules, and create-wheelhouse documents the wiring. The doctor gains two warnings: a seat with no entry in its waker's `delegates_to`, and an entry for a seat not on the roster (assistants #429).
