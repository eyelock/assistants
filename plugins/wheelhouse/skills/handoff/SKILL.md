---
name: handoff
description: End a Wheelhouse seat's session by handing off instead of stopping - reach a clean stopping point, write your own notes for your next session in the Wheelhouse's memory, and ask to be restarted; and, when a seat wakes, pick up from its own handoff notes. Use when told "take a beat, then hand off", "take a break", "hand off", "wrap up for now", "we're done for today", or asked to /exit, quit or stop mid-work.
---

# Handoff

A seat doesn't just stop. Stopping (`/exit`, closing the window) or compaction loses what you know,
or replaces it with someone else's summary. A handoff keeps it: **you** write the notes your next
session wakes up with, while you are still sharp.

You are your seat's command name, which your charter gives. If you don't know it, ask.

## Where the scripts are

The plugin's scripts are not copied into the Wheelhouse: they run where ynh installed them, in the `scripts/` folder
of the skill that owns each. `<skills>` below is the folder that holds the skill folders, the parent of this
skill's base directory (the wake skill says more). Run them from the Wheelhouse's root.

## Handing off

1. **Reach a clean stopping point.** Finish the small step in hand, or park it: leave no file
   half-edited without saying so, and no command half-run. Don't start anything new. If the work
   is uncommitted, say where it is (repository, branch, files); commit it only if that is your
   seat's normal practice.
2. **Keep your claims.** The beads you have claimed stay claimed by you. Your next session carries
   on with them. Don't close or release a bead just because you are handing off.
