---
"@eyelock-assistants/wheelhouse": minor
---

The plugin ships `hooks/guard.sh`, its guard dispatcher, as a `before_tool` hook, with the `shared-checkout` guard. It reads the tool call, runs each guard and stops at the first that objects, saying what to do instead. `guards.mode` in `wheelhouse.json` picks `block` (exit 2) or `log` (the call runs and one line is appended to `.wheelhouse/guard.log`); `guards.overrides` puts one guard in `log`. `shared-checkout` refuses `git switch`, `checkout`, `commit` and `reset` in a shared checkout, `git stash` anywhere, `git worktree prune`, `move`, `lock`, `repair` and `remove --force` on a shared repository, a branch there without the seat's prefix, and `Edit` or `Write` into a shared checkout; it reads `git -C <path>` and `cd <path> &&`. Each including seat needs `labels.seat` and one `ynh trust accept`.
