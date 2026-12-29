---
"@eyelock-assistants/wheelhouse": patch
---

`worktree.sh add` makes a new branch with no upstream (`git worktree add --no-track`), so it no longer tracks its base and a plain push cannot go to `develop` (assistants #550). Push the branch the first time with `git push -u origin <branch>`.
