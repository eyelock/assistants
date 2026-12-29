---
"@eyelock-assistants/wheelhouse": minor
---

`wheelhouse.json` gains `patrol_pushes_work` (true or false, default false). When a Wheelhouse sets it to true, because another process (ynw's patrol) keeps the work graph's remote current, `sync.sh --end` (and so `wake.sh --end`) skips the work-graph sync, whose pull holds bd's gate and runs out its limit under load, and still syncs memory. It reports `work: skipped` and a `skipped` line saying why, so a session end never looks like a failed sync; with the Beads backend, where memory and work are one database, it skips both and says so. Unset or false, behaviour is unchanged (assistants #453).