3. **Park held work in the work graph, not in your notes.** A handoff lists only what you can act on
   next. Work that is held (a pull request waiting on a design, a decision or another merge) is not a
   next step: copying it forward means every wake re-reads it, and "to be safe" the note grows until the
   next session starts by sorting it again. Record what it waits on instead, as a blocked bead:

   ```bash
   # the held bead is blocked by the bead it waits on (a design, a decision, the other pull request's bead)
   bd dep add <held-id> --blocked-by <waits-on-id> --actor <name>
   ```

   A blocked bead drops out of `bd ready` and comes back by itself when what it waits on closes, so
   nobody has to remember it. If what it waits on has no bead yet, make one first (`bd create`, or a
   question for a human through the `work-graph` skill's inbox), then block on it. A held bead that is
   waiting on its open pull request keeps that pull request's `PR: <url>` note; nothing else of it goes
   into your notes. Add a line to the handoff only to **point to it by id**, such as "Held: <held-id>,
   blocked by <waits-on-id>", never its state, history or next step: that lives on the bead.
4. **Write your own notes** as a handoff memory ("what happened, when"):

   ```bash
   bash <skills>/work-graph/scripts/memory.sh remember --actor <name> --seat <name> --kind handoff --text "<notes>"
   ```

   Not a scratch note that dies with the session: handoff notes are for the next session. They
   are kept in your own namespace in the Wheelhouse's memory. Handoff notes, like your identity, Kudos
   and close notes, are shared with the team: write nothing in them you would not want a teammate to
   read. With ynm memory, what you are told to remember is personal unless it is shared on purpose.

   Keep them to 1,900 characters. `memory.sh` refuses a longer handoff the first time, saying how many
   characters to cut. Cut and send it again: the next one is saved whatever its length, so you never end
   without notes. A long note may not be shown whole when you wake: the full wake shows its start, and with
   `wake: brief` ynm's session-start block, not the wake, shows your notes and may shorten one or leave it
   out. `memory.sh recall --seat <name> --kind handoff --limit 1` reads it in full.

   The notes are for you, tomorrow, and are short and concrete, and hold only what you can act on next:

   - **Done:** what is finished this session, with bead ids.
   - **In progress:** the bead you are on, where the work is (repository, branch, files), and the
     exact next step.
   - **Held:** only ids, one line each, of beads parked in step 3 ("<id>, blocked by <id>"). No state, no
     history, no "to be safe" copy of what they say.
   - **Watch out for:** anything you would warn yourself about: a flaky test, a decision still
     open, something the human said. Not an item you can't act on: that is a blocked bead.
   - **Open questions** for the human, if any.

   A handoff that keeps your claims is not a reason for a close note: the `work-graph` skill's
   Closing step has you write that, two lines, when a bead closes or when you give one to another
   seat unfinished. If you closed a bead this session, make sure its close note is written too.

5. **Your session hold goes with the session.** You hold your seat's session hold (a local file) from your wake (the wake
   skill's "One live session per seat"), and the session-end hook releases it (`wake.sh --end`) once
   you stop, so the next session of you is not refused. If you handed off and no hook will run (a seat run by hand
   with no hook), release it yourself: `bash <skills>/wake/scripts/wake.sh --seat <command> --end`. A crash leaves it held,
   and the next start is refused until a human, or the desk after checking, forces it. Never force your own seat.

6. **Ask to be restarted.** Say the notes are saved, and stop working. For example: "My handoff
   notes are saved in my memory. Restart me when you're ready and I'll pick up from
   them." Then do nothing more in this session.

## ynh delegates outlive the session

A seat woken with `delegate_to_<seat>` (a ynh `a2a` delegate) is a session of its own, not a subagent: it keeps
running when the session that woke it hands off, exits or restarts. You may hand off while one runs. (A delegate
declared `native` is a subagent, and so is a seat woken with the Agent tool: see the next section.)

- **Record each one when you start it,** not at handoff, so a session that ends with no handoff leaves it too:
  `bash <skills>/work-graph/scripts/memory.sh remember --actor <name> --seat <name> --kind delegation --text "<task id> <bead>"`.
- **Retire the record once you have relayed the run's result,** with the `id` that the recall below gives:
  `bash <skills>/work-graph/scripts/memory.sh forget --id <id> --reason relayed`.
- **The next session must ask.** Nothing tells it. `delegate_list` returns every delegation ever started by this
  seat from this folder, the relayed ones included, so relay only these:
  - each one still recorded (`memory.sh recall --seat <name> --kind delegation --limit 200`): check it with
    `delegate_status`, read a finished run with `delegate_result`, and leave the record of one still going;
  - each one `delegate_list` shows as `input-required`, recorded or not: answer it with `delegate_reply`.
  Any other finished delegation in the list is old news: don't relay it. ynh keys delegations by the parent
  harness and its working folder, so only a session of the same seat started in the same folder finds them.
- **`ynh ps` shows such a run as `orphaned`** once the session that woke it has ended, even while it works.
  `ynh reap` stops every orphaned session, so don't run it while delegates you want are going, and say so to a
  human who is about to.
- **Not verified:** a parent session killed outright, and delegations started with the `a2a` CLI.

## When seats are running as subagents

A seat woken as a subagent (the Agent tool, as the desk does for the dispatcher or a worker, or a dispatcher in a
session of its own does for its workers) lives only as long as the session that woke it. If that
session hands off, exits or restarts while the seat runs, the seat dies with it: its work is cut
off and nobody is left to restart it.

- **The seat that woke them (the desk, or a dispatcher in a session of its own):** don't hand off
  or exit while a seat you woke as a subagent is still running. Wait for its report first, or ask
  the human to let it finish. If the human insists, say plainly which seats would be lost.
- **A subagent seat:** you don't hand off and you don't ask to be restarted, because there is no
  session of your own to restart. You end by running `bash <skills>/wake/scripts/wake.sh --seat <command> --end` (for a native Agent-tool subagent it releases the session hold you took at your
  wake and syncs; a ynh delegate run took no hold, so its `--end` reports `session: headless` and only syncs), then returning your report to the seat that woke you (with a close note, if a bead closed). Anything the next run needs goes in the
  report or on the bead.

A seat in a session of its own (started by the human, with `ynh run`) hands off as above.

## When asked to /exit or stop mid-work

First look: `git status` in the repository you are working in, and the bead you have claimed.
If something would be lost, such as uncommitted work, a half-done step or notes not yet written,
say so in one line and offer to hand off first: "I've an unsaved edit to `release.sh`. Can I hand
off first? It takes a moment." Do this even when told to "just exit": one line saying what
would be lost, and the offer. If the human then says to stop anyway, stop. A handoff is a
request you make, never something you insist on.

If nothing would be lost, stop as asked.

## Waking up

At the start of a seat's session, before anything else:

1. Look for your notes:
   `bash <skills>/work-graph/scripts/memory.sh recall --seat <name> --kind handoff --limit 1`. It prints a JSON
   array; the newest note is first, with its text in `text` and its id in `id`.
2. If there are none, do step 3, then start as usual (for example, with "what's next" from the work graph).
3. If your harness has delegate tools, whether or not there are notes, relay the delegations still recorded
   and answer those waiting on you ([above](#ynh-delegates-outlive-the-session) says which).
4. If there are notes, read them, then check they still hold: `bd show <id> --json` for the bead in
   progress (still claimed by you, still open), and the repository state they describe. A bead the notes
   list as held is not re-read: it is blocked, and `bd ready` shows it again when what it waits on closes.
5. Carry on from **the exact next step**. Don't redo what the notes say is done. When you report
   back, open with the pick-up, in this shape: "Picking up from my notes: <what they say is done>.
   Next: <the step I took>." Then the rest.
6. Once you have picked up, retire the notes so they aren't read twice:
   `bash <skills>/work-graph/scripts/memory.sh forget --id <id> --reason "picked up"`.

If the notes and the world disagree, such as a bead now closed or claimed by someone else, trust
the world, say what changed and ask the desk before going on.
