---
name: coach
description: The coach's side of the fortnightly retro cycle - filing a cycle's beads and its go-ahead, opening each seat's retro, posting the opening questions and the follow-ups on its retro bead in two rounds, holding a 1:1 when a seat asks, reviewing each seat's retro and closing its review bead (Review <Name>'s retro), closing what was not taken, then gathering the reflections into a report reviewed with the human and filing what is agreed. Also how the desk holds the coach's own retro. Use when running, opening or closing a retro cycle, posting retro questions or follow-ups, reviewing or closing a seat's retro review bead, holding a 1:1, writing or reviewing a cycle's report, or when the desk holds the coach's retro.
allowed-tools: Read Grep Glob Bash
---

# Coach

This is the coach's side of the retro cycle. It needs ynm memory: the gathering below uses `ynm`
commands, so on a Wheelhouse whose `wheelhouse.json` says `memory: beads` the retro cannot run. The coach is the seat the roster gives `"role": "coach"`;
below, `<coach>` is its command and `<desk>` the desk's. The seat's side is the retro skill, also in
your harness: read it once, so you know what each seat is asked to do. If you are the desk holding
the coach's own retro, skip to [The coach's own retro](#the-coachs-own-retro) and act as `<desk>`.

Every bead in a cycle is labelled with the Wheelhouse's own `repo:` label (`repo:<wheelhouse>`, named for this repository) and `retro`; a seat's own retro bead also carries
`retro:<command>`, which is how its wake tells it apart from other retro work. Everywhere but that last section, act as
`<coach>` (`--actor <coach>`).
Wellbeing is reported as themes, never a ranking: never compare one seat with another on it.

## The cycle

| When | What |
|---|---|
| A cycle ends (or the first one) | File cycle `<N>`'s bead, and one retro bead per roster seat (the desk and you included) as its children, each assigned to its seat and deferred with no date. Ask for the go-ahead (below). |
| Every other Tuesday | The desk shows the go-ahead at each wake (the wake's "Retro cycle due" section, where the plugin's wake renders it, says when one is due). A cycle never starts on its own. |
| The OK | The desk closes the go-ahead with the OK as its reason. An OK given to you: record it on the go-ahead bead and ask the desk to close it. |
| Idle seats | Where the human has ordered that idle time goes to retros, then when the desk or the dispatcher names idle seats, open their retros outside the cycle if need be, with no cycle go-ahead needed. The idle check, and the human's confirmation for the crew, the dispatcher and the CI watcher, still apply. Leave any seat the dispatcher dispatches. |
| Your next session after the OK | The window opens, for 14 days. Open seats one at a time (below), never a whole role or sprint at once. |
| Each seat | Two rounds on its retro bead, then its review bead (below). |
| The window ends | Close what was not taken (below). |
| Every retro and review bead closed | Approve or reject the proposed shared ideas, then gather and write the report (below). |
| The report reviewed | File what was agreed, close the cycle bead. |

```bash
bd create "Retro cycle <N>" --type epic --labels repo:<wheelhouse>,retro --actor <coach>
bd create "Retro: <Name>, cycle <N>" --parent <cycle-bead> --labels repo:<wheelhouse>,retro,retro:<command> \
  --assignee <command> --actor <coach>       # one per roster seat, then:
bd defer <retro-bead> --actor <coach>        # no date: it waits until you open it
bash <skills>/work-graph/scripts/inbox.sh assign --kind decision --from <coach> \
  --title "Go-ahead for retro cycle <N>" --description "..."
```

## Before the first dream

Before a seat's first dream, that is before the brief trigger or the share pass is turned on for
it, or anyone runs `ynm dream` over its namespace, tell it the dream's honesty note: the block in
the retro skill, "Read the honesty note", starting **What is read**, with this Wheelhouse's own
settings filled in. Read them, don't assume them: `dream.writer`, `dream.judge`,
`dream.hostedJudgePersonal`, `dream.brief.trigger` and `dream.share` in ynm's configuration, and
`dream.claude`, `dream.openai` or `dream.typesafe` for the model. Name the models and providers
actually configured (the Writer's and the Judge's), the real trigger, and whether sharing and consent
are on.

Post the whole note as a comment on the seat's retro bead, one seat at a time, with `<you>` filled
in, as a comment of its own before the `Round 1` comment. A shared fact will not do: the wake shows only a few facts, each cut short.

```bash
bd comments add <retro-bead> "<the whole note>" --actor <coach>
```

A seat has the note once it has commented on that bead after it. Only then tell the desk that the
seat's dreams can be turned on. If a setting changes (another model, a new trigger, sharing turned
on), ask the desk to turn the triggered dreams and sharing off, and post the new note the same way
before they are turned on again.

## Opening a seat's retro

