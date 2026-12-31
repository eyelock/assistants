---
"@eyelock-assistants/wheelhouse": patch
---

The CI watcher's failure beads can now be built and closed. A pull request's CI or conflict bead carries the pull request's URL as its `external_ref`: its worker pushes to that pull request, and the patrol's close-on-merge closes it when that merges. A default-branch failure's bead has no `external_ref` and the `housekeeping` label, so `open-pr.sh` opens a pull request for it. The worker of a pull request's CI bead notes `PR: <url>` on it once the fix is pushed, so it counts as waiting on a merge, not as busy or abandoned. A CI watcher seated earlier keeps its old charter: copy the "Where a CI bead's fix goes" list into it.
