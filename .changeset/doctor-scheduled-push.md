---
"@eyelock-assistants/wheelhouse": minor
---

The `doctor` skill no longer warns when `dolt.auto-push` is off and tells the reader to turn it on. With auto-push off it reports the "work graph shared" check as information: accepted when a script, harness or workflow in `scripts/`, `harnesses/`, `.github/workflows/` or `.agents/` runs `bd dolt push` (a scheduled push), and, when none is found, naming both options (turn auto-push on, or schedule a push). `create-wheelhouse` and the build-a-wheelhouse guide now name a scheduled push as an accepted way to share, beside auto-push (assistants #355).
