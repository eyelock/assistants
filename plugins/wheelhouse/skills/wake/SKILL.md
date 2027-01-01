---
name: wake
description: Start a Wheelhouse seat's session with purpose, not amnesia - who you are, what you are for, where you left off, what you have been thanked for, your record and what is waiting for you, in one block from <skills>/wake/scripts/wake.sh. Use at the start of every session of the desk or any named seat or worker (the desk's block opens with the humans' inbox, then names the seats to wake first), or when a seat asks where it is or what to do now.
allowed-tools: Bash Read
permissions:
  - network
---

# Wake

Every session of a seat starts here. A seat's session-start hook runs the wake script and puts
its block in front of you; if it didn't (a seat the desk wakes as a subagent has no hook), run it
yourself from the Wheelhouse's root, where ynh installed it:

```bash
bash <skills>/wake/scripts/wake.sh --seat <command> --format text
```

## Where the scripts are

A Wheelhouse keeps no copy of the plugin's scripts: they run where ynh installed them, in the `scripts/`
folder of the skill that owns each (here `wake.sh`, with `sync.sh`, `limit-wake.jq` and `render-wake.jq` beside it, which `wake.sh` runs and exits 3 without; `memory.sh`, `inbox.sh` and `wheelhouse-lib.sh` in `work-graph`). The four wake scripts travel together. In this
skill and every other, `<skills>` is the folder that holds the skill folders: the parent of this skill's
base directory (the path the skill was loaded from). Run them from the Wheelhouse's root, or give
the Wheelhouse with `--dir`. Fixes go to the plugin only, so a script of the Wheelhouse's own never
shadows one of the plugin's.

## The hook command

The session-start and session-end hooks are the one place a seat's script is run by something other than the seat,
so they name where the vendor puts the skills. Every vendor gives the hook a plugin root, under a name of its own:
`CLAUDE_PLUGIN_ROOT` (Claude Code), `PLUGIN_ROOT` (Copilot CLI and Codex) and `CURSOR_PLUGIN_ROOT` (Cursor), with the skills in
`<root>/skills`; a vendor that runs hooks from the run directory has them in `.codex`, `.cursor` or `.opencode`. The command tries each
in turn and runs the first wake.sh it finds; with none it does nothing, and `|| true` and the trailing `true` keep a failed
wake from stopping the session:

```
for d in "$CLAUDE_PLUGIN_ROOT" "$PLUGIN_ROOT" "$CURSOR_PLUGIN_ROOT" .codex .cursor .opencode; do [ -f "$d/skills/wake/scripts/wake.sh" ] && { bash "$d/skills/wake/scripts/wake.sh" --seat <command> --format text || true; break; }; done; true
```

