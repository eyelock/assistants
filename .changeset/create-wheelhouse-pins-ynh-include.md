---
"@eyelock-assistants/wheelhouse": patch
---

`create-wheelhouse` writes the ynh include in the desk's manifest with a `ref` (the installed ynh release's tag), so a new Wheelhouse passes the blocking `includes-pinned` sensor, and the sensor test now runs over the skill's starter manifest, roster and `wheelhouse.json` rather than `wheelhouse.json` alone (assistants #317).
