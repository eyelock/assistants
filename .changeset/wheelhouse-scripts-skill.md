---
"@eyelock-assistants/wheelhouse": minor
---

A `wheelhouse-scripts` skill holds the Wheelhouse's own rules for the plugin's shell scripts: one job per script, a size SkillSpector parses whole, source `wheelhouse-lib.sh`, a time limit on every outside call, and no temp files outside the repository. It points to the vetted `bash-defensive-patterns` and `shellcheck-configuration` skills for general bash, and has trigger and output evals. `memory.sh` no longer makes a temp file in `TMPDIR` on every call: it captures a tool's error output in a variable (assistants #240).
