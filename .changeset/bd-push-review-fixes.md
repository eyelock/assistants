---
"@eyelock-assistants/wheelhouse": patch
---

The doctor's "work graph shared" check counts the plugin's own patrol-watch push (the work-graph skill's `bd-push.sh`) as a scheduled push, so a proxied-server Wheelhouse with no script of its own is no longer warned. The patrol-watch skill, `watch.sh` and `bd-push.sh` now say what a tick's push does in both modes, including the hourly GC and its 300s bound.
