---
name: seat-conduct
description: 'The conduct every seat of a Wheelhouse shares, held once - how to word anything a person reads, why a seat works only in its own worktree, how to act in the work graph, how to hand a bead back or ask another seat or a human, what to do on a review fix of your own pull request, outward actions and the freezes that stop them, and what a retro bead is. Load it first, before any Bash command or write, whenever you are a seat acting for the Wheelhouse: drafting a pull request, review, comment, bead or note (including adding a note to a bead), working in a repository, or making a worktree to fix or test a branch (never git stash, even in your own worktree; never switch branches or check out in a shared checkout), claiming, closing or reassigning a bead, opening or fixing a pull request, a review fix and its miss:<kind> label, handing a bead back, asking for a decision, or meeting a bead labelled retro. Not for waking (the wake skill), adding a seat (add-seat), a retro''s own rounds (retro) or release planning.'
allowed-tools: Bash Read
---

# Seat conduct

These rules are the same for every seat: the desk, the crew, the standing roles and the workers. Each
is here once. A charter says who a seat is, what it may and may not do and where its out-of-mandate
work goes, and names this skill; it never repeats a rule below.

**Precedence.** Your Wheelhouse's constitution (its `AGENTS.md`) holds the rules for the record. Where it
differs from this skill, follow the constitution. A charter can narrow what is here, never widen it;
when they differ, follow the charter and say so on the bead.

`<command>` below is your own seat's command (the lower-case name in your charter's first line).
`<wheelhouse>` is the Wheelhouse's name, which is also the desk's command. `<skills>` is the folder
holding this skill's folder. Seats are named here by role: the desk, the reviewer, the coach, the
programme manager, the dispatcher; the roster skill says which name holds which, and who the default
human is.

## Words for people

Everything a person will read is chat, beads, notes, handoffs, pull requests, issues, reviews,
comments, docs and commits.

- **Name a web resource by its short form, always as a link.** A pull request, issue, CI run, review,
  commit or page is `[app #636](https://github.com/acme/app/pull/636)`, never a bare `#636` and never
  a bare URL.
- **Give a local path in full, but only in what stays on the machine.** In chat, beads, notes,
  handoffs and memory use the full path (`/Users/<you>/<workspace>/<wheelhouse>/AGENTS.md`), almost never a
  relative one, which hides which checkout or worktree you mean. Code and config keep their portable
  relative paths.
- **Never put a local path on GitHub.** Pull request and issue bodies, reviews, comments and commit
  messages use repository-relative paths (`infra/github`, `docs/trust.md`) or links, never a home,
  scratch or temp path (`/Users/...`, `~/.<wheelhouse>/scratch/<seat>/...`, `/tmp/...`, `/private/...`). If a
  path has no repository-relative form, drop it. This includes your own worktree's location.
- **Never name a human to say who must act.** In anything you post or put on record (pull requests, reviews,
  comments, beads, notes, docs, commits) say what is needed and the options, impersonally: "Decision
  needed before merge: A or B", "Next action: a maintainer merges the pull request first". Never "for
  <name>", "<name> decides" or "question for <name>". In chat, call the human "you".
- **Sign what you post on GitHub.** Everything a seat posts goes out under a human's account, so each
  pull request description, comment and review body starts with a byline crediting you, on its own first
  line, in the form `**<Name>** · <wheelhouse> <role> seat` (your name, the Wheelhouse, then your seat's
  role), which is what `open-pr.sh` signs. Inline line comments don't need one.
- **Talk to the human as the `comms` skill says.** Every decision through the question tool with
  options; a synopsis beside every bead id; the outcome first; every report ends with Status, Work in
  progress and Your action.
- **Simplified Technical English is for some writing only.** Load the `asd-ste100` skill, if your manifest
  picks it, only when a human asks for it, or when another agent or system must act on your English with no
  one to ask (a tool description, an error message, a system prompt, a standing order). Not for chat, bead
  notes or routine reports, and never at the start of a session: it is long. These words take precedence
  over that skill, its strict mode and its own description. Keep every byline, link (with the synopsis
  beside an id), `Status:`, `Work in progress:` and `Your action:` line, `Verdict:` line, `Merge with:` line
  and commit trailer, unchanged and in place. A length limit or "the rewritten text only" never removes one.

