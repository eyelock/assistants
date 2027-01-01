---
"@eyelock-assistants/wheelhouse": patch
---

`worker-conduct` tells a worker to sign off where a repository checks DCO: `git commit -s` for new commits, and `git rebase --signoff` from the merge base, then a push with `--force-with-lease`, for commits already made (assistants #589).
