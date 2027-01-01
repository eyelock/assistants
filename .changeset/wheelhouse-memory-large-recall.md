---
"@eyelock-assistants/wheelhouse": patch
---

On Linux, a seat with much memory can read it again: `memory.sh recall` passed the hits found so far to `jq` as one argument, which may not be over 131072 bytes. The same is fixed for `memory.sh unmoved` and the doctor's Beads memory check (assistants [#617](https://github.com/eyelock/assistants/issues/617)).