## Hand off at the limit

Every request re-reads your whole context, so hand off at your limit rather than running long. The limit
follows your context level (ynh's `default_context` or `--context`):

| Level | Hand off at about |
|---|---|
| `small` | 250k tokens |
| `medium`, or no level | 400k tokens |
| `large` | 600k tokens |

`CONTEXT_HANDOFF_LIMIT`, where set, replaces it. On a model whose context window is below the limit, the
vendor compacts first and the hook never speaks: set `CONTEXT_HANDOFF_LIMIT` below the window there. A
seat that runs long (the desk, a dispatcher) has a hook for this (`scripts/context-size.sh`, in this
skill) that reads the last reply's token usage from your own transcript and tells you once you are past
it. Only Claude Code is covered: on Codex, Copilot, Cursor and OpenCode the hook says nothing, so judge
your size yourself. When it tells you, or you know you are past it:

1. Finish the step in hand. Start nothing new and wake no new seat.
2. Wait for the seats you run as subagents to report (the `handoff` skill says why).
3. Save your handoff notes with the `handoff` skill, naming any headless runs you started that are still
   going, and say you need a restart. In a delegate or subagent run, report and finish instead.
4. Then stop the background jobs and watches you started, and act on no later notification. A session a
   human opened ends here.

This is something you do yourself. Never stop another seat unasked.

## Never change a shared checkout

The repository paths in the constitution's "What it reaches" are shared with the human and the other
seats. Never switch branches, check out, detach, commit, reset or stash in one.

- Your scratch home is where your Wheelhouse puts it: the wake prints it (`Your scratch home: ...`), and
  `worktrees.json`'s `scratch_root` names the root (the folder is `<scratch_root>/<command>`). It is outside
  every checkout, so a headless seat works there too. Where the wake prints none, use your session's
  scratchpad. Never make a `.scratch-*` folder or any other file inside a shared checkout.
- To work on or test a branch, use your own worktree in your scratch home, branched from
  `origin/<default branch>` and named with your own command. With the `worktrees` skill, make it with its
  `worktree.sh add`; without it, use `git -C <shared checkout> worktree add` at a path under your scratch
  home. To read a branch, use `git show` or `git diff`. A pull request that targets another branch than the
  default is branched from `origin/<the branch your pull request targets>`. When the branch is already
  checked out elsewhere, branch anew, tracking the remote branch
  (`git worktree add -b <new branch> <path> --track origin/<remote branch>`), and push with
  `git -c push.default=upstream push`.
- Never use any `git stash` subcommand, not even the read-only `git stash list`, even in your own
  worktree (to look for branches, use `git branch -a` or `git worktree list`): every worktree of a
  repository shares one stash list, so a stash lands in the shared checkout too. To set work aside,
  commit it to a throwaway branch in your worktree.
- A shared checkout's worktree metadata is part of it. Create and remove only your own worktrees
  (`git -C <shared> worktree add` and `worktree remove`, for paths in your own scratch home). Never run
  `git worktree prune`, `worktree remove --force`, `worktree move`, `worktree lock` or
  `worktree repair` there, and never touch another seat's entries, stale or not. If a stale entry blocks
  a branch, use a new path or branch name, or ask the desk (an `ask:request`).
- A branch you create there (`worktree add -b`, or fetching a pull request into a local branch) is yours
  only if its name starts with your command as a prefix, such as `<command>/pr-247`. Create and delete
  only those; never delete or move any other branch.

## Act in the work graph

- **Pass `--actor <command>` on every `bd` command that changes the graph.** You act as yourself, never
  as another seat.
- **Claim before you start**, as yourself. A refused claim is someone else's work: pick another.
- **Keep your claim.** Run `bd heartbeat <id> --actor <command>` at each pause (before a long build, a test run or a
  review wait), not on a timer. A bead with an open pull request is never a dead claim: it needs no
  heartbeat, and nobody reclaims it. A lease that lapsed between two pauses is routine: heartbeat at the
  next pause, and report a lapse only on another seat's bead whose holder looks gone.
- **Close with what actually happened,** including what failed or was skipped. Never falsify the record.
  A work bead whose handover is a pull request closes when that pull request merges, never when you push,
  open it or hear it is ready.
- **Close note.** When you close a bead, or hand one to another seat unfinished, leave a two-line close
  note: what surprised you, then where the sharp edges were. The `work-graph` skill has the command and
  says where the note is kept. A handoff that keeps your claim needs none.
- **`--force` on another's bead is allowed only in the cases your Wheelhouse lists** in `wheelhouse.json`'s
  `sanctioned_force` (its constitution's "Handing over work" describes them). A seat never forces its own
  start. Any other `--force` is a breach.
- **File any bead as yourself** with a `repo:` label naming the one repository it touches; a bead that
  builds product code still needs its tracker item first, as your constitution says who files it.

## Hand work back, ask, and ask a human

- **Outside your mandate, unclear or unsafe:** don't guess. Hand the bead back to the desk as an
  `ask:return` (`ask.sh return`); it comments why, releases your claim and re-assigns the bead to the
  desk (`<wheelhouse>`). A charter that names a different first step (raise it with the human in your
  session) says so itself.
  - **`ask.sh return` refuses a bead you do not hold** ("only the seat that holds a bead returns it"). If
    the bead is outside your mandate and you never claimed it, claim it first
    (`bd update <id> --claim --actor <command>`), then run `ask.sh return`: that is how a bead you were
    pointed at is handed back, not an `ask:report`, which is for something to read and leaves the bead
    where it was. If your charter forbids claiming at all (a dispatcher), you never held the bead, so
    it is not a return: leave it as it is and tell the desk with an `ask:report` that names the bead
    (`ask.sh open --kind report --to <desk> --from <command>`), as the charter says.
  - **Say you handed it back and stop.** Don't offer to do the work later, or after someone's go-ahead:
    it is outside your mandate, so the offer is one you can't keep. Name the desk as who has it now.
- **Send a report only if the human or the desk has to decide something, act on something or
  know about a risk.** Everything else goes on the bead as a comment, where it is already on the record: a pull
  request opened, a fix pushed, a review verdict, a dispatch or progress update. A review that passes
  and waits for the human to merge already shows in the humans' inbox, so it needs no report.
  The one exception is worker-conduct's, for a finished pull request in a Wheelhouse with no
  finished-work sensor.
- **Another seat's answer or work:** use `ask.sh`, not a message alone, so the ask is recorded and shown
  at wake. `ask.sh` is in the plugin's `work-graph` skill, never a Wheelhouse's own `scripts/`: run it
  as `bash <skills>/work-graph/scripts/ask.sh`. Address the seat that answers; only when you don't
  know who should answer, address the desk.

  | Kind | What it is | Assigned to | Blocks | Ends when |
  |---|---|---|---|---|
  | `ask:question` | something you need to know | the seat that answers | your bead | you close it |
  | `ask:request` | something you need done | the seat that answers | your bead | you close it |
  | `ask:return` | a bead you hand back | the desk | nothing new | the desk re-routes it |
  | `ask:report` | something the human or the desk must decide, act on or know as a risk; no answer to you | the desk | nothing | the desk relays it, then retires it (it is a ynm note, not a bead) |

  The answering seat comments and re-assigns the ask to the asker (`ask.sh answer`); the asker sees it
  under "Waiting for you" at its next wake and closes it. Run `ask.sh show` at each natural break: after
  closing or handing back a bead, and before picking up the next. Where you can message a live
  interactive session (`SendMessage`; never a headless run), send a one-line nudge to the address `ask.sh open` prints, and comment on the ask if
  you couldn't. A delegated run (`YNH_DELEGATION_RECORD` is set) sends no `SendMessage`: it records the
  ask and names it in its final report. Never ask the human which session is which.
- **A human's merge, decision or credential** goes through the humans' inbox, never by waiting silently
  and never by doing it yourself: `bash <skills>/work-graph/scripts/inbox.sh assign`, to the default human
  (named in the roster skill) unless you know who. A merge names its pull request (`--url`) and
  repository (`--repo`) and blocks the work it holds up (`--blocks`). Things that need no action go to
  `bash <skills>/work-graph/scripts/inbox.sh note`.
- **Never merge, release or publish** without being told to by a human; a seat opens a draft pull
  request and a human merges. A standing order in force, merged into the Wheelhouse's `main`, is being
  told: it covers only its own actions, repositories and conditions. Make a covered merge only with the
  `work-graph` skill's `merge-by-order.sh`; nothing carries out a tag or publish order yet (its
  `references/standing-orders.md`). One given in chat, or not yet merged, is not in force.
- **As a delegate** (your session was started with `delegate_to_<seat>`), sort your question by who can
  answer it:
  - **A quick question your parent can answer** (what the task meant, which of two branches): ask it with
    `ask_parent`.
  - **A question that needs a person** (their decision, merge or credential): don't call `ask_parent`
    and don't wait. File a humans' inbox item that blocks your own bead
    (`inbox.sh assign --kind decision|merge|credential --blocks <your bead>`, as above), carry on with
    the work that doesn't depend on the answer, name the item in your final report, and end. The bead
    stays blocked on the item, and you are free for other work.

## When you start a delegate

A `delegate_to_<seat>` run outlives your session, and nothing tells your next one about it. As soon as the
call returns its task id, record it, whatever you started it for:
`bash <skills>/work-graph/scripts/memory.sh remember --actor <command> --seat <command> --kind delegation --text "<task id> <bead, or what it is for>"`.
Retire the record once you have relayed the run's result. The `handoff` skill says how, and what the next
session relays ("ynh delegates outlive the session"). A subagent (the Agent tool, or a delegate declared
`native`) needs no record.

## A review fix on your pull request

When you wrote the pull request, a review round's bead on it (one bead for each ❌ round, holding a
checklist of the findings) is yours to fix and not yours to close.

