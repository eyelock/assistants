---
"@eyelock-assistants/wheelhouse": minor
---

The plugin now carries the patrol watch and the scheduled push. A `patrol-watch` skill's `watch.sh` runs the patrol skill's `patrol.sh` every 300 seconds, prints only news, and runs the work-graph skill's new `bd-push.sh` (a bounded `bd dolt push` for a Wheelhouse that turned bd's auto-push off) each tick; both have tests. A failing patrol with nothing on stderr now says why in a short line (the error items' detail) instead of repeating its whole JSON list, and the skill's no-background-watch step names the real command, `ask.sh open --kind report` (assistants #417). The patrol's `pin-bump-due` is grouped by include URL and pin: one entry for each pin across all manifests, with `seats` and `manifests` listing who holds it, from the new `patrol-pins.sh`, so one bump bead covers it. The snapshot's `pins_reported` keys are now repository, pin and tag, so a pin already reported shows once more after the upgrade.
