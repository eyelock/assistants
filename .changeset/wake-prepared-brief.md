---
"@eyelock-assistants/wheelhouse": minor
---

A Wheelhouse can wake its seats with ynm's prepared brief: `wheelhouse.json`'s `wake` (`full`, the default, or `brief`), overridden for one seat by `seat_wake`. With `brief` and ynm memory, `wake.sh` prints beads, asks and the inbox and no memory section; ynm's session-start hook prints the memory. With Beads memory nothing changes. create-wheelhouse and add-seat set up the ynm hook and configuration, and the doctor checks them (ynm 0.6.7 or later) (assistants #512).
