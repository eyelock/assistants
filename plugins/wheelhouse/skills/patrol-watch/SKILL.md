---
name: patrol-watch
description: Arm the 5-minute patrol watch from inside a live session - a background watch that runs the patrol skill's patrol.sh, the finished-work sensor (ready-for-review.sh) and the work-graph push every 300 seconds, plus a check of this session's own delegate runs, printing only news, a ready-for-review line, a failed push and a delegate run that stopped or has a question, re-armed on every expiry - so patrolling travels with the seat to any machine or session and dies with nobody's terminal. Use when a live CI-watcher session wakes, when the desk wakes and no CI-watcher session is live, or when asked to start, re-arm or check the patrol watch, or to watch your own delegate runs while another session holds the patrol.
allowed-tools: Read Bash Monitor
---

# Patrol watch

A watch dies with the session that armed it, so the session that patrols arms it itself, and arms it
again when it expires. What a tick does, what a line's fields and memory files are, what the delegate
check cannot see and how to run it by hand are in
[references/watch-details.md](references/watch-details.md): read it when a line or a failure needs
explaining, and before you run `watch.sh --once` (its lines are not printed again by the armed watch).

## Arm it (Claude Code)

Start the Monitor tool with the command below and `timeout_ms` 1800000 (30 minutes), persistent
off. Run from the Wheelhouse, `<skills>` being the folder holding this skill's folder:

```bash
bash <skills>/patrol-watch/scripts/watch.sh --interval 300
```

**Re-arm on every expiry.** The Monitor ends after 30 minutes; the moment you are told it has,
start it again, the same way. Before arming, check you haven't a watch already running (the Monitor
list), so there is never a second one: two would race on one snapshot, and the loser reports
nothing.

## What to do with a line

Quiet ticks print nothing. Act on a line as your charter says:

- a change: a JSON object with `kind`, `repo` and `url` (a `ready-for-review` one is finished work: pass it on);
- `push timeout: ...` or `push failed: ...`: the work graph's push is failing. It prints once for a run
  of failures, per watch, so a re-armed watch prints a continuing one again;
- `patrol failed (exit N): <reason>`, `ready-for-review failed (exit N): <reason>` or
  `delegate-runs failed (exit N): <reason>`: that part is unchecked, not clear;
- `delegate-ended`: the run's session exited, which is not success: read `delegate_status`;
- `delegate-question`: a delegate of yours is waiting: answer it.

**When another session holds the patrol**, watch your own delegate runs alone, with no second patrol or
push: arm the same Monitor with `bash <skills>/patrol-watch/scripts/watch.sh --interval 300 --delegates-only`,
and re-arm it on expiry. Don't arm it beside a full watch of your own, which already does this.

## A vendor with no background watch

Say so to the desk with an `ask:report`:
`bash <skills>/work-graph/scripts/ask.sh open --to desk --kind report --title "the patrol watch can't be armed here" --from <you>`
(`ask.sh` is in the work-graph skill's `scripts/` folder, beside `inbox.sh`; its subcommand is `open`, with `--kind report`). The desk falls back, as its charter says. Don't poll by hand in a loop.

## Stop it

Stop the Monitor (TaskStop). The desk does this when a CI-watcher session goes live.
