---
"@eyelock-assistants/wheelhouse": patch
---

The Wheelhouse guard hook (`hooks/guard.sh`) reads a `git push` where it runs (assistants #575). The `outward` guard now follows `cd`, so a push from a seat's own worktree is no longer recorded as a push from the Wheelhouse's protected branch. A redirection (`2>&1`, `>log`) is no longer read as an argument and no longer cuts the command at its `&`: `git push origin 2>&1` from a protected branch is now refused, and `git branch 2>&1` in a shared checkout is no longer read as creating a branch.

It also skips the options of `cd` and its `--`, follows a bare `cd` and `cd -`, and no longer crashes under bash 3.2 on `git branch` or `git fetch` with no argument in a shared checkout.
