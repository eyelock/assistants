---
"@eyelock-assistants/wheelhouse": patch
---

`ask.sh open` prints the real session address of the seat that answers: the `ynh:<uuid>` of its live session from `ynh ps` (matched by harness `<source>--<command>`, the interactive session before a delegate), so a nudge arrives instead of going to `<wheelhouse>-<command>`, a name a live session does not have. With no live session it prints an empty `session` and a nudge that says so; only where `ynh ps` is unavailable does it fall back to `<wheelhouse>-<command>` (assistants #367).
