---
"@eyelock-assistants/wheelhouse": patch
---

add-seat says a plugin is included once for the whole harness, profiles included (a profile's includes add to the harness's, and a second include can declare every sensor twice: ynh before 0.19.0 refuses the harness for any repeat, and 0.19.0 or later merges one at the same git, path and `ref` but refuses one at a different `ref`). The doctor gains a "plugin included once" warning, in `static-checks.sh`, for a harness or profile that includes one plugin twice; refresh reports it through its doctor step (assistants #492).
