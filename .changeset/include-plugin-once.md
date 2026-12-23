---
"@eyelock-assistants/wheelhouse": patch
---

add-seat says a plugin is included once for the whole harness, profiles included (a profile's includes add to the harness's, and a second include declares every sensor twice, so ynh refuses the harness). The doctor gains a "plugin included once" warning, in `static-checks.sh`, for a harness or profile that includes one plugin twice; refresh reports it through its doctor step (assistants #492).
