---
"@eyelock-assistants/wheelhouse": minor
---

The patrol closes a bead whose pull request has merged. A new `skills/patrol/scripts/close-merged.sh` runs after the record sensors on every patrol that saves its snapshot: each open bead whose `PR: <url>` note names a merged pull request is closed with the reason "pull request merged at `<sha>`", after releasing its holder's claim (a merge releases it; no `--force`). A review fix bead, a blocked bead, a human's inbox bead, an ask, a retro and a session bead are left open and named, and a close bd refuses puts the claim back and shows as an `error` change. Each close is a `bead-closed` change; `--no-close` skips it. Tested against a fixture work graph and a stub `gh` (assistants #316).