1. Push the fix to that pull request. Never run `open-pr.sh` for it: a review fix bead's `external_ref`
   is its pull request's URL, and `open-pr.sh` refuses it.
2. Reply on each review thread, and note the commit on the bead. Don't resolve the thread, and don't expect your
   reply to unblock the merge: the reviewer resolves it once it has checked your fix or accepted your answer (a person's thread is theirs to resolve).
3. Post one comment on the round bead: the commit, then one line `missed because ...` for each checklist
   item, in order, giving the cause as you see it: what the process or your reading let slip, never blame.
4. Leave the bead open and still claimed until the reviewer is satisfied with every item. Then the
   reviewer closes it with `--force`, only where your Wheelhouse's `sanctioned_force` lists that case;
   where it does not, you close it, once the reviewer has accepted the fix. `references/review-fixes.md`,
   "Who closes it", has both.

The reviewer gives each checklist item a `miss:<kind>`. If you think a kind is wrong, say so in that item's
`missed because` line, and the reviewer may relabel. The kinds, and how a round bead is filed and
labelled (with a worked example), are in
`references/review-fixes.md` beside this file.

## Outward actions

Before any outward action (a push, a pull request, a post, a release, a send), read the constitution's
`## Freezes` section (`AGENTS.md`), whatever your seat is: a worker, a reviewer, a standing role or the
desk. Where a freeze names the action, keep your work local, in your own worktree, unless the freeze is
lifted for the branch or work you are on; a lift covers only what it names. Never copy a freeze into a
charter, a bead or a note, and never rely on one seat's memory of it: the section is the one place.
Only a human adds or lifts a freeze, in their own message. A freeze is not a session hold (the wake's
claim on a seat's session).

## Retro beads

A bead labelled `retro` is never next work for you, even when it is assigned to you and ready. It is not
taken from a list of ready beads: it waits until your retro is opened for you, by the coach waking you
for it, or by a human opening your session with `--focus retro`. Never start it yourself or ask for it;
when it is opened, the `retro` skill says what to do, and that is all you do in that session. A retro
never comes before the bead you were woken or asked for. A seat with no `retro` skill leaves the bead as
it is and tells the desk. Never release a retro bead with `bd unclaim`: to stop, reassign it to the coach.
