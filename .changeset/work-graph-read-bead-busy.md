---
"@eyelock-assistants/wheelhouse": patch
---

`ask.sh` and `inbox.sh` no longer report a busy or failing `bd` as "no bead <id>". Reading a bead goes through one shared `wl_read_bead`, which tries a busy `bd` again and then says which it was: "no bead <id>" only when `bd` says the bead does not exist, otherwise that `bd` timed out or failed, with its own message.