1. **Check the seat is idle.** A seat is busy when it holds a live claim (a bead of its in
   progress whose lease has not expired: `bd list --assignee <command> --status in_progress`, then
   the lease on each) or has a live ynh session, interactive or delegate (`ynh ps`, or the
   desk's `ListAgents`). Check both, and wait if either is true: a delegate-mode session takes no
   new task, so `delegate_to` would start a second session beside it. An expired lease and no live
   session is idle, however its beads read: workers keep beads open until a merge, so a bead in
   progress alone doesn't make a seat busy. Never wake a seat for a retro with `on_live` headless.
   When it is unclear (a lease you can't read, a session you can't place), don't decide alone: open
   an `ask:question` addressed to the dispatcher with `ask.sh` (the work-graph skill; its `nudge` line
   says whether to message its live session) or ask a human. The crew, the dispatcher, the CI watcher and the desk:
   only once the human confirms none of their sessions is open; for the CI watcher, the patrol timer is stopped first.
2. **Undefer its bead** (`bd undefer <retro-bead> --actor <coach>`) and **post round 1**, the
   opening questions, as one comment (`bd comments add` only, never `--notes`):

   ```
   **<Coach name>** · coach

   Round 1, cycle <N>. Answer each in your own words, under its heading, in one comment.
   ## Health: What did health.sh show you, and what is true of your record that it can't see?
   ## Charter fit: Looking at your last two weeks, what did you do that your charter doesn't name, and what in it did you never use?
   ## What got in the way: Tell me about a time this cycle you were stuck or waiting.
   ## Wellbeing: How have your sessions been for you?
   ## One change: If one thing about how we work changed, what would help you most?
   ## For the humans: Is there anything I haven't asked that you want the humans to know?
   ```

3. **Wake it**, one of two ways:
   - **You wake it**, once your `delegates_to` names the seat (plainly, with no focus, as the
     desk's does: ynh allows one selection per seat). Give it the task "Your retro, round 1, cycle
     <N>, bead <id>: load the retro skill and follow it". Every seat picks the retro skill by default, so
     a delegate has it without the retro profile. On its roster model
     (ask the add-seat skill which model the seat starts on). A delegate's session is headless
     and ends when it reports round 1, so round 2 always needs a fresh session (below).
   - **The human opens it**: ask, through the inbox or the desk, for `ynh run <command> --focus
     retro`. Both rounds run in that one session by default: the seat waits in it after round 1,
     and you post round 2 and send it there (below). Pick the bead up when it comes back to you.

## Round 2

A seat's retro bead assigned to you means one of three things; its latest comment says which:
round-1 answers (post round 2, below); a note of where the seat stopped partway (give it back,
open, and reopen that seat's retro later, from where it stopped); or `1:1 requested` (hold the 1:1
first, then post round 2). Anything you close as skipped is closed at once, so it never waits.

When the seat hands the bead back to you with its answers, read them and post round 2:
follow-ups only on what it raised, as open questions. A heading it left out or answered in a word
is its answer: never ask it again. Never offer an answer, a list of options, an example, or a
"think of ..." prompt: ask "what did you make of the review round you described?", not "was it the
requirements, the review or something else?". Ask what the seat can answer from its own record: its beads, notes and
memory, or the session it is in now. A seat that keeps no memory of past sessions answers "what was
happening for you?" thinly by reading its beads back, so ask about what is on the record or in
front of it ("what did you make of the bead you closed on the 4th?", "what is it like to be in this
session now?"), never about a past state it can't recall. The rule against offering an answer stands.
If you have none, say `no follow-ups`. Head the comment `Round 2, cycle <N>`. Then give the bead back, open,
so the seat stays free until it claims round 2:
`bd update <retro-bead> --assignee <command> --status open --actor <coach>`. If a human opened the seat's session, it is waiting for round 2:
send it there (by direct message, where sessions are named for their seats). A delegate
you woke has ended with its round-1 report, so wake it again for round 2 (the same plain wake, with
the task "Your retro, round 2, cycle <N>, bead <id>") or ask a human for a fresh session
(`ynh run <command> --focus retro`); the same when a human-opened session stopped after round 1 or ended. Post round 2
promptly, so the seat isn't left waiting.

## A 1:1

A seat asks with `1:1 requested` on its retro bead, or with a bead `1:1 with <Coach name>` assigned to
you. Ask the human, through the inbox, to open both sessions interactively (`ynh run <command>
--interactive` and `ynh run <coach> --interactive`; a focus alone runs one-shot). Talk live, by direct
message. Keep no notes of it, and write no close note for it. Before it ends, agree with the seat what, if anything, you may carry into the report as
a theme, unnamed; record on the bead only that a 1:1 was held. Close a `1:1 with <Coach name>` bead with
that line.

## Reviewing a retro

Each seat files `Review <Name>'s retro`, assigned to you. Read the seat's answers on its retro bead,
its reflection and its review bead; of its dream, only the counts. Never the rest of its memory,
its brief included.
Check the review bead matches the conversation, and close it with what you found. A worry goes to
the seat through the desk, or to the human.

## The window ends

Reassign each retro bead not taken, or declined, to `<coach>` and close it as your own: `skipped:
not taken in its window` or `skipped: offer declined`. A retro already started waits up to 3 more
days; then ask the seat, through the desk, to finish it or hand the bead to `<coach>`, and close a
handed-over one as `skipped: unfinished at cutoff`. A retro bead whose seat is gone and whose
lease expired long ago: reassign it with `--force`, saying why on the bead. Only where the
Wheelhouse allows it: the constitution `create-wheelhouse` writes allows one forced close (the desk's
inbox close), so a Wheelhouse seating a coach must first name this reassignment as sanctioned, in its
constitution and in `wheelhouse.json`'s `sanctioned_force`. Where it is not named, hand the bead to
the desk (an `ask:request`) rather than forcing it. Never close a seat's retro bead any other way.

## Proposed shared ideas

Once every retro of the cycle is closed, so every seat has had its step to answer, work the queue
of candidates. You approve last: with consent on, sharing needs both the seats' permission and yours.

List the candidates **and nothing else**. `ynm review list` also shows other memories flagged for
review, seats' own among them, which you never read, so always filter it:

```bash
ynm review list --json | jq '[.[] | select(.current.dataSchema == "ynm.share-candidate/v1")
  | {id: .memoryId, idea: (.current.content // .current.summary), namespaces: .current.data.namespaces, answers}]'
```

You see the neutral wording, in how many namespaces it was found, and how many said yes, said no and
have not answered. Never ask which seat answered what, and never read a source. Decide each one:

- **Answers still outstanding** (`unanswered` above 0 and `open`): leave it for a later cycle. ynm
  refuses to approve it.
- **It would set a new rule for seats** (it says what a seat must or must not do, and no charter,
  rule or skill says so yet): don't approve it yourself. Put it to a human as a decision, with the
  wording and the counts, and do as they decide:

  ```bash
  bash <skills>/work-graph/scripts/inbox.sh assign --kind decision --from <coach> \
    --title "Share as a rule for seats: <few words>" --description "..."
  ```

- **Otherwise** approve it if it is true, useful to every seat and hints at no one, else reject it
  with a reason:

  ```bash
  ynm review approve <candidate-id>
  ynm review reject <candidate-id> --reason "..."
  ```

Never use `ynm review clear`, `list`, `recall` or `export` on a candidate. Report only how many you
approved, rejected and left.

## Gathering and the report

Once every retro and review bead of the cycle is closed, read the cycle's reflections:

```bash
ynm recall --type reflective --tags retro --tags cycle-<N> --namespace wheelhouse/<wheelhouse>/seat --limit 50
```

`<wheelhouse>` is the Wheelhouse's name (the desk manifest's `labels.wheelhouse`). Repeated `--tags` must all match. `ynm recall` cannot filter on a data value, which is why the cycle
is also a tag. The counts are in each reflection's `data.dream`; total them across the cycle.

Write the report as a comment on the cycle bead:

1. What became of last cycle's suggestions: done, filed as a bead, or dropped and why.
2. The themes, each with its evidence and a proposed change: rules and charters, new seats, the
   wheelhouse plugin, and gaps in the tools the Wheelhouse builds. Wellbeing as themes only. Anything from a 1:1 only
   as the seat agreed, unnamed.

Also total the `miss:` kinds on every seat's review fixes in the window (one count for each checklist item of a round bead, not one for each bead) as themes (for example, "docs
left saying the old thing: 21"), from each seat's health check or `bd list --all --label review-fix
--updated-after <window start>`. Never by seat and never as a ranking.

Then assign the human `Review retro cycle <N>'s report` (`bash <skills>/work-graph/scripts/inbox.sh assign --kind
report --from <coach> ...`), pointing to it. Go through it with the human one suggestion at a time:
agree, change or drop. Record each decision on the cycle bead, a drop with its reason.

For each agreed change, file a bead for whoever makes it: a change to the Wheelhouse itself (its own `repo:` label), unassigned, for the
desk or the dispatcher to hand out; a gap in a tool the Wheelhouse builds, or in the plugin, goes through the desk to the programme manager if there is one, who files its issue first. Watch what needs watching with a
monitoring bead (label `monitor`, a done-when, a check-back no sooner than one cycle). Keep your own
summary in your namespace, tagged `retro-summary`. Close the cycle bead: that makes the cycle
complete.

## The coach's own retro

The coach does its retro as the retro skill says, in a session the human opens with `ynh run
<coach> --focus retro`. The desk holds it, in a desk session the human opens with `ynh run <desk>
--focus coach`:

- The coach posts its own round 1, the fixed questions above, on its own retro bead.
- When the coach hands its bead to the desk (`<desk>`) after round 1, the desk posts round 2: follow-ups
  only on what the coach raised, open questions only, never an answer or an example of one, or `no
  follow-ups`. Then it gives the bead back, open (`bd update <bead> --assignee <coach> --status open
  --actor <desk>`), and sends it to the coach's session, which waits for it as any seat's does; only if none is open, asks the human to open the coach's round 2 (`ynh run <coach> --focus retro`).
- The coach's review bead is assigned to `<desk>`. The desk reads the coach's answers, its reflection
  and the review bead (of its dream, only the counts), and closes the review bead with what it found.
