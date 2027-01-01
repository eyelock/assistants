---
name: work-graph
description: Work from a Wheelhouse's Beads work graph as a named seat - find the next ready task (work assigned to you first), claim it as yourself, dispatch ready work to idle workers, break work into dependent tasks, see who is working on what and what is blocking it, ask a human for what only a human can do (a merge, a decision, a credential) through the humans' inbox, ask another seat for an answer, a piece of work or a hand-back through an ask bead and check in for asks at each natural break, and close tasks honestly with a note of what happened. Use when asked what's next or what to pick up, to dispatch or hand out work to workers, to split work into tasks, when work needs a human or the humans should be told something, when a seat needs something from another seat (ask, answer, return or report), who has or is working on a task, what is blocking a task or epic, or to mark work done, in a repository with a .beads/ folder. Not for GitHub or JIRA issues.
allowed-tools: Bash Read
---

# Work graph

A Wheelhouse keeps all its work in one Beads graph (`bd`), in the Wheelhouse repository. Beads
holds **work only**. Memory (facts, preferences, what happened) goes through `<skills>/work-graph/scripts/memory.sh`.

## Where the scripts are

The plugin's scripts are not copied into the Wheelhouse: they run where ynh installed them, in the `scripts/` folder
of the skill that owns each. `<skills>` below is the folder that holds the skill folders, the parent of this
skill's base directory (the wake skill says more). Run them from the Wheelhouse's root.

## Who you are

In a seat, you are its command name, which your charter gives. Pass `--actor <command>` on every
command that changes a bead, so claims and closes are recorded as you, whatever `BEADS_ACTOR`
holds. Outside a seat (no charter names one), leave `--actor` off and Beads records the human.
Never act as another seat.

Add `--json` to every `bd` command and read the result, rather than parsing the table output.

## What's next

1. **Work assigned to you comes first.** `bd ready --assignee <name> --json` lists ready beads
   someone (such as the dispatcher) has given you. Take the first of those.
2. Otherwise, `bd ready --unassigned --json` lists ready beads nobody holds. Never take a bead
   assigned to another seat, even when it is ready and yours would wait. If your roster seat
   lists `specialities`, take only beads carrying one of those labels, and leave the rest for
   the dispatcher, even when they are more urgent.
3. **Your own retro bead is never next work.** The bead labelled `retro:<your command>`, and any
   unassigned bead labelled `retro`, is not taken from either list, even when it is assigned to you
   and ready: it waits until your retro is opened for you (by the coach, or by the human opening your
   session with `--focus retro`), and then the `retro` skill says what to do. The wake shows your own
   retro bead under **Your retro**, apart from **Waiting for you**, and leaves unassigned retro beads
   out of the ready list. A bead labelled `retro` that is assigned to you but is not your own retro
   (such as the coach's review of another seat's retro, or the desk's review of the coach's) is
   ordinary work: it stays under **Waiting for you**. A retro never comes before the bead you were
   woken or asked for. Never release one with `bd unclaim`: to stop, reassign it to the coach.
4. Skip epics: they close when their children do. Take the task with the highest priority (`0` is
   highest), and the oldest when priorities tie.
5. Claim it: `bash <skills>/work-graph/scripts/claim.sh <id> --seat <your command>` (it runs
   `bd update <id> --claim --actor <your command> --json`, which is atomic). When the bead's
   `repo:` label is outside your roster seat's `specialities`, the claim still happens and a
   warning line follows it: "this bead is repo:assistants; your charter takes repo:ynh". Act on it:
   tell the desk or hand the bead back (`ask.sh return`) unless you were given it on purpose. An
   in-charter claim prints nothing extra.
6. **If the claim is refused**, someone else holds it. Take the next ready bead. Never reassign,
   reopen or edit a bead another seat has claimed; if it looks stuck, tell the desk.
