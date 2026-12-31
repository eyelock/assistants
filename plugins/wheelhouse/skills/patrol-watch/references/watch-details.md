# What the patrol watch does

The patrol runs only while something runs it. A watch armed in a session dies with that session, so
the session that patrols arms it itself, from this skill, and arms it again when it expires. No
path is typed by hand: `scripts/watch.sh` finds `patrol.sh` in the patrol skill installed beside this
skill, and `bd-push.sh` in the work-graph skill beside it, and the Wheelhouse from
`--dir` or the nearest folder above the working directory holding `.beads/`. The repositories come
from the Wheelhouse's constitution (`## What it reaches`), which `patrol.sh` reads.

## Each tick

Besides the patrol and the delegate check, each tick pushes the work graph (the work-graph skill's `bd-push.sh`: `bd dolt push` bounded to 120s, or in bd's proxied-server mode `bd sql "call dolt_push('origin','main')"`, followed at most once a day (every `BD_PUSH_GC_EVERY` minutes, default 1440; 0 turns it off) by `bd gc --skip-decay --force` bounded to 300s, with the push right after it bounded to 900s because a GC rewrites the table files, so a tick's push step can take up to 120s + 300s, or 900s after a GC). A Wheelhouse sets the GC interval in the environment of the process that runs `watch.sh` (the watch passes its environment on to `bd-push.sh`): with Claude Code's Monitor, that is the session's own, so set `BD_PUSH_GC_EVERY` under `env` in the harness's settings (or export it before starting the session); `watch.sh` takes no flag for it, and `bd-push.sh --gc-every` beats the variable when run by hand and prints
`push timeout: ...` or `push failed: ...` once for each watch, when a run of failed pushes starts (silent until a push
succeeds again). The memory is the watch's own, so a watch re-armed every 30 minutes (or a `--once` run) prints a continuing failure again. The CI watcher's charter says to report it to the desk as an `ask:report`; when the desk holds
the watch (the fallback), its charter says what to do with the line. Each tick it also runs `ready-for-review.sh`, the record sensor beside `watch.sh`, and prints its lines: one `{"kind":"ready-for-review",...}` line for each pull request and head when a work bead's pull request opened (its `PR:` note) or a pull request's head moved since a bead on it was last seen (a review fix filed at the reviewed head, or a pull request's CI bead when first filed, prints nothing), naming the beads, pull request and head, so finished work reaches the desk within one tick; its memory is `.wheelhouse/ready-for-review.json` and its first run only saves; it prints `ready-for-review failed (exit N): <reason>` once for a run of failures. Each line it prints is one change (a JSON object with `kind`, `repo`, `number`, `url`), or
`patrol failed (exit N): <reason>`. When patrol.sh exits non-zero it still prints the changes it found (and saves its snapshot), so the watch prints each of those changes first, one line each, and then the failure line (stdout and stderr are kept apart so the JSON parses). The reason is the first line of patrol.sh's stderr; when it wrote none, it is the detail of the list's `error` items (a repository or pin it could not read), or "no error given, see the lines above" when the list has none, never the whole list again. Quiet patrols print nothing. Act on a line as your charter says.

## Your own delegate runs

A delegate run's completion notice can be missed, and so can a question it waits on. Each tick
`delegate-runs.sh` reads `ynh ps` (never ynh's delegation record files) for the runs this session
started, and prints:

- `{"kind":"delegate-ended",...}` once for each run that stops running: its `harness`, `status`
  (`ended`, `dead` or `orphaned`; an `orphaned` run is still running but its owner is gone),
  `session_id` and `bead` if the call named one.
- `{"kind":"delegate-question",...}` once for each open question: the `delegate`, its `handle`, the
  `question` and `asked_at`. Answer it as your charter says.
- `delegate-runs failed (exit N): <reason>` once for a run of failures (no session id, an unknown
  session, or `ynh ps` failing). It means the runs are unchecked, not that there are none.

The first run for a session saves the runs already stopped without printing them, and prints any
question already open. Its memory is `.wheelhouse/delegate-runs/<session>.json`.

**What it cannot see:**

- `ended` means the session exited, not that the task succeeded: read `delegate_status`.
- A task queued at a live session, or a start that made no session, has no row, so nothing is printed.
- The session is `YNH_SESSION_ID`, which a nested shell can inherit from an outer session; pass
  `--owner <session>` (its id or `ynh:` address, as `ynh ps` shows it) to name it.

## Check it by hand

`bash <skills>/patrol-watch/scripts/watch.sh --once` runs the delegate check, one patrol and one real push of the work graph (`bd dolt push`, or `dolt_push` in proxied-server mode, which may also run the daily GC), printing only news, `ready-for-review` lines, `delegate-ended`, `delegate-question` and `delegate-runs failed` lines, and a `push timeout`/`push failed` line. It also runs the sensor, `ready-for-review.sh`, which saves its memory (`.wheelhouse/ready-for-review.json`) as the patrol saves its snapshot: a `ready-for-review` line printed in a hand run is not printed again by the armed watch, so pass that line on yourself. The same holds for `delegate-ended` and `delegate-question` lines (`delegate-runs.sh` saves `.wheelhouse/delegate-runs/<session>.json` on every run): act on them yourself. Its tests are `plugins/wheelhouse/evals/patrol-watch.test.mjs`, `plugins/wheelhouse/evals/delegate-runs.test.mjs`, `plugins/wheelhouse/evals/ready-for-review.test.mjs` and `plugins/wheelhouse/skills/patrol-watch/scripts/ready-for-review.test.sh`.
