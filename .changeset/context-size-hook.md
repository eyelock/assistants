---
"@eyelock-assistants/wheelhouse": minor
---

A context-size hook, so long-running seats hand off before their context grows long (assistants #511). `seat-conduct` ships `scripts/context-size.sh` (`before_prompt` and `after_tool`) and states the hand-off; `create-wheelhouse` gives the hook to the desk and `add-seat` to a dispatcher. Claude Code only. An existing Wheelhouse adds the two hook entries to those seats' manifests and accepts their trust again.
