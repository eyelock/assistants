---
"@eyelock-assistants/wheelhouse": minor
---

Upgrading a Wheelhouse from before 0.4.0, and known limits:

- Scripts are no longer copied into a Wheelhouse. Seats run them where ynh installed them, in the `scripts/` folder of the skill that owns each, so a Wheelhouse's own `scripts/` holds no plugin script. The doctor warns about each leftover copy: delete it.
- `refresh --update` now runs `ynh update` and copies no script, and its `--plugin` option is gone. Its report no longer carries `pluginScriptsDiffer`, `pluginScriptsCopied` or `pluginScriptsKept`.
- The session-start and session-end hooks that `create-wheelhouse` and `add-seat` write found `wake.sh` at `scripts/wake.sh` before; they now find the installed one. A Wheelhouse made before 0.4.0 still has the old hooks, so run `refresh` once on each seat to rewrite them.
- A seat holds one live session: a second start of the same seat, whether a new session, a subagent or a delegate, is refused with exit 4 and a block naming the holder. After a crash the hold stays until a start is forced with `wake.sh --force`, which only a human, or the desk after checking the seat's named session is absent from `ListAgents`, may do; a seat never forces its own.
- `bd` 1.3.0 or later is required (the doctor fails on an older one), for `bd update --if-assignee` and `--if-status`.
- Known issue: [assistants #257](https://github.com/eyelock/assistants/issues/257), a kept script's diff is cut at 60 lines, so the local change that caused the keep is often not shown. It is still open; it concerns the script keeping that `refresh --update` did in 0.3.0 and that 0.4.0 removes.
