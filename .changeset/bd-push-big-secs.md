---
"@eyelock-assistants/wheelhouse": patch
---

The work-graph skill's `bd-push.sh` bounds the first push after a garbage collection by `--big-secs` (default 900) instead of `--secs` (120). A GC rewrites the store's table files, so the next push uploads them again (about 660 MB, 311 seconds on a real store) and a 120-second bound cancelled it every run. Any GC attempt now marks the next push "pending" in the GC stamp (`.wheelhouse/bd-gc.json`); a pending push gets the big bound, and the flag clears only when a push succeeds, so a big push that timed out is tried again at the big bound. The GC interval is now a Wheelhouse setting: `--gc-every` defaults to a day (1440 minutes, was an hour, which made every push a big one), and `BD_PUSH_GC_EVERY` sets the Wheelhouse's own, which the flag beats. The patrol-watch skill and `watch.sh` say what a tick's push can now take (assistants #482).
