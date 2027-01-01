---
"@eyelock-assistants/wheelhouse": patch
---

The desk's wake prints a "Retro cycle due" section after the inbox, from the first Tuesday after an open "Go-ahead for retro cycle" bead was filed (worked out from the bead's creation day; `WAKE_TODAY=YYYY-MM-DD` overrides today), with `retroDue` in the JSON (null for other seats). `inbox.sh show` now carries each bead's `createdAt` (assistants #433).