7. Say which bead you claimed and what you are about to do. Keep the claim alive
   ([Keeping your claim](#keeping-your-claim)).

## Keeping your claim

A claim carries a lease that runs out five minutes after the claim or the last heartbeat, and `bd show`
says when ("Lease: expires in 4 mins"). The lease is `bd`'s own and its length is not configurable,
so a Wheelhouse cannot lengthen it: seats refresh it at their pauses, and between pauses it lapses.

- **Heartbeat while you hold a bead:** `bd heartbeat <id> --actor <you>` (alias `bd hb`) at each
  natural pause, such as before a long build, a test run or a review wait, not on a timer; a bead
  whose pull request is open needs none. Only the holder can refresh.
  A lease on a bead under active work lapses in the course of ordinary work (any stretch of more than
  five minutes between pauses, a long build or test run included), so a seat does not hand off, or
  stop, to keep it from running out: it heartbeats at the next pause. A refused heartbeat is the sign
  of a lost bead (below), not a lapsed lease.
- **What a lapsed lease does on its own:** nothing. The bead stays in progress and assigned to its
  holder, and another seat's `--claim` is still refused. It only looks abandoned in `bd show`
  ("Lease: expires expired"). Nothing reclaims it on a timer: it stays held until the dispatcher acts. A
  lapse alone is routine and needs no report: a seat that sees one on its own bead heartbeats it, and on
  another's leaves it alone. A seat tells the dispatcher (or the desk, where there is none) only when
  the holder looks gone: no live session, and the lease long expired.
- **A bead with an open pull request is never a dead claim.** (It has a `PR: <url>` note that is
  `OPEN` in `gh pr view <url> --json state`, as in [Dispatching](#dispatching) step 2.) A build bead stays in progress until
  its pull request merges ([Closing](#closing)), so its holder may end its session and wait days
  for a human. A pull request's CI bead (label `source:ci`, `external_ref` that pull request) gets the
  note from its worker once the fix is pushed (`worker-conduct`), so until then it is an ordinary claim.
  Such a bead needs no heartbeat, a lapsed lease on it means nothing, and the
  dispatcher never reclaims it while its pull request is open (draft or not). Once the pull
  request is closed unmerged, the bead is an ordinary claim again.
- **The dispatcher reclaims, and only then.** Once it has confirmed the holder is gone (no live
  session, the lease long expired, and no open pull request for the bead), it runs `bd reclaim --id <id> --older-than <grace>`,
  records on the bead why it did, and re-dispatches it. The bead goes back to ready with no
  assignee, another seat can claim it, and the old holder's `bd heartbeat` is refused. A refused
  heartbeat means you lost the bead: stop, tell the dispatcher, and don't edit it.
- **A merged bead is closed by reclaiming it first.** `bd close` refuses a bead another seat holds,
  so for a bead whose pull request merged the dispatcher runs `bd reclaim`, then `bd close` with what
  happened ([Checking in for lapsed claims](#checking-in-for-lapsed-claims) step 2).
- **Add to a bead's notes only with `bd update <id> --append-notes "<text>"` (or `bd note <id> "<text>"`), never `--notes`.**
  `--notes` replaces every note on the bead, wiping lines others rely on, such as the
  `PR: <url>` line that marks a pull request open.
- **Never run `bd reclaim` or `bd update --force` on another seat's bead.** Only the dispatcher
  reclaims, and only for a seat it has confirmed is gone, or whose pull request has merged. The one forced close a seat may make of
  a bead it does not hold is the desk's close of a human's inbox bead, only through
  `inbox.sh close`, once the work is verified done, and never by hand with `bd close --force`.

## Dispatching

The dispatcher seat hands ready work to idle workers, so the workers stay busy without two
reaching for the same bead. Other seats skip this section.

1. **Who the workers are:** the seats in the roster (`.agents/skills/roster/assets/roster.json`) whose
   group is `workers`, by their `command`. Names still in the workers pool aren't seated yet: ask
   the desk to seat one before handing it work.
2. **Who is idle:** a worker with no work of its own in progress and nothing waiting for it
   (`bd ready --assignee <worker> --json` is empty). A bead in progress counts as the worker's own
   work unless its pull request is open: a bead waiting in review or for a merge is the reviewer's
   and the human's to move, so a worker whose only in-progress beads have open pull requests is
   **idle**. List them with `bd list --status in_progress --assignee <worker> --json`; a bead has
   an open pull request when the `PR: <url>` note on it ([Closing](#closing)) names a
   pull request that is `OPEN` in `gh pr view <url> --json state`. A bead with no such URL, or
   whose pull request is closed unmerged, is still the worker's. A worker with a fix bead assigned
   by a review is not idle: that bead is ready for it.
3. **What to hand out:** `bd ready --unassigned --json`, tasks only (no epics), highest priority
   first. Leave review and design beads to the crew: hand out only work a worker can do alone.
4. **Who can take it:** a worker whose roster seat lists `specialities` is a specialist. Each
   speciality is a bead label, such as `repo:ynh` or `lang:go`, and a specialist takes only
   beads carrying one of its labels. A worker with no `specialities` is general purpose, and
   takes anything. For each bead, in order:
   - **specialist first:** an idle worker with a speciality the bead carries;
   - **fall through:** if every such worker is busy, an idle general-purpose worker;
   - **fall back:** if no worker has the speciality, an idle general-purpose worker.
   Never give a bead to a specialist whose specialities it doesn't carry. If nobody can take it, leave it
   unassigned and say why; if there is no general-purpose worker at all, say the Wheelhouse
   should have one.
   **Never hand a release bead to a worker.** The releaser owns every release: every tag, release
   pull request, release check, back-merge and package publish, in any repository. Leave such a
   bead unassigned and report it to the desk, which routes it to the releaser. The same goes for
   "can we release?": the releaser keeps each milestone's readiness record and answers it.
5. **Who goes first:** when more workers could take a bead than there are beads, give it to the
   one who has closed the fewest beads (`bd list --status closed --assignee <worker> --json`), in
   roster order on a tie, so the work is shared out.
6. **Assign, one bead per idle worker,** and no more than you may wake: [count the free
   sessions](#counting-free-sessions) first.
   `bd update <id> --assignee <worker> --if-assignee '' --json`. The guard makes it atomic: if the
   bead was taken meanwhile, nothing changes and `bd` exits 13. Move on to the next bead.
7. Never reassign a bead that is in progress, and never assign to a worker who already has work of
   its own: a worker whose in-progress beads all have open pull requests has none (step 2), so it
   may be given a new bead while they wait.
   The one exception is a reclaim after confirming the holder is gone ([Keeping your
   claim](#keeping-your-claim)): record why on the bead, then dispatch it again as in step 6.
8. Report who got what, who is still idle, and what is left unassigned. With a tracker, each
   dispatch note names the bead's item, its release, and whether its pull request closes the item
   or is part of it, read from `<skills>/work-graph/scripts/open-pr.sh --dir <the Wheelhouse> --bead <id> --dry-run`
   (`item`, `release`, `relation`), the logic the worker's pull request will use. It is a snapshot taken now: `open-pr.sh`
   recomputes it when the PR opens, and that result wins. Without a
   tracker (`kind: none` or no `tracker.json`), for a `housekeeping` bead with no item, or for a
   bead in an exempt repository (`"exempt": true` in the output), the note has no tracker line. A bead the script refuses (no item, or no release) isn't handed out:
   leave it unassigned and say why. On exit 3 (a fault, not a refusal), report it to the desk and
   dispatch nothing.
9. When you wake a worker for its bead, start it on its roster model, from the `add-seat` skill's
   `<skills>/add-seat/scripts/model.sh --seat <worker>`: `--model` (the tier word) for a launcher or
   a `delegate_to_<worker>` call, and for a subagent the Agent tool's `model` set to the `resolved.model`
   of its `--format json` (the Agent tool takes `sonnet`, `opus`, `haiku`, never a tier word; with a
   `null` `resolved` leave `model` out). The bead's labels come first ([Model and effort
   labels](#model-and-effort-labels)), and check it is not waiting on a usage limit
   ([A seat stopped on a usage limit](#a-seat-stopped-on-a-usage-limit)).
10. **A worker woken as a subagent ends with its report.** It lives only as long as the session
    that woke it, so its brief says to finish by returning its report (after syncing memory), not
    by asking to be restarted. Whichever seat woke it (the desk, or a dispatcher in a session of
    its own) checks for workers still running before it hands off or exits, and waits for them or
    tells the human which would be lost.
    **A worker woken with `delegate_to_<worker>`** is a ynh delegate, not a subagent: its brief ends the same way,
    but it outlives the session that woke it. Record its task id when you start it, and retire the record once you
    have relayed its result: that seat may then hand off while it runs, and its next session finds it (the
    `handoff` skill, "ynh delegates outlive the session").

## Counting free sessions

Whoever starts a session (the dispatcher, the desk, a seat runner) asks first, and takes the number from here, never
from a charter:

```bash
bash <skills>/work-graph/scripts/slots.sh --dir <the Wheelhouse>
# {"wheelhouse":{"live":7,"limit":9},"machine":{"live":9,"limit":16},"free":2}
```

Start no more sessions than `free`; at 0, start none, and leave the work for a later round. It reads one `ynh ps`
and counts the live and orphaned sessions (an orphaned run's process is still running: it may be a delegate still
working for a session that handed off, so never run `ynh reap` to free a slot). `wheelhouse` counts those of
this Wheelhouse's seats, the desk included, against `limits.sessions` in `wheelhouse.json` (9 if unset); `machine`
counts them all against `YNH_DELEGATION_MAX_LIVE` (16 if unset); `free` is the smaller remainder. ynh refuses only a
delegation past its own limit, never a plain `ynh run`, so this count is what holds a launcher back. A subagent is
no `ynh` session and is not counted. A read that fails prints `free: 0`, says why on stderr and exits 2 or 3: start
nothing, and report the fault to the desk (the desk tells the human).

`limits.reviewers` in `wheelhouse.json` (3 if unset) is the most reviewer sessions to run at once; `slots.sh` does
not count it.

## Model and effort labels

A bead may carry a `model:<tier>` label (`model:fast`, `model:balanced` or `model:deep`) and an
`effort:<level>` label (`effort:low`, `effort:medium` or `effort:high`), set by a human or by the designer
when the bead is cut. Whoever wakes a seat for the bead (the desk or the dispatcher) passes them on the
call: the `model` and `effort` arguments of `delegate_to_<seat>`. With no `model:` label the seat's roster
tier applies (its own, else its group's default), passed as the tier word (`model.sh --seat <seat>`); with no
`effort:` label pass no effort. The Agent tool takes no tier word: wake a bead with a `model:` label through
`delegate_to_<seat>`, or, where the seat has no such tool, give the Agent tool the model the tier maps to for
its vendor (ynh's built-in Claude row is `fast` `haiku`, `balanced` `sonnet`, `deep` `opus`; a harness's
`model_tiers` or ynh's config can change it). A usage limit never changes the labels or the tier.

## A seat stopped on a usage limit

ynh marks a delegation whose vendor stopped on a usage limit `failed` with `reason: usage_limit`, and
`resets_at` when the vendor gave a reset time (`delegate_status`, `delegate_result` and `delegate_list`; needs
ynh v0.20.0, and on an older ynh the failure is a plain one). The waker then records it, once:

```bash
bash <skills>/work-graph/scripts/usage-limit.sh record --dir <the Wheelhouse> --bead <id> --seat <seat> \
  --from <you> --reason usage_limit [--resets-at <resets_at>]
```

It releases the seat's session hold, notes `usage_limit: seat=<seat> resets_at=<time|none>` on the bead and
reports to the desk, which tells the human. Leave `--resets-at` out when the result has none; never guess one.
There is no retry, no change of model tier and never another vendor. Wake nothing for that bead until the
reset has passed: before waking a seat for any bead (and before reclaiming or dispatching it again), run
`usage-limit.sh check --bead <id>`, which exits 10 while the bead waits. With no reset time it waits until a
human says the limit has lifted, and then `usage-limit.sh clear --bead <id> --from <you> --why "<who said so>"`.
A release that reports `not-yours` or `unknown` left the hold in place: tell the desk.

## Checking in for lapsed claims

The dispatcher looks for lapsed claims at every check-in (each time it wakes, and before it reports
who is idle), because nothing else prompts it to. Other seats skip this section.

1. List the beads in progress: `bd list --status in_progress --json`. Skip any labelled `session:<command>`: it is
   no longer a seat's hold (that is a local file now: the wake skill's "One live session per seat"). It is either an
   old hold left until someone closes it by hand, or the long-lived marker a start from a different machine writes
   its comment to; it is claimed with no lease on purpose, and it is never reclaimed. For each, `bd show --json <id>`
   has `lease_expires_at` and `heartbeat_at`: a lease whose `lease_expires_at` is in the past has
   expired (`bd show` prints it as "Lease: expires expired (heartbeat 28 mins ago)" or "Lease:
   expires in ...").
2. Set aside any bead whose lease is live, and any with an open pull request (its `PR: <url>` note
   is `OPEN` in `gh pr view <url> --json state`): that is waiting on a review or a merge, not dead.
   A bead whose pull request has merged but which is still in progress is not a dead claim either,
   but `bd close` from the dispatcher is refused while the worker holds it (`reclaim or use --force
   to override`), and the dispatcher never uses `--force` on another seat's bead. Close it in two
   steps: `bd reclaim --id <id> --older-than <grace> --actor <you>` (once its lease has expired and
   the holder has no live session; if the lease is still live, leave it for the next check-in), then
   `bd close <id> --reason "<what happened>" --actor <you>`, as in [Closing](#closing).
3. For a bead whose lease expired well past the grace period (more than ten minutes ago) with no
   open pull request, confirm the holder is gone: no live session for that seat. Then reclaim it,
   record why, and re-dispatch it, as in [Keeping your claim](#keeping-your-claim). If the holder
   may still be working, leave the bead alone and say so in the report.

## Breaking work down

1. Create the epic: `bd create "<goal>" -t epic -p <0-4> --json`.
2. Create each task under it: `bd create "<task>" --parent <epic> -l repo:<repo> -d "<what done looks like>" --json`,
   with `--external-ref` set to its tracker item (see "Linking the tracker").
   Every task names the one repository it touches in a `repo:` label, such as `repo:api` or
   `repo:docs`. Split a task that touches two. The one exception is a bead for a human (see
   "Needing a human") whose work touches no repository, such as a decision.
3. Order them: `bd dep add <later> <earlier>` makes `<later>` wait for `<earlier>`. Add a link only
   where the order matters; tasks that can run side by side stay unlinked. A build bead that
   waits on a design depends on the design bead (`bd dep add <build> <design>`); whoever files the
   design bead adds the link.
4. Check the shape: `bd ready --json` should list only the tasks that can start now.
5. Report the epic, its tasks in order and what is ready first. Don't claim them unless asked.

## Handing a design on

When a design is agreed, it goes one of two ways:

- **Build work already exists:** the build bead depends on the design bead (`bd dep add <build>
  <design>`). The designer writes the design on the build bead (`bd update <build>
  --append-notes "<the design>"`) and closes the design bead. Closing it frees the build bead: it
  appears in `bd ready` and the dispatcher picks it up on its next round, like any ready work. The
  designer asks the desk for nothing, and the desk is never asked to relay it.
- **New work, with no build bead yet:** the designer writes the design on its bead and hands it to
  the desk, which wakes the programme manager (where one is seated): an audit, a spike or a
  finished design goes to the programme manager first, who places it in the roadmap and files its
  tracker item, and only then are build beads cut, against that item (see "Linking the tracker").
  Review fixes stay the reviewer's beads and CI failures the CI watcher's.

## Linking the tracker

A Wheelhouse may have a tracker (GitHub Issues, JIRA or another) for the humans' project view,
beside the work graph. Its config is `tracker.json` at the Wheelhouse root; the shape, and how to
read it, is in [references/tracker.md](references/tracker.md). Nothing here assumes a particular
tracker: use the config's names and the adapter's commands.

1. **A build bead links its tracker item.** `external_ref` holds the item's full URL or key, as
   the config's `item.reference` says: `bd create ... --external-ref "<reference>"`, or
   `bd update <id> --external-ref "<reference>"`. File the tracker item first, then cut the bead.
   Never cut a build bead with the field empty, except as rule 2 says.
2. **Only housekeeping beads, and beads in an exempt repository, go without.** Housekeeping is work
   with no place in the humans' project view: tidying the work graph, refreshing a seat. Add the
   label (`-l housekeeping`) when creating one. A bead whose `repo:` label is in the config's
   `exempt_repos` needs no item either (rule 4). A merge, review or decision bead for a human is
   not a build bead and needs no item.
3. **The release comes from the item, never the bead.** Read it with the tracker adapter's
   `release <item>` (`scripts/tracker-<kind>.sh`); don't copy a milestone, fixVersion or version onto the bead, where it would go stale
   when the humans move the item.
4. **With no tracker** (`kind: "none"`, or no `tracker.json`) there is nothing to link: leave
   `external_ref` empty, and don't invent a reference. The same holds for a bead in an **exempt
   repository**: one whose `repo:` label is named in the config's `exempt_repos` (a Wheelhouse's
   own repository, say, which plans in beads). It needs no item, and `open-pr.sh` opens its pull
   request with no issue, no closing link and no milestone.
5. **Check before you rely on it.** Never call an adapter on a reference that hasn't passed
   `item.pattern`. `tracker.json` holds no commands, and nothing in it is ever run (see the
   reference). If a reference doesn't match, say so and ask
   the desk; don't edit it to fit.

## Opening a pull request

A worker that hands work over with a pull request opens it only with this skill's
`<skills>/work-graph/scripts/open-pr.sh`, never `gh pr create` by hand, so the PR carries its tracker item and release:

```bash
bash path/to/work-graph/scripts/open-pr.sh --dir <the Wheelhouse> --bead <id> \
  --actor <your command> [--body-file <file>] [--title "<conventional title>"] [--base <branch>] [--head <branch>]
```

Run it from the repository's worktree; `--dir` is the Wheelhouse, where `tracker.json` and the
work graph are. The script signs the body for you: your byline (`**Name** · <wheelhouse> <role> seat`) goes
first, taken from `--actor`, else `BEADS_ACTOR`, else a headless run's delegation record, and it must be a
seat in the roster (a roster's top-level `"wheelhouse"` names the Wheelhouse in the byline; without it the
`--dir` folder's name is used). With no seat it refuses and opens nothing. Without `--body-file` the body is
built from the bead (id, title, description). It refuses, even on a dry run, a title or body holding a local
machine path (`no-local-paths.sh`; it names the line). What else defaults:

- `--title` defaults to the bead's title; pass a conventional title when the repository wants one.
- `--base` defaults to the repository's default branch, except a hotfix: `hotfix/<release>` when the
  repository has that branch, or `main` for a bead labelled `hotfix`. Pass it to override.
- `--head`, the remote branch to open from, is taken from your branch's upstream when its name
  differs from the local one. A seat that pushed to another seat's branch from its own worktree,
  with that branch set as the upstream, needs no workaround; pass `--head` only to name a branch
  explicitly.

The script:

1. reads the bead's `external_ref` and the release from the item (the adapter's `release`),
   and opens a **draft** PR with the release set where the tracker supports it (a GitHub
   milestone);
2. writes the tracker's own closing link at the end of the body: on GitHub, `Closes #N` when this
   bead is the last open bead on the item, `Part of #N` when others remain (an open bead in an
   exempt repository, one whose `repo:` label is in `exempt_repos`, is not counted: it opens no
   closing link, so it never holds the item open);
3. **refuses**, opening nothing and saying why, a bead with no `external_ref` that isn't labelled
   `housekeeping` and isn't in an exempt repository, a reference that doesn't match `item.pattern`, and an item with no release.
   Fix the cause (file the item, ask the desk to set its release) and run it again;
4. with no tracker (`kind: "none"`), still opens the PR, with no item and no release;
5. **refuses a review fix bead or a pull request's CI bead**: one whose `external_ref` is the URL of
   the pull request it fixes (the reviewer or the CI watcher sets it when filing), not a tracker item. Its worker pushes to that pull
   request and never opens another. `--dry-run` exits 0 with `review_fix: true`, the pull request in
   `pr`, and `item`, `release`, `closing` and `relation` empty; a real run exits 1.
6. **exits 3 after the pull request may already be open**: when `gh` printed no pull request URL, or when
   it opened the pull request but could not note `PR: <url>` on the bead (after retries). Exit 3 is a
   fault, not a refusal. Do not run `open-pr.sh` again, which could open a second pull request: look
   for the pull request on the repository, and run the `bd note <bead> "PR: <url>"` the script printed
   (with `--actor <command>`).

Everything GitHub-specific is in `scripts/tracker-github.sh`; another tracker gets a
`tracker-<kind>.sh` with the same two commands (`closing`, `pr-flags`), and until it does,
`tracker-generic.sh` names the item in the body and sets no release. `--dry-run` shows what it
would run. A PR with no tracker item of its own (a Wheelhouse process change, say) is a bead
labelled `housekeeping`; do not close a tracker item from it.

## Resolve review threads

A repository can require every review thread to be resolved before a merge, and a reply saying "fixed" resolves
nothing. The reviewer resolves each settled thread before a ready verdict, taking the pull request out of draft or
asking for a merge. A thread is settled when the reviewer has checked, at the pull request's current head, one of:

- its fix is in;
- it needs no code change: the reviewer accepts the author's answer;
- its finding no longer applies. An outdated thread (`isOutdated`) is not settled by that alone: the lines moved,
  so check the finding.

Where no fix settles it, reply on the thread with the reason before resolving it. Every other thread stays open.

Who opened a thread decides who resolves it. The reviewer resolves a settled thread it opened, or one another review
seat or a bot opened. A thread a person opened is left for them: reply with what was checked, don't resolve it, and,
if it is settled, name it in the verdict as waiting for its opener to resolve it (that does not hold back a ready
verdict). Seats and people can post under one account, so read the byline: a seat's thread belongs to a review whose
first line is a seat's byline. Treat a thread you cannot place as a person's.

List the open threads, each with its link, who opened it and the first line of the review it came with:

```bash
gh api graphql --paginate -f owner=<owner> -f repo=<repo> -F number=<n> -f query='
  query($owner: String!, $repo: String!, $number: Int!, $endCursor: String) {
    repository(owner: $owner, name: $repo) { pullRequest(number: $number) {
      reviewThreads(first: 100, after: $endCursor) {
        pageInfo { hasNextPage endCursor }
        nodes { id isResolved isOutdated path comments(first: 1) { nodes {
          url author { __typename login } pullRequestReview { body } } } } } } } }' \
  --jq '.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved | not) | .comments.nodes[0] as $c
    | {id, path, isOutdated, url: $c.url, author: $c.author.login, type: $c.author.__typename,
       review: (($c.pullRequestReview.body // "") | split("\n")[0])}'
```

Then resolve each settled one that is yours to resolve, by its `id`:

```bash
gh api graphql -f id=<thread id> -f query='
  mutation($id: ID!) { resolveReviewThread(input: {threadId: $id}) { thread { isResolved } } }'
```

## After a ready verdict

The reviewer's step once a review's verdict is ready to merge is one script, never three hand-run commands:

```bash
bash <skills>/work-graph/scripts/ready-for-merge.sh --url <pull request URL> --bead <the bead it closes> \
  --method <merge method> [--from <seat>] [--dir <the Wheelhouse>]
```

It sets the pull request's merge label, takes it out of draft and writes the verdict as one note on the work
bead: `review <sha7> ✅ merge:<method>` (`<sha7>` the pull request's head). The note starts with a `PR: <url>` line
when the bead's last one names another pull request, as when a back-merge's verdict goes on its release bead. No
review bead and no merge bead is filed. For the other verdicts, write the note yourself with `bd note <work bead> "review <sha7> ❌ fixes:<round bead>"`
or `"review <sha7> ❓ decision:<inbox bead>"`. `inbox.sh show` lists every open work bead whose latest review note
is ✅ at its pull request's current head under "Ready to merge", each as a link with its merge method; a moved
head, a draft or a conflict holds it, and it leaves by itself when the work bead closes on the merge. A human
still merges. Readers still accept an old-style review or merge bead. `inbox.sh assign --kind merge` stays for
the rare pull request no review covers. `--method` is a key of `wheelhouse.json`'s `merge_labels`
(`merge commit` or `squash` by default). `--from` defaults to `$BEADS_ACTOR`, and the script refuses with neither.
It refuses, changing nothing, when the work bead's latest note is already a ✅ at the same head, an old-style merge
bead for that URL is still open, the pull request is merged or closed, or the repository lacks the label (declared in its `labels.tf`, never created by the script). It never merges.

Never run it for a trial seat's pull request (a branch that adds a `harnesses/<command>/`, opened as a trial): that
pull request stays in draft whatever the verdict, and the script can't tell it from any other, so it would take it
out of draft and write the ✅ note that lists it under "Ready to merge". Post the verdict, say it is ready if it is, and leave the pull request in draft.

## A private advisory fix

The fix in a security advisory's temporary private fork is merged by a person with `scripts/merge-advisory.sh`,
never by a seat. After reviewing it, ask for the merge through the inbox (`inbox.sh assign --kind merge`, `--url`
the private pull request) and put the whole command in the description, with `<skills>` written out as its full
path and one `--head <base branch>=<reviewed sha>` for each pull request in the fork:

```bash
bash <skills>/work-graph/scripts/merge-advisory.sh --repo <owner/name> --ghsa <GHSA-id> --head <branch>=<sha>
```

The person's guide: `docs/wheelhouse/merge-an-advisory-fix.md` in eyelock/assistants.

## Who's working on what

- In progress, with who has it: `bd list --status in_progress --json` (the `assignee` field).
- One seat's history: `bd list --assignee <name> --all --json`.
- One bead in full, with its audit trail and what it waits on: `bd show <id> --json`.
- What is blocking a task or an epic: `bd blocked --json`, or `bd show` each open child and read
  the `dependencies` whose `dependency_type` is `blocks`.

## Needing a human

Some work only a human can do: a merge, a decision, a credential. Never wait for it silently, and
never do it yourself. Ask through the humans' inbox, with this skill's inbox script
(`<skills>/work-graph/scripts/inbox.sh`, run where ynh installed it; a Wheelhouse keeps no copy), which takes every name from the roster (a seat on trial, whose `harnesses/<command>/AGENTS.md` is on the checked-out branch with no roster entry yet, may ask as `--from` too):

1. **Who:** a named person only when you know who: they asked for the work, or they have named
   themselves at the desk this session. Otherwise the default human (`--to default`, the
   roster's human with `"default": true`), whom every desk shows. A named person is `--to
   <command>`, their name in lowercase; they need no roster entry. Never a name you guessed.
2. **Assign a bead** for it, blocking the work it holds up, so that work waits and its wait is
   visible:

   ```bash
   bash <skills>/work-graph/scripts/inbox.sh assign --from <your command> --to default \
     --title "Merge <repository> #<n>" --url <the pull request's URL> --blocks <your bead> \
     --repo <repository> \
     --description "<who asked, why, and what done means: merged, so <your bead> can go on>"
   ```

   It is created as you (`--from`), so the human sees who asked. A merge or review needs `--url`,
   or the script refuses it. Ask for a merge only once the pull request has left draft: with `gh`
   available the script refuses a draft, merged or closed pull request and says why (a merged one needs no merge: close its work bead) (without `gh` it warns and carries on). Find the pull request's URL, or ask for it. Don't invent one. Like
   every task, it carries the `repo:` label of the one repository it touches: `--repo`, or, left
   out, the `repo:` label of the bead it blocks. A merge or review is refused without one; a
   decision or credential that touches no repository goes without. A merge gets its own small
   bead, even when your own bead is about the same change. When you report it, name the pull
   request by its short form as a Markdown link, such as
   `[<repository> #12](https://github.com/<owner>/<repository>/pull/12)`.
3. **Give them something to read,** such as a weekly report or a milestone that moved, as a
   report: a bead labelled `inbox:report`, priority 3 unless you pass `--priority`, with no
   `--url` or repository needed. It stays in their inbox, listed after the merges, reviews and
   decisions, until the human closes it:

   ```bash
   bash <skills>/work-graph/scripts/inbox.sh assign --from <your command> --to default --kind report \
     --title "<what it reports>" --description "<the report>"
   ```

   `--priority <0-4>` sets any inbox bead's priority (0 highest); without it, a bead other than
   a report keeps bd's default, 2.
4. **Tell them things** that need no action with a note instead of a bead: it waits in their
   inbox, in the Wheelhouse's memory (through `memory.sh`: ynm namespace `wheelhouse/<wheelhouse>/human/<command>` tagged
   `inbox`, or Beads keys `human/<command>/note/...`), until the desk relays it:

   ```bash
   bash <skills>/work-graph/scripts/inbox.sh note --from <your command> --to default --content "<the news>"
   ```

   Name anything on the web by its short form as a Markdown link, such as
   `[<repository> #12](https://github.com/<owner>/<repository>/pull/12)`, never a bare `#12` or
   a bare URL.
5. Then carry on with other ready work, or hand off: your blocked bead comes back to `bd ready`
   once the human closes theirs.
6. **The desk closes their bead** when they tell you it is done (a merge landed, a decision made)
   and the work is verified, with a reason saying what they did. Other seats leave it to the
   desk. `bd close` on a bead like this needs `--force`, and `inbox.sh close` is the only
   sanctioned way to force it:

   ```bash
   bash <skills>/work-graph/scripts/inbox.sh close <bead> --reason "<what the human did>" --from <desk command>
   ```

   (`done` is an alias.) It refuses a `--from` that is not the desk, a bead that has no `inbox`
   label and one that is not assigned to a human, so it cannot close a seat's work.

`bash <skills>/work-graph/scripts/inbox.sh show` prints what is waiting for the humans, and the desk's wake opens with
it. If bd or ynm fails, it exits 3 and names the failure in `errors`, still printing what the other
returned: a broken tool never reads as an empty inbox. A merge item whose pull request is not ready is not the human's to do: `show` leaves it out of `beads` and lists it apart, with why, and the desk acts on it: `held` (draft or conflicting) waits and returns by itself; `merged` is done, so the desk closes the item with `inbox.sh close`; `closed` (without merging) needs the desk to route it, because its work is stuck. All the pull requests are read in one bounded gh call (`WL_INBOX_GH_SECS`, default 10); if it fails or runs out, every item is kept. Who is at the desk is per session: with no name, the desk shows the default
human's inbox; when someone names themselves ("it's me, <name>"), the desk runs
`bash <skills>/work-graph/scripts/inbox.sh show --name <Name>` for the rest of the session, which adds their inbox
(the beads assigned to their lowercase name, and the ynm notes in their human namespace). Nothing is
registered or written to the repository: no roster entry, no email, no username.

## Standing orders

A person's permission to merge, tag or publish ahead of time is a record in `standing-orders.json` on the
Wheelhouse's `main`, shown at the desk's and the releaser's wakes. A merge that an order covers is made
with `<skills>/work-graph/scripts/merge-by-order.sh <pull request URL>`, never `gh pr merge`. Before
proposing an order, or acting on one, read `references/standing-orders.md`.

## Asking another seat

When you need something from another seat (an answer, a piece of work, a hand-back of work that isn't
yours), never ask the human which seat to try, and never improvise a message to a session you can't
name. Open an **ask**: a bead in the work graph, with this skill's `<skills>/work-graph/scripts/ask.sh` (beside `inbox.sh`, which stays about humans; `<skills>` is the folder that holds the skill folders, as the wake skill says). An ask is recorded, shows at the answering
seat's wake and can be flagged when it is left unanswered.

An ask is a bead labelled `ask` plus one kind:

| Kind | What it is | Assigned to | Blocks | Ends when |
|---|---|---|---|---|
| `ask:question` | something you need to know | the seat that answers it | your bead | you close it after reading the answer |
| `ask:request` | something you need done | the seat that does it | your bead | you close it after checking it was done |
| `ask:return` | a bead handed back as outside your charter, unclear or unsafe (no new bead) | the desk (`--to desk`) | nothing new | the desk reroutes it or asks the human |
| `ask:report` | something the human or the desk must decide, act on or know as a risk, needing no answer to you (a ynm memory in the desk's namespace, not a bead) | the desk (`--to desk`) | nothing | the desk retires it with `memory.sh forget` once it has relayed or acted on it |

1. **Open it** (a question, a request or a report):
   `bash <skills>/work-graph/scripts/ask.sh open --to <seat> --kind question --title "<what you need>" --from <you> --blocks <your bead>`.
   Address it to the seat that answers it, by its `command`. Only when you don't know who answers
   does it go to the desk (`--to desk`), and it routes it. `--blocks` makes your bead wait on it, and the
   repository label comes from that bead. It prints the answering seat's live interactive session address from `ynh ps`,
   `ynh:<uuid>`, which is empty when the seat has no live interactive session (only where `ynh ps` is
   unavailable does it fall back to `<wheelhouse>-<command>`, the desk just `<wheelhouse>`). A `ynh:<uuid>`
   reaches a session over A2A (the delegate tools), but a Claude SendMessage nudge needs the session's
   ListAgents name, not a `ynh:<uuid>`: the comms skill says what to do with it. **Nudge interactive
   sessions only:** a message to a headless run (a delegate or a one-shot) is held for approval and
   not delivered, so put it on the ask. A `delegate_to_<seat>` task is not a nudge: a queued task
   waits, and with no live session it starts a headless run. A seat with that call still messages a
   live interactive target. **A delegated run** (`YNH_DELEGATION_RECORD` is set) sends no message at all,
   since it would be held and not delivered: it records the ask and names it in its final report.
2. **Answer** (the seat the ask is assigned to):
   `bash <skills>/work-graph/scripts/ask.sh answer <ask> --text "<the answer>" --from <you>` comments the answer and
   re-assigns the ask to its asker. The asker reads it under "Waiting for you" at its next wake and
   closes the ask, which unblocks its bead. A question or request is closed by the asker, not the answerer.
3. **Return** a bead that is outside your charter, unclear or unsafe:
   `bash <skills>/work-graph/scripts/ask.sh return <bead> --reason "<why>" --from <you>` comments why, releases your claim and
   re-assigns the same bead to the desk as `ask:return`. No new bead is made. A report is not returned.
4. **Report** something that needs no answer with `--kind report` (to the desk, the default): `bash <skills>/work-graph/scripts/ask.sh open --kind report --title "<bead id and what>" --description "<detail>" --bead <the bead it concerns> --from <you>`.
   It creates no bead: it writes one ynm memory in the desk's namespace (kind `report`, tagged with the bead), as
   `inbox.sh note` does for a human. The desk's wake lists it under "Reports to read" and retires it with
   `memory.sh forget` once relayed, with no hand-back. Report only what no sensor sees (blocked, failed, gave up,
   or an item a pull request delivers and leaves open): a pull request that opened, or whose head moved, is already
   printed by `ready-for-review.sh`. A report bead made
   before this stays an ask until the desk closes it.
5. **Check in.** Run `bash <skills>/work-graph/scripts/ask.sh show` at each natural break: after closing or handing back a
   bead, and before picking up the next. It lists the open asks assigned to you with their age, and
   exits 3 saying what failed when it couldn't read them, never an empty list. Do this on every vendor:
   a nudge may not reach you.

The desk's wake lists every open ask with its age (and, beside them, the unread reports: `ask.sh show --all` prints them as `reports`), and, once [assistants #263](https://github.com/eyelock/assistants/pull/263) merges, the patrol will flag one left
unanswered past a threshold, once (planned: `patrol.sh` has no ask kind yet). Asking a human is different: that is the inbox, above.

## Closing

When a bead closes depends on what kind it is:

- **A build bead closes when its pull request merges**, never at review and never when the pull
  request opens. The patrol's `close-merged.sh` closes it, releasing the author's claim, on the
  first patrol after the merge; it skips a bead blocked by an open bead, so an old-style reviewed bead waits
  for the desk to close its `inbox:merge` bead (`inbox.sh close`) and closes on the patrol after
  that; a bead reviewed with a ✅ note has no merge bead and closes on the first patrol after the merge. A review fix bead, and anything the patrol reports as an `error`, are closed by hand. Until then it stays in progress with the worker, and a ready review does not
  release it. `<skills>/work-graph/scripts/open-pr.sh` notes the pull request on the bead (`PR: <url>`) when it opens it:
  that note is the one signal everything else reads to see a pull request is open (the dispatcher's
  idle check, the wake, the dead-claim check). Open pull requests only with the script; if its
  note failed, it says so, and you add the note with `bd note <id> "PR: <url>"`.
- **A bead with no pull request closes when its worker has handed the work over.** In a Wheelhouse
  that hands work over without pull requests (the constitution's "Handing over work" says to leave
  changes uncommitted, say, or the work is not code), the worker closes the bead with what
  actually happened when the work is done and handed over; there is no merge to wait for.
- **A review bead is closed by the reviewer** who holds it, when the verdict is posted.
- **A fix a review asks for is a bead for the pull request's author**, linked to the bead it came
  from, not a bead for whichever worker is idle. The author already has the branch and the context.

1. Close with what actually happened: `bd close <id> --reason "<what was done>" --json`.
   **The record is never falsified.** If something was skipped, failed or left for later, the
   reason says so, plainly: "Released for macOS; the Linux build was skipped (runner down)."
   Create a new bead for the leftover work if it still needs doing.
2. Then record what happened as an event, so the Wheelhouse can look it up. An event is not a
   fact: it does not top every wake, and `memory.sh recall --shared` does not return it (ask with
   `--kind event`). Keep `--kind fact` for what stays true, such as a gotcha.

   ```bash
   bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --kind event --bead <id> \
     --text "<id>: <what happened, including anything skipped>"
   ```

3. Write your close note: one memory in your own namespace, two lines, no more. The first line is
   what surprised you; the second is where the sharp edges were. Do it when you close a bead and
   when you give one to another seat unfinished, releasing your claim. A session handoff that keeps
   your claim is neither: your handoff notes carry that, and you write the close note when the
   bead closes. Your next wake shows the latest three, except with `wake: brief`, which prints none: read
   them with `memory.sh recall --seat <command> --kind close-note --limit 3`.

   ```bash
   bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --seat <command> --kind close-note \
     --bead <id> --text "Surprised: <what>.
   Sharp edges: <where>."
   ```

   If nothing surprised you, say so in the line; don't invent a lesson.
4. If the work taught you something for next time, a gotcha or a step that was nearly missed, keep
   it in the Wheelhouse's memory as well (see below), not in the bead and not in a file.
5. Run `bd ready --json` and say what the close unblocked.

## Memory goes through memory.sh, never `bd remember`

Beads ships its own memory (`bd remember`, `bd memories`) and `bd prime` tells agents to use it.
**In a Wheelhouse, don't call them.** The Wheelhouse chooses where memory lives, and
`<skills>/work-graph/scripts/memory.sh` is the one way in. When asked to remember something, use it:

| What | Command |
|---|---|
| A fact or gotcha, for everyone | `bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --kind fact --text "..."` |
| Read the facts back | `bash <skills>/work-graph/scripts/memory.sh recall --shared` |
| What happened to a bead (events, not facts) | `bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --kind event --bead <id> --text "..."`; read back with `recall --shared --kind event` |
| Retire a memory | `bash <skills>/work-graph/scripts/memory.sh forget --id <id> --reason "..."` |

`memory.sh` limits two of a seat's memories, on both backends: an identity over 700 characters is
refused, and a handoff over 1,900 is refused the first time, saying by how much. The next handoff within
the hour is saved whatever its length. A close note is kept as an episode.

Likewise, don't track work in Markdown files, TODO lists or memory. If it is work, it is a bead.

## Pushing the work graph

`<skills>/work-graph/scripts/bd-push.sh` pushes the work graph to its Dolt remote, bounded to 120s (`--secs`); the patrol watch runs it every tick. In bd's proxied-server mode it pushes with `bd sql "call dolt_push('origin','main')"` and then, at most every `--gc-every` minutes (default 1440, a day), runs `bd gc --skip-decay --force` bounded to 300s. A GC rewrites the table files, so the next push uploads them again and cannot fit 120s: any GC attempt marks the next push `pending` in `.wheelhouse/bd-gc.json`, and a pending push is bounded by `--big-secs` (default 900) until one succeeds.

The Wheelhouse sets the GC interval with `BD_PUSH_GC_EVERY` (minutes; 0 turns GC off) in the environment of the process that runs the push. The watch runs it with its own environment, so set the variable where the session that arms the watch gets its environment (under `env` in the harness's settings, or exported before the session starts). `--gc-every` beats the variable when the push is run by hand.
