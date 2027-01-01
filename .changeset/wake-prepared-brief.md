---
"@eyelock-assistants/wheelhouse": minor
---

A Wheelhouse can wake its seats with ynm's prepared brief: `wheelhouse.json`'s `wake` (`full`, the default, or `brief`), overridden for one seat by `seat_wake`. With `brief` and ynm memory, `wake.sh` prints beads, asks and the inbox and no memory section; ynm's session-start hook prints the memory. With Beads memory nothing changes. It needs no session-start hook of its own: create-wheelhouse and add-seat add the ynm configuration it needs, and the doctor checks that configuration and ynm's version (0.8.1 or later) (assistants #512).
