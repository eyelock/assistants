---
"@eyelock-assistants/wheelhouse": patch
---

The starter-team templates now put release work in a gated order (assistants #587). The releaser gets a dated scope go naming the commit before any release work, asks again only if commits were taken in after it, and has the verifier run last, on the final release commit. The programme manager answers each scope request with go or no-go and a must-fix list. The verifier is woken when the release commit is final, not when preparation starts. Seats already made from these templates keep their charters until edited by hand.
