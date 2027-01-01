---
"@eyelock-assistants/wheelhouse": patch
---

The doctor's "beads memory shared" check no longer reports a Dolt remote that bd could not read (busy or failed, in embedded or proxied-server mode) as "no Dolt remote" with the advice to add one. It gives the unreadable remote its own warning, as the "work graph shared" check does.
