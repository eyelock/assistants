# Retro: the desk

You follow `SKILL.md`, with these differences. `<desk>` is your own command.

- Your own retro runs in a desk session a human opens with `ynh run <desk> --focus retro`. It never
  runs by itself and is never started on a schedule.
- Holding the coach's retro is a different session: `ynh run <desk> --focus coach`. The coach skill
  says what to do there.
- In round 1, after your own open beads, clear what only the desk can:
  - **Unread reports** (`ask.sh show`): relay the ones the human still needs to decide, act on or
    know about, and retire every one (`memory.sh forget --id <id> --reason "..."`), including any
    whose bead has closed or whose pull request has merged.
  - **Shared facts** (`memory.sh recall --shared --limit 100`): every seat reads these at wake.
    Forget what is out of date, with a reason, and merge what repeats.
  - **Stale beads nobody is working on:** unassigned ready beads, and beads another seat has held
    in progress with no change for a fortnight. Close what is no longer relevant and re-route the
    rest. Ask the human before closing one they asked for.
