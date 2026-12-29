---
"@eyelock-assistants/wheelhouse": minor
---

The hand-off limit follows the seat's context level: 250,000 tokens at `small`, 400,000 at `medium` or with no level, and 600,000 at `large` (assistants #545). `CONTEXT_HANDOFF_LIMIT` still overrides it. On a model whose window is below the limit the vendor compacts first: set the variable below the window there.