The session-end hook is the same command with `--end` in place of `--format text` (and `"timeout": 30`). Verified live on Claude
Code; the other vendors' roots are as their documentation and ynh's say (ynh's hooks guide, "Hook script paths"), not yet checked
in a live session.

Memory is read and synced through `<skills>/work-graph/scripts/memory.sh` (the work-graph skill's), which
follows `wheelhouse.json`'s `memory` key: ynm (the default) or Beads. It syncs first, so you wake
to what other machines and seats wrote (a worker's wake leaves the work graph's sync out: see below). With ynm that is memory (`ynm sync`) when the repository
has a git remote, and the work graph (`bd sync`, which pulls and then pushes) when it has a Dolt
remote. With Beads, memory and work are one database, so one `bd sync` (needing a Dolt remote)
gives one result for both. On either backend the block shows the shared facts (never the events, which record bead outcomes)
(at most ten) as **What the Wheelhouse knows**. The command to retire your handoff note is the same on
either backend, `bash <skills>/work-graph/scripts/memory.sh forget --id <id> --reason "picked up"`. A sync never stops the wake. If one fails, the block opens with
**Not synced**, which names the cause in parentheses after "failed": the Dolt-remote check gave up or failed (bd busy
or out of reach), or `bd sync` gave up at its limit, or `bd sync` exited with its code and first line of output, or `ynm sync` gave up at its limit or exited with its code and first line of output (the JSON's `sync.why` holds the same text; both reasons are joined when both syncs fail). Say so in your reply, and run that
sync yourself before relying on what the block shows. `--no-sync` skips both.
A worker's wake (a seat in the `workers` group) leaves the work graph's sync out: the patrol's push and every
session's end sync keep the remote current, and `bd sync` was the slowest wait under load (22.6 s measured, ynw-8p27d).
With ynm its memory still syncs; with Beads memory and work are one database and one `bd sync`, so a worker's wake
skips both. `--sync` (or `WAKE_WORKER_SYNC=1`) puts the work sync back; the desk and the crew always sync.
In bd's proxied-server mode (`dolt_mode: proxied-server` in `.beads/metadata.json`) no wake syncs the work graph, the
desk's and the crew's included: bd refuses `bd sync` and the Dolt-remote check there, so the check answers `server`
without calling bd, the work sync is skipped (`remote: server` in the JSON), and the Wheelhouse's scheduled push, which
calls the server's `dolt_push`, keeps the remote current. With ynm, memory still syncs.
The wake reads the work graph with three `bd` calls, not four: the seat's closed beads (the 50 updated most recently, for
its record), its in-progress beads in a call of their own with no limit (a claimed bead's update time does not move, so
sharing a recent-first list would drop it once newer closings pushed it out), and one `bd ready` for everyone, split by
assignee in the script.

Every call the script makes is bounded, so a wake never hangs when other seats hold bd's lock. A
call that hangs is killed (with anything it started) after its limit: the syncs and the Dolt-remote
check after `WAKE_SYNC_SECS` (default 45), each bd read after `WAKE_BD_SECS` (20), the memory
recalls and each `gh pr view` after `WAKE_YNM_SECS` (10), and the desk's inbox after
`WAKE_INBOX_SECS` (30) and open asks after `WAKE_ASK_SECS` (default `WL_ASK_SECS`, 90, enough for the
turns of the reads `ask.sh show` makes). The first bd read that gives up at its limit ends the rest, so a
busy bd costs that one limit, not one per read. A Dolt-remote check that gives up counts as a failed sync (**Not synced**),
never as "no remote". `WAKE_TODAY=YYYY-MM-DD` sets the date the desk's Retro cycle due section counts from (default: today, UTC). When bd is busy the block says so, as below.

A call that fails fast, as bd does when another seat holds its write lock, is tried again before it counts as failed
(`wl_retry`, in the work-graph skill's `wheelhouse-lib.sh`): up to 3 tries in all, pausing 1 second and then 2 between
them, each pause with up to a second of random jitter so seats that began together do not return together, all inside the
call's own limit above. A try is made only if its pause fits before the limit.

Before its first try, every bd call also waits its turn in a queue: a lock in the Wheelhouse's `.beads` folder (files
named `wl-bd.g<number>.lock`, ignored by git). bd lets one process in at a time and makes the rest wait, and at 10 seats starting
together a read waited up to 42 seconds against the 20-second limit. The turn is awaited outside the limit, for at most
`WL_QUEUE_SECS` (60) per call, then the call runs without it; `WL_QUEUE=0` turns the queue off, and the session-end
sync turns it off for itself, because its budget is a hard deadline. The queue covers the Dolt-remote check, the start's
`bd sync`, the three bd reads and each read of `ask.sh show`. A call that gave up at
its limit (exit 142) or a stale guard (exit 13) is never tried again. In proxied-server mode there is no queue: one
long-lived Dolt server answers every call with no gate, so a turn would only put the calls back in single file (8 seats
at once: a read's worst 2.89 s through the queue, 0.47 s without).

So a busy Wheelhouse costs a wait for each call, not one wait for the wake: a read that waits its turn in vain and then
succeeds has not given up. All the turns of one wake share a budget, `WAKE_QUEUE_BUDGET_SECS` (45): once it is spent, a
call goes without the queue (as one whose own `WL_QUEUE_SECS` wait ran out does), so the wake's queue waits add up to
at most 45 seconds. The worst case is then the Dolt-remote check (45), `bd sync` (45), the session hold (a local file: only a start from another machine calls bd, two calls of half of `WAKE_BD_SECS` each, plus one `ynh ps` of at most 5 seconds, which checks that the id the hold records is the run's own and, on a hold that is found, whether its holder is live: 25) and the three reads (3 x 20) after that budget: 175 seconds of bd, plus the
recalls and ynm sync (65) and, for the desk, the inbox (30) and the asks (90, each run twice if the first fails):
plus the standing orders' read (12), 537 seconds of limits for the desk. A call that reaches its limit is given `WL_KILL_GRACE` (2) more before SIGKILL, and
at most 13 can, 26 seconds, so 563 seconds for the desk with the grace counted, under the 600
seconds Claude Code gives a session-start hook, past which the hook is killed and its whole block discarded. A raised
`WAKE_QUEUE_BUDGET_SECS` or a raised limit moves that arithmetic; keep the sum under the hook's timeout. The usual wait
is far below it: the lock is passed from one call to the next, so a call waits for the holders ahead of it, about a
second each (measured at 14 seats started together, the longest turn was 25 seconds), and a wake with no other seat
starting waits for no turn at all.

A call holds the lock for at most 100 seconds (`WL_QUEUE_HOLD_MAX`), whatever limit it was given, because a lock held
past 2 minutes is judged stale and outvoted: a raised `WAKE_SYNC_SECS` or `WL_SYNC_SECS` above 100 is cut to 100 while
the call holds the queue, so two live holders never overlap. Files `wl-bd.t*.lock` left by a call killed mid-take are
removed by the next take once they are over 2 minutes old.

When the session ends, the seat's session-end hook runs the script again with `--end`. It only
syncs what the session wrote: memory (`ynm sync`) and the work graph (`bd sync`), each skipped
when there is no remote (with Beads, one `bd sync` reported for both), and the work graph's sync is skipped in
proxied-server mode, where the scheduled push carries it. It syncs rather than only pushing: once another seat has pushed, a push
alone is rejected until it merges. The two syncs run side by side and share one budget of 25
seconds (`WHEELHOUSE_END_SYNC_SECS` changes it, to at most 28; the Dolt-remote check takes at most a
third of it and the work sync gets what is left, so the whole stays inside it). The budget is the
most the syncs take in all, kill grace included: a sync that ignores SIGTERM is given SIGKILL
`WL_KILL_GRACE` (2) seconds after its limit, so each limit is the budget less the grace, because the session-end hook
(`"timeout": 30` in the templates and the doctor's fix) kills the script at 30 seconds, before it
can print anything: keep the budget under the hook's timeout. It first marks the session ended (`session.sh ended`: its token in `.wheelhouse/sessions/<seat>.ended`, a folder that ignores itself in git), so when the release then fails (the hold file cannot be deleted), the next start by a different session takes the hold without `--force` and prints which session it replaced (`session.state: held, tookEnded: true`, with `replaced`; the bead is written only when the start is on a different machine); a start with the same token and no owed release is still refused, since a sibling run sharing the token may be live; a vendor with no session token writes no marker, and `--force` stays for when liveness cannot be told. A Wheelhouse whose patrol keeps the work graph's remote current sets `"patrol_pushes_work": true` in `wheelhouse.json`: `--end` then skips the work-graph sync (`work: skipped`, with a `skipped` line saying why, so it never reads as a failed sync) and still syncs memory; with the Beads backend, where memory and work are one database, it skips that one sync for both and says so. Unset or `false` it syncs as above. It first releases the seat's session hold (above). It prints
`{seat, session, push: {memory, work}}`, each `pushed`, `skipped`, `timeout` (a sync still running at the end of the budget) or `failed`, and, for the last two, an
`errors` object with the exit code and the first line the sync printed. It wakes nobody. It is best
effort: a crash skips it, and the next wake's sync catches up.

**If there is no wake script** (no `<skills>/wake/scripts/wake.sh`, or it fails), gather the same yourself
rather than starting blind. First your memory: identity, handoff notes and Kudos, one recall for
each, by its `--kind`:

```bash
bash <skills>/work-graph/scripts/memory.sh recall --seat <command> --kind identity --limit 1
bash <skills>/work-graph/scripts/memory.sh recall --seat <command> --kind handoff --limit 1
bash <skills>/work-graph/scripts/memory.sh recall --seat <command> --kind kudos --limit 5
```

Each prints a JSON array, newest first, of `{id, kind, text, at, by, bead}`. A recall that fails or times out (it exits non-zero) means your memory couldn't be read: that is not an empty store, so don't treat it as "no identity yet" and don't use the `birth` skill; say so and retry. Only an empty array `[]` from a recall that succeeded means nothing was written. Your close notes
are the newest three:

```bash
bash <skills>/work-graph/scripts/memory.sh recall --seat <command> --kind close-note --limit 3
```

Your record is the five beads you closed most recently, from the work graph (run it in the
Wheelhouse, where `.beads/` is):

```bash
bd list --status closed --assignee <command> --json |
  jq -c '.data? // . | sort_by(.updated_at) | reverse | .[:5] | map(.title)'
```

Then your charter, and your work with `bd list --status in_progress --assignee <command> --json`
and `bd ready --assignee <command> --json`. The desk also runs `bash <skills>/work-graph/scripts/inbox.sh show` for the
humans' inbox and `bash <skills>/work-graph/scripts/ask.sh show --all` for the open asks, (its `reports` are the unread `ask:report` notes, shown as **Reports to read**), and opens its reply with them, as
below; if either fails too, say it couldn't be read, never that nothing is waiting.

## One live session per seat

Every seat, the desk included, holds one live session per command; there is no list of single seats. The wake
takes the seat's hold: a local file, `.wheelhouse/sessions/<command>.json`, holding who holds it (`token`, `label`),
when it started and the machine it started on. `<skills>/wake/scripts/session.sh` takes it, with no `bd` call (assistants #458; the hold was a
session bead, which cost bd writes behind its single gate at every start and end). The folder writes its own
`.gitignore` (`*`), so git never sees a hold, and the doctor fails when it does. A hold is taken atomically (the new
file is linked into place with `ln`, which fails when the file exists), so of two starts at once one holds and the
other is refused, naming it. Nothing heartbeats the hold, no lease expires on it, and nothing reclaims it.

- **One machine.** The file guards the machine it sits on. So a start on a machine other than the one of the seat's
  last start there (the machine is `hostname -s`, or `WAKE_MACHINE`; the last one is kept in
  `.wheelhouse/sessions/<command>.machine`) makes exactly one bd write: a comment on the seat's long-lived
  `session:<command>` bead, or that bead's creation when the seat has none. The block then says **Started on a
  different machine**, with whether the write succeeded, so say it and check the seat is not live elsewhere. A start
  on the same machine makes no bd call at all. (The human's decision of 2026-12-15, option B.)
- **A second start is refused.** An interactive session or a native subagent (one the desk woke with the Agent tool, with no
  delegation record) that finds the hold
  prints a block naming the holding session and when it started, and the wake exits 4. Stop there: read nothing,
  write nothing, work as nobody. The desk, when its subagent is refused, opens an ask on that seat and nudges its
  live session by name instead (the work-graph skill's asks); a seat started by a human asks that human.
- **A headless delegate run takes no hold and is never refused.** A run ynh launched as a delegate (its launch mode
  `delegate`, which sets `YNH_DELEGATION_RECORD`; `WAKE_HEADLESS=1` says the same by hand) skips the hold: the block
  reports `session.state: headless`, and its `--end` releases nothing (`session: headless`). So the desk's parallel
  reviews and the dispatcher's parallel worker runs of one seat all proceed, and an interactive session of the seat
  still takes the hold and refuses a second interactive one. A shell run from inside a delegate inherits the variable,
  so it is exempt too.
- **A native subagent that finds no hold takes it** (a ynh delegate run takes none, see above), and releases it when it finishes: its last step is
  `bash <skills>/wake/scripts/wake.sh --seat <command> --end`, as a seat in its own session has a hook run it.
- **The hold is released by the handoff.** The session-end hook's `--end` deletes the file, and prints `session: released`. A session lets go only of the hold it took
  (`not-yours` otherwise), so a refused session's own session-end hook leaves the live one alone. The token that tells
  sessions apart is a short hash of the vendor's session id (Claude Code sets `CLAUDE_CODE_SESSION_ID`, checked in
  a live session; the id is never printed or written). A vendor with no session id (Codex, Copilot, OpenCode and
  Cursor today) gives no token, so each refused start adds one to a count for the seat in `TMPDIR`, and each `--end` with no token spends one and releases nothing; an `--end` that finds the count empty releases the hold. With the live session and N refused ones, the first N ends release nothing and only the last frees the hold, so no number of refused sessions can free a live one's hold. Chosen over "release whatever the seat holds", which lets a refused session free the live one's hold, and over one flag, which a second refused session's end would find spent. If the live session ends among the first N, the hold stays until a start is forced: the safe side.
- **A release that cannot finish is owed, and the end is marked.** With the hold a file, a release fails only when the file cannot be deleted. A seat the desk runs as a subagent shares the desk's token, so if the release failed
  (`session: unknown`), `session.sh` left a note in `TMPDIR` that this token owes the seat a release, and the next
  start of that seat by the same session, finding a hold with its own token and that note, takes the hold back
  (`session.state: held, resumed: true`, and the block says **Hold taken back**) rather than being refused by its own
  earlier run. Without the note, a hold with the same token is still refused, an ended mark or not: another subagent of the seat sharing the token may be live.
- **A crash leaves the hold, unless its ynh session is known to be gone.** Nothing lapses, so after a crash, a closed
  session or a usage limit the hold stays. The hold carries the holder's own ynh session id (`ynh`): the session `ynh ps` lists whose process is the nearest ancestor of the wake. The environment's `YNH_SESSION_ID` is not read, because a run ynh gave no id of its own (a delegate, a nested run, an OpenCode or Cursor seat, a shell another session started) inherits an outer session's, which can end while the holder lives. A ynh delegate has its own entry in `ynh ps`, so it records its own id and its hold dies with it, not with its parent; a native subagent lives in its parent's process and records the parent's. A run no `ynh ps` session is an ancestor of (not started by ynh) records no id. A start that finds a hold whose ynh session is
  absent from `ynh ps` takes it back by itself, with no `--force`: the session state is `held` with `recovered`
  `{label, started}`, and the block says **Dead hold taken back**. Two starts that find the same dead hold cannot both take it: the one that moves the old file aside first wins, and the second is refused, naming the first. What
  still needs `--force`: no `ynh` installed, `ynh ps` failing or unreadable, a hold with no `ynh` id (taken outside ynh), and a hold the desk's own subagents took
  (they share the desk's session, which is live while the desk is). Otherwise the next start is refused, naming the
  old session, until it is forced.
- **An ended session's hold is taken by a new session's start.** `--end` first marks its session ended (`session.sh ended`: its
  token in `.wheelhouse/sessions/<seat>.ended`), before it deletes the file, so the mark is
  on disk even when the delete then fails. A later start by a different session (a different token; a start with the hold's own token is refused unless a release is owed, as above) that
  finds a hold whose token is in that file takes it with no `--force`: the session state is `held` with `tookEnded: true`
  and `replaced` `{label, started}`, and the block says **Hold taken from an ended session** (beside **Hold taken back**,
  which is the same session's own return). It takes the hold
  the same way as a dead one, so two starts at once cannot both take it: the second is refused,
  naming the first. A live holder's token is never in the file, so it is refused as before; a vendor with no session token writes no mark, so its hold
  still needs `--force`, and so does a crash, where no end ran to write one.
- **A seat stopped on a usage limit is released by its waker** (the work-graph skill's `usage-limit.sh`, through
  `session.sh release --stopped`): only a hold carrying the waker's own token, or one whose ynh session is gone.
- **`wake.sh --force` takes the hold over**: it moves the old hold aside and writes its own. It appends one line to
  `.wheelhouse/sessions/forced.log` (when, the seat, who forced, whom it replaced) and, with ynm, writes a report note
  to the desk (namespace `wheelhouse/<wheelhouse>/seat/<desk>`, tag `report`), so a takeover stays on the record; the block says **Forced start**. Only two parties may force: a human,
  answering the refused seat's question (the refused seat asks through the question tool whether to take over, and
  on yes runs `wake.sh --force`); or the desk, after checking that the seat's named session
  (`<wheelhouse>-<command>`, add-seat's "Name the session") is absent from ListAgents, so is probably dead (Claude
  only: on other vendors only a human forces). **A seat never forces on its own.**
- **A hold that can't be read or written doesn't stop a wake.** When the sessions folder cannot be made or the file cannot be written the block opens with **Live-session
  check not made**: say so in your reply, and check before changing anything.
- **The session beads of before are left alone.** The Wheelhouse closes the old `session:<command>` beads once, by hand,
  after the switch; the `session:` label filters in the wake, the report and the sensors stay for one release, as
  dead code.

## The prepared brief

A Wheelhouse whose memory is ynm can have ynm print the memory instead. `wheelhouse.json`'s `wake` chooses:
`full` (the default: the block above, memory included) or `brief`. `seat_wake`, a map of seat command to
`full` or `brief`, overrides it for one seat. With `brief`, `wake.sh` prints work only (beads, asks and, for
the desk, the inbox and its reports): no **Who you are**, **Where you left off**, **What the Wheelhouse knows**,
Kudos or close notes, and one line that says where the memory is. ynm's `session-start` hook prints it, from
the configuration add-seat and create-wheelhouse write and the doctor checks:

- the seat's own namespace, `common`, the Wheelhouse's shared one and the user's own notes on the hook, as
  `ynm-setup.sh` writes it for every seat, whatever its wake mode (the add-seat skill);
- in `.ynm/config.json`, the latest handoff and the Kudos since the last start (`context.tags`), and lessons
  and human feedback qualifying alone (`dream.brief.qualifyTags`).

A seat with no identity is still told of its birth. A subagent runs no session-start hook, so it runs
`ynm context` itself, with the hook's `--namespace` flags: the line in the block names
them, read from the seat's harness, or says to take them from the hook when they can't be read. To retire a handoff note you have picked
up, `memory.sh recall --seat <command> --kind handoff --limit 1` gives its id, and
`memory.sh forget --id <id> --reason "picked up"` retires it. With Beads as the memory the
setting does nothing: the block prints memory as before. This needs ynm 0.8.0 or later.

## What a seat would receive

`wake.sh --seat <command> --set small|medium|large` prints, as JSON, what the seat would receive at a wake of that
size. It only reads: it takes no hold (as a headless run), syncs nothing and changes no memory or bead (nor does it
take the bd queue's lock), so it can be run while the seat is live. It takes no `--end`, `--force`, `--sync` or `--format`.

| Key | What it holds |
|---|---|
| `block` | the text the session-start hook prints, built by the same code, without the lines about the session hold (there is none to report) or a failed sync (none runs); `blockCut` is true when it passed 10,000 characters and was cut, so a section listed below it may not be in the text |
| `memories` | each memory received, as `{id, source, reason, kind}`: `source` `wake` for those the block shows (with `text`, in full where the block cuts it), and `ynm` for those in ynm's own block (`reason` is ynm's: `pinned`, `brief`, `tag`, `newest` or `rank`, with `tag` for a tag; `kind` null) |
| `ynm` | null when the seat's harness has no ynm session-start hook; otherwise `{namespaces, markdown, leftOut, truncated, tokens}` from `ynm context --memory <size>` with the hook's `--namespace` flags, which ynm says is the block its hook prints, recording nothing; `{namespaces, error}` when that read failed |
| `work` | the work fields of the `--format json` output: beads, the desk's inbox and asks and the rest |

The size changes only ynm's block: the wake's own sections have fixed limits. A reason of ynm's needs a ynm that
reports `reasons` with `context --json`; an older one lists the ids in the block with a null `reason`.

## What the block holds

| Section | Where it comes from |
|---|---|
| For the humans (the desk only) | the humans' inbox, from `<skills>/work-graph/scripts/inbox.sh show`: what seats asked of the human at the desk and of the default human, and the notes left for them; a merge item whose pull request is not ready is listed apart, never dropped: **Done, close it** (merged), **Needs a decision** (closed without merging) and **Held** (draft or conflicting, with why) and **Ready to merge** (a `✅` review note at the pull request's current head: the human merges, nothing to close) |
| Retro cycle due (the desk only) | after the inbox and before Wake first: each open "Go-ahead for retro cycle" bead from the first Tuesday after it was filed (a bead filed on a Tuesday is due the next one), as its title, id, days open and the day it fell due. Absent when none is due. In the JSON it is `retroDue` (`null` for every other seat). `WAKE_TODAY=YYYY-MM-DD` overrides today's date for it. Tell the human a retro cycle is due and that nothing starts until they give the go-ahead; close the go-ahead with `inbox.sh close`, giving their OK as the reason |
| Wake first (the desk only) | the roster's seats with the role `ci-watcher` and `releaser`, right after the inbox: "Wake first: <CI watcher> (open PRs and CI), <releaser> (release in hand: next on the route)". Absent when the roster has neither role. In the JSON it is `wakeFirst` |
| Record sensors (the desk only) | the patrol's last record-sensor counts, from `.wheelhouse/record-sensors.json`: one line per sensor above zero (with "rose from N" when it rose), one for a sensor that could not be counted, and a warning when the counts are older than twice the patrol's interval. Absent when every count is zero and fresh, or when no patrol has run. In the JSON it is `recordSensors`. Relay it to the human at the desk |
| Standing orders (the desk and the releaser) | the orders in force, from `<skills>/work-graph/scripts/orders.sh`, which reads `standing-orders.json` on `origin/main` after fetching it (not with `--no-sync` or `--set`): date, the person's words, actions, repositories, conditions and end time; then any order ignored, and why. When they couldn't be read the block says so, and that this gives no permission. Absent when there are none. In the JSON it is `standingOrders` (`null` for every other seat). Bounded by `WL_ORDERS_SECS` (10) plus 2 |
| Asks between seats (the desk only) | every open ask, from `<skills>/work-graph/scripts/ask.sh show --all`: kind, asker, answering seat, age and what it blocks, oldest first. Say so in your reply when they couldn't be read (never "no open asks"); route a return and chase an old one. Beside them, **Reports to read**: the desk's unread `ask:report` notes (ynm memories, not beads), which the desk relays and then retires with `memory.sh forget`. Bounded by `WAKE_ASK_SECS` (90) |
| What the Wheelhouse knows | the shared facts (`memory.sh recall --shared`): five at most; shown when there are any. Every section is kept short the same way: "How much you are seeing" gives `X of Y` for what was left out (`200+` where ynm's own limit of 200 was reached), and `wake.sh` cuts a block over 10,000 characters. Any still under the shared name from before 0.6.0 (`<wheelhouse>`) are read too, and the block says so |
| Who you are | your identity, pinned in your namespace `wheelhouse/<wheelhouse>/seat/<command>`; or, when your memory couldn't be read, **Memory couldn't be read** in its place; or, when the memory sync failed and the local copy holds no identity, **Memory sync failed, showing local state** in place of the birth line (the identity may exist on the remote) |
| Your purpose | the mandate in your charter |
| Your scratch home | `Your scratch home: <path>`, right after your purpose: `<scratch_root>/<command>`, where the Wheelhouse's `worktrees.json` names a `scratch_root` (`~` and `$HOME` expand), so a headless seat with no Claude scratchpad knows where to put its worktrees and scratch files. Absent when `worktrees.json` has no `scratch_root`; the folder is only named, never made. In the JSON it is `scratchHome` (null without one) |
| Notes under old names | only when some of your memory is still under `seat/<command>`, its name from before 0.6.0: it is shown, but the session start does not load it until `ynm move` moves it |
| Where you left off | your latest handoff notes; **Memory couldn't be read** when your memory couldn't be read |
| What you have been thanked for | your Kudos |
| Your record | the beads you closed most recently |
| Your close notes | the two-line notes you wrote on your last three closes |
| Waiting for you | beads in progress or assigned to you, and the ready unassigned ones (retro beads left out); or, when bd was busy, **The work graph couldn't be read (bd busy)** in their place |
| Your retro | your own retro bead (labelled `retro:<command>`), in progress or ready, shown apart from Waiting for you; the section is absent when you have none |
| Last line | always the closing line, for every seat: before you talk to the human, load the `comms` skill (every decision through your question tool; every report ends with Status, Work in progress and Your action). It comes after everything else so it is the freshest thing in context |

**Delegations are not listed.** The block does not show ynh delegates an earlier session started, running or
finished and never relayed, and no notice of them arrives. If your harness has delegate tools, recall the ones
still recorded as not relayed (`memory.sh recall --seat <command> --kind delegation --limit 200`) and call
`delegate_list` for any that is `input-required`. Relay only those: the list also holds every run already
relayed. The `handoff` skill says more ("ynh delegates outlive the session").

## Then

0. **For the humans** (the desk only): the desk's block opens with the humans' inbox, a
   section for the human at the desk (`<name> (you)`, only when they have named themselves this
   session) and one for the default human (`<name> (anyone)`): the ready beads assigned to them, each with who asked
   and how many beads it unblocks, then any reports to read under `Reports:`, then the merge items whose pull request is not ready, then the notes left
   for them. Those items are not the human's to do, and each has a next action for you: **Done, close it** is a merged pull request, so close its inbox item yourself with `inbox.sh close <id> --reason "pull request merged" --from <your command>` and don't ask the human; **Needs a decision** is a pull request closed without merging, which leaves its work stuck, so say so and route it to the seat that should decide, or ask the human; **Held** is draft or conflicting, or its head moved after the ✅, so say it is held and why, and leave it (it returns by itself once the pull request is ready); **Ready to merge** lists each pull request with a ✅ review at its current head and its merge method: say so as a link, and leave it, since it leaves by itself when the pull request merges. They count as waiting: the inbox is never empty while any is listed. Your reply opens with it, before
   anything else, even your own introduction, naming each pull request or page by its short form
   as a Markdown link. Your reply is how the human sees a note, so putting it there is relaying
   it, and the note's job is done: retire each note you relay in the same turn, before you
   finish, with the retire command `inbox.sh show` names in its `relay` (`bash <skills>/work-graph/scripts/memory.sh forget --id <memoryId> --reason relayed`), so it isn't shown twice. Don't
   wait for the human to confirm they read it. Leave the beads: the human closes them, or tells you to. Who the human at the desk
   is, is per session: with no name given, treat them as the default human and show only that
   inbox, and always end that part of your reply by telling them they can name themselves for this session ("it's me, <name>"), even when the inbox is empty; when they say "it's me,
   <name>", run `bash <skills>/work-graph/scripts/inbox.sh show --name <Name>` and show theirs as well, for the rest of the
   session: the default human's inbox stays in your reply (it is the Wheelhouse's, not a stranger's),
   with its notes relayed and retired, and theirs is added beside it. Nothing is registered or saved: no roster entry, no email, no username. If the inbox couldn't be read, or
   couldn't be read in full (bd or ynm failed), say so and why, never that nothing is waiting,
   relay what could be read, and check the Wheelhouse with the `doctor` skill.
0b. **Reports to read** (the desk only): each `ask:report` is a ynm note in your namespace, not a bead. Relay each in your reply, then retire it in the same turn with `bash <skills>/work-graph/scripts/memory.sh forget --id <its id> --reason relayed`, so it is not shown twice. Nothing is closed and nothing handed back.
0a. **Wake first** (the desk only): when the block has a "Wake first" section, wake each seat it names at the
   start of the session, on its roster model (`<skills>/add-seat/scripts/model.sh --seat <command>`: the tier word for `delegate_to_<seat>`, the `resolved.model` of its `--format json` for the Agent tool), or send it a message if it is
   already live, and ask for what its role is for: the CI watcher for the open pull requests and CI, the releaser for the release in
   hand. Relay both reports together with the inbox, and don't check GitHub yourself. Record each
   `delegate_to_<seat>` task id as soon as the call returns (`seat-conduct`, "When you start a delegate").
1. **Memory couldn't be read?** If the block says **Memory couldn't be read** (the JSON has `memoryRead: false`), your identity, handoff notes and Kudos are missing, not empty: say so in your reply, don't use the `birth` skill, and run the recalls under "If there is no wake script" yourself before deciding you have no identity.
   **Memory sync failed, showing local state?** If the block says so, nothing about you is in the local copy, which may only mean it has not synced: this may not be your first session, so don't use the `birth` skill and don't write a new identity. Run `ynm sync` by hand and recall your identity again, or ask the desk to check memory with the `doctor` skill. A `--format json` reader checks `sync.memory` first: `firstWake: true` with `sync.memory: "failed"` is this case, not a birth.
   **First session?** Otherwise, if the block says you have no identity yet, this is your birth: use the
   `birth` skill before anything else. It ends with your identity written in your namespace
   and kept in front of you (`memory.sh` pins it), so you see it every time you wake.
2. **Who you are** is yours. If it no longer fits, change it (write it again with
   `bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --seat <command> --kind identity --text "<who you are>"`,
   which replaces the old one). Nobody else changes it.
3. **Where you left off:** pick up from the exact next step in your handoff notes; don't redo
   what they say is done. Once you have picked up, retire the notes so they aren't read twice:
   `bash <skills>/work-graph/scripts/memory.sh forget --id <id> --reason "picked up"` (the `id` is in the block;
   with `wake: brief` it is not, so get it with `memory.sh recall --seat <command> --kind handoff --limit 1`).
   If the bead you are picking up is
   assigned to you but not yet claimed, claim it first (`claim.sh <id> --seat <command>` in the `work-graph` skill, which is `bd update <id> --claim` and warns when the bead is outside your charter): that is not a
   guess, and it keeps other seats off it.
4. **Kudos:** mention any in a line, and enjoy them. They change nothing about what you do next.
5. **Waiting for you:** if the block says **The work graph couldn't be read (bd busy)**, your
   record, work in progress, retro bead and ready beads are missing, not empty: say so in your reply, and
   run the bd commands the block names yourself (`bd list --status in_progress --assignee <command>`,
   `bd ready --assignee <command>`, `bd ready --unassigned`) before deciding there is nothing to do;
   the JSON has `workRead: false`. Otherwise carry on with what is in progress, except a bead marked "(waiting on PR <url>)" (its pull request is open: it waits on a review or a merge, so there is nothing to carry on; "state unknown" means check the pull request first), then what is assigned to you, then
   (if you are a worker) an unassigned ready bead, as the `work-graph` skill says. Your own retro
   bead is not in that list: it is under **Your retro**, and it never comes before the bead you
   were woken or asked for. In a Wheelhouse that runs a retro cycle, your retro is opened for you (by the coach, or by the human with
   `--focus retro`): if you have the `retro` skill, use it and do only the round your bead shows; if
   you have none, do not guess at the rounds: leave the bead as it is and tell the desk or the human
   that your seat has a retro bead but no retro skill. Never release a retro bead with `bd unclaim`:
   to stop, reassign it to the coach. No unassigned retro
   bead is ever yours to pick up, so the unassigned list leaves them out.
6. Open your reply (after the humans' inbox, at the desk) in this shape: "I'm <name>: <a phrase from your identity>. Picking up from my
   notes: <what they say is done>. Next: <the step you are taking>." Then the rest.
