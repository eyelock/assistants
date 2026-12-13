---
"@eyelock-assistants/wheelhouse": minor
---

The `work-graph` skill ships `ready-for-merge.sh`, the reviewer's step after a ✅ verdict: it sets the pull request's merge label, takes it out of draft and files its merge bead through `inbox.sh assign`, refusing (and changing nothing) when a merge bead is already open, the pull request is merged or closed, or the label is missing from the repository. A Wheelhouse no longer needs its own copy. `wheelhouse.json` gains an optional `merge_labels` key mapping each merge method to the label that names it (default `"merge commit"` to `merge: merge commit` and `squash` to `merge: squash`), read by `wl_conf` and checked by the doctor.
