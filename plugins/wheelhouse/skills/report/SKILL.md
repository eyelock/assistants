---
name: report
description: The standard Wheelhouse report and initiative map - what needs a human, what is blocked, what has stalled, each open pull request in play and what is done since the last report, built from the record only; and each open epic (an initiative) with its goal, stage and beads done of total, with `resolve` to name a bead with its initiative. Use at the desk's wake after the inbox, when asked what is going on, what is waiting or why work stopped, to lead a report with initiatives, and for the hourly stall check that wakes the dispatcher.
allowed-tools: Bash Read
permissions:
  - network
---

# Report

`<skills>/report/scripts/report.sh` (`<skills>` is the folder holding this skill's folder; run it from
the Wheelhouse's root or with `--dir`) prints one board, built only from the record: beads (claims,
labels, `PR:` notes, ask and inbox beads), `ynh ps` (live sessions), the patrol snapshot
`.wheelhouse/patrol.json` and the initiative map. Never rebuild the picture from memory, and never
from a seat's say-so. It names roles, never seats: whoever the roster seats as dispatcher is the one
a stall wakes.

## The board

1. **Needs you**: open inbox beads, oldest first, with age. A merge shows only when its pull request is
   out of draft and green; the rest are counted.
2. **Blocked**: each open bead that blocks others (and is not blocked itself), what it holds up, and for
   how long.
3. **Stalled**: the overnight case. A ready bead while a worker slot is free (cap 3, `REPORT_WORKER_CAP`);
   a pull request with no movement for N hours (default 4, `--stall-hours`); a review fix pushed with no
   re-review open; a pull request with no review bead that is out of draft, or a draft whose work bead
   carries its `PR:` note (the worker is done: review happens on drafts); a seat whose session hold (a file in `.wheelhouse/sessions`) has no
   live session (a delegate runs under its parent's harness name, so check before forcing); a patrol
   snapshot older than twice its interval.
4. **In play**: a count by stage (building, in review, fix needed, awaiting review, reviewed, ready to
   merge; the stage reads the latest `review <sha7> ✅|❌|❓` note on a pull request's work bead, and
   falls back to review and merge beads for old ones), then the pull requests that need someone, oldest first, with owner seat, idle time and CI.
5. **Done**: beads closed, and pull requests merged, since the last report.

Movement of a pull request is the latest update of any bead that names it: the patrol holds no push times.

## Running it

```bash
bash <skills>/report/scripts/report.sh                  # the board (one screen; long sections fold to "and N more")
bash <skills>/report/scripts/report.sh --map            # the board, then the initiative map (the desk runs this form after the inbox)
bash <skills>/report/scripts/report.sh --since 12h      # done since a time (epoch, ISO or Nh/Nd/Nm); does not move the stored time
bash <skills>/report/scripts/report.sh --json           # for machines
bash <skills>/report/scripts/report.sh --stalls         # section 3 only, the stalls new since the last --stalls run
bash <skills>/report/scripts/report.sh --stalls --repeat # every stall, keeping nothing
```

The stored time of the last report is `.wheelhouse/report.json`; it moves only after a report where every
read succeeded. Exit codes: 0 printed (even with unread parts), 1 bad arguments, 2 not a Wheelhouse, 3 `jq` or
`bd` missing or the report could not be built; `--stalls` adds 10 (new stalls) and 11 (a read failed).

## The initiative map

An initiative is an epic. `<skills>/report/scripts/initiatives.sh` shows each open one with its goal,
stage, beads done of total, what is next and what waits on a human, then the orphans: open beads under no
initiative. The programme manager keeps it; the script only reads it.

- **Goal**: the epic's title, one line, written as the goal.
- **Stage**: a label on the epic, `stage:designing`, `stage:building`, `stage:releasing`,
  `stage:verifying` or `stage:done` (`bd label add <epic> stage:building`). An epic with no stage shows
  as unstaged and the map says so; a closed epic is done.
- **Progress**: tasks done of tasks in the epic and every epic below it (epics are not counted). A nested
  epic rolls up to the nearest epic above it that has no epic parent.
- Inbox beads (asks of a human) and session beads are never orphans. An inbox bead that blocks a bead of an
  initiative is what "waits on a human" lists.

```bash
bash <skills>/report/scripts/initiatives.sh                    # the map
bash <skills>/report/scripts/initiatives.sh resolve <bead>...  # "<bead> — <goal> (<stage>, <done>/<total>)", or "no initiative"
bash <skills>/report/scripts/initiatives.sh orphans            # open beads under no initiative
```

`--json` gives the whole map, `--closed` adds done initiatives and `--orphans-shown N` lists only the first
N orphans. Use `resolve` to lead any report with the initiative a bead serves (the `comms` skill asks for it).

## Reads that fail

Every read is bounded (`REPORT_BD_SECS` and `INITIATIVES_BD_SECS` default to the library's `bd` limit,
`REPORT_PS_SECS` to its `ynh` limit, `REPORT_MAP_SECS` 60). A read that fails or times out is listed
under "Could not read", and each section built from it says "COULD NOT READ". That is unknown, not
empty: say so in your reply, never "nothing is waiting".

## The hourly check

`report.sh --stalls` is the check a timer runs. Exit 0 and no output: nothing new is stalled. Exit 10: new
stalls; wake the dispatcher with the printed lines. A stall is named by its kind and its pull request or
bead, so its growing age is not news and an unchanged stall does not wake anyone again; one that clears and
returns is news. The shown set is kept in `.wheelhouse/stalls.json` (not with `--no-save` or `--repeat`).
Exit 11: a read failed, so the stalls are unknown; say so and retry. Record sensors are the wake's block,
not repeated here.
