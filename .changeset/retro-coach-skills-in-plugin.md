---
"@eyelock-assistants/wheelhouse": minor
---

The plugin ships the `coach` and `retro` skills, the fortnightly retro cycle, so a Wheelhouse no longer keeps its own copies (assistants #303). `retro` is each seat's side: the scripted health check (`scripts/health.sh`, with its test and evals), the two rounds on the seat's retro bead, the reflection and the dream, and a reference page each for the desk, a watching seat and a worker. `coach` is the coach's side: filing a cycle's beads and its go-ahead, opening each seat's retro, the follow-ups, a 1:1, the review, the report. Both are written by role (the coach, the desk, the dispatcher, the reviewer) and by the Wheelhouse's own `repo:` label, so no seat name is baked in; `health.sh` reads the roster from `wheelhouse-lib.sh`'s `WL_ROSTER_REL` and takes the Wheelhouse's own repository name from its directory.
