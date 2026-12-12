---
"@eyelock-assistants/wheelhouse": patch
---

The comms skill, and the "name things fully" rule that add-seat and create-wheelhouse write into a Wheelhouse's constitution and charters, no longer tell seats to give local paths in full everywhere they write. A local path in full (`/Users/...`) stays in what stays on the machine (chat, beads, memory notes, handoffs); anything posted to GitHub (pull request descriptions, reviews, comments, issues, commit messages) carries repository-relative paths only, never a `/Users/...`, `~/...` scratch or worktree, or `/tmp/...` path. The diataxis house rule, the tutorial and the evals follow.
