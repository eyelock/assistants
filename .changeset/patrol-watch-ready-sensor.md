---
"@eyelock-assistants/wheelhouse": minor
---

The patrol-watch skill now ships the finished-work sensor, `ready-for-review.sh`, and `watch.sh` runs it on every tick (`READY_SH` overrides it). It prints one `ready-for-review` line for each pull request and head: when a work bead's pull request opens (its `PR:` note) or the head of a pull request a bead is on moves; a review fix first seen at the reviewed head prints nothing. Its memory is `.wheelhouse/ready-for-review.json` and its first run only saves. A failing sensor prints one `ready-for-review failed` line for a run of failures, and the watch still patrols without the script (assistants #483).
