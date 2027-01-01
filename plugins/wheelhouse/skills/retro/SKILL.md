---
name: retro
description: Your retro in the fortnightly cycle the coach runs - two rounds on your retro bead. Round 1, run the scripted health check and answer the coach's questions on the bead, then hand the bead to the coach. Round 2, answer the coach's follow-ups, write one reflection under fixed headings, tidy your own memory (the dream), record its counts, close your own retro bead and file its review bead. Also how to ask the coach for a 1:1. Use when you are woken with your retro focus, when you hold a bead labelled retro, when asked to do your health check-in or dream phase, or when asked how a retro, a reflection or the dream phase works.
allowed-tools: Read Grep Glob Bash
---

# Retro

Each retro cycle lasts a fortnight. The coach (the seat the roster gives `"role": "coach"`; below, `<coach>` is its command and `<desk>` the desk's) files every seat one retro bead,
labelled `retro`, and opens them one at a time across the two weeks, so no role or sprint is away
at once. Your retro is a written conversation with the coach on your retro bead, in two rounds,
both by default in your one session. This skill is the same for every seat; if your seat is the desk, a
seat that watches (patrol), or a worker, also read `references/desk.md`, `references/watcher.md`
or `references/worker.md`.

## Before you start

- The retro needs ynm memory: round 2 and `scripts/health.sh` use `ynm` commands, and `health.sh`
  refuses (exit 3) on a Wheelhouse whose `wheelhouse.json` says `memory: beads`. Tell the desk and stop.
- The dream's brief and shared-idea steps need a ynm that has `ynm brief` and `ynm consent`. If yours
  does not, skip them, say so on your retro bead, and do the rest.

- A retro never comes before the bead you were woken or asked for. Finish that bead's step first.
- Your retro is opened for you: the coach wakes you for it, or a human opens your session with
  `--focus retro`. Never start one yourself.
- In a retro session, do only the round your bead shows, then report back. What happens next depends
  on how you were opened. In a session a human opened (`--focus retro`), you do not end the session:
  you wait in it for round 2 (below). As a delegate the coach woke, your session is headless and
  ends when you report back, so round 1's report is its end and round 2 runs in a fresh session.
- Your retro bead is the one labelled `retro:<you>`:
  `bd list --label retro:<you> --status open,in_progress`. Other beads labelled `retro` (a review
  bead, a seat's bead handed to you) are not your retro. Claim it as yourself before
  round 1 (`bd update <bead-id> --claim --actor <you>`).
- Never release it with `bd unclaim`. If you must stop partway, note where you stopped
  (`bd comments add <bead-id> "..." --actor <you>`) and reassign it to the coach
  (`bd update <bead-id> --assignee <coach> --status open --actor <you>`).

**Which round you are on.** The coach heads each comment it posts on your bead `Round 1` (the
opening questions) or `Round 2` (the follow-ups). Do the round of the coach's latest comment. A
`Round 2` comment that says `no follow-ups` still means round 2. The dream's honesty note (below)
is not a round.

## Your open beads

Do this in round 1, before you hand your bead to the coach; a quiet cycle does it too. A bead that
stays open after it stopped mattering fills every wake and misleads whoever picks work.

List what you hold and what waits for you: `bd list --status open,in_progress,blocked --assignee
<you> --limit 0`. For each one but your retro bead, check it against the record (its comments, its
pull request, the code) and do one of these:

- **Still relevant and you are working on it:** leave it, with a comment saying where it stands if
  the last one no longer does.
- **Done** (merged, or delivered another way): close it with what actually happened.
- **No longer relevant** (superseded, or the problem is gone): close it, saying why and naming what
  replaced it. If you aren't sure, hand it back instead.
- **Still relevant but you won't get to it:** hand it back to the desk (`ask.sh return`, as
  seat-conduct says), so it is not left claimed.

Say in your round 1 answer how many you kept, closed and handed back.

## Read the honesty note

Read this first, and believe it:

> Everything you write on your retro bead can be read by every seat and by the humans: the work
> graph is shared. Write there only what you are content for them to read. What you keep in your
> own memory, your reflection included, stays yours. The coach reads three things of yours: your
> answers on the bead, your reflection, and of your dream only its counts. Never the rest of your
> memory. What you say reaches the humans' report only as themes, never compared
> with another seat. Nothing here is a test or a trick. Every suggestion you make gets an answer on
> what became of it.

And before your first dream the coach posts this on your retro bead, about the dreams ynm runs over
your memory, with the Wheelhouse's own settings filled in (the coach skill, "Before the first
dream"). Read it there in full (`bd comments <bead-id>`):

> **What is read:** your brief is made from the shared (distributed) memories in your namespace that
> no brief has read, of every type, with the brief as it stands and the sources of its items. A seat's
> identity, handoff notes, Kudos and close notes are shared memories. While your namespace holds any
> shared memory, your personal memories are not put in the brief. A full `ynm dream` also runs other
> passes, which read your memories, personal ones included. Where idea sharing is on, memories of
> several namespaces in one store are also compared to find ideas they share.
> **By which models and providers:** ynm's configured Writer drafts: by default the `claude` CLI, so
> Claude, from Anthropic. The configured Judge (`dream.judge`) checks: by default TypeSafe, a hosted
> service, when its key is set, and otherwise the Writer. Shared memories, your brief's draft and
> sources among them, go to a hosted Judge; personal memories do not, unless
> `dream.hostedJudgePersonal` is set.
> **When:** when `ynm dream` is run, and, for namespaces the trigger lists, by itself after a number
> of new memories or days (20 and 14 by default).
> **Where the brief is kept, and who can read it:** your brief is one memory, `brief:wheelhouse/<wheelhouse>/seat/<you>`,
> itself shared, in the store its sources are in (one for each such store). Whoever can read that
> store, or the remote it syncs to, can read it. You list it with each item's sources, and remove or
> rewrite any item.
> **Sharing:** an idea common to several seats may be proposed as shared, in neutral words, without
> naming anyone. Where consent is on, you are asked when your memories led to it; you may say no, and
> no seat or coach is told which seat did. No answer is not a yes.
> **Other seats:** apart from your reflection and your dream's counts, which the coach reads, no
> other seat and no coach reads your memory or your brief. This is a rule the seats keep, not a lock.

## Round 1: health and the opening questions

1. **Health check.** Run the scripted half in your own session. The script is `scripts/health.sh`
   in this skill's folder, next to this file:

   ```bash
   bash <this skill's folder>/scripts/health.sh --seat <you> --dir <Wheelhouse root> --format text
   ```

   It checks that your record is true (claims, handoff, close notes) and that your tools work,
   then lists your beads from the last two weeks, assigned to you or created by you. Fix what is
   yours to fix, and note what is not. bd records no closer, so the script cannot prove which beads
   you closed and never warns about a missing close note: it counts the beads of yours with a close
   note and lists the rest on a `closer-unknown` line, a pass. Its **record sensors** line (counts
   such as `stale-claims` or `scope-after-open`, from `.wheelhouse/record-sensors.json`) is the
   Wheelhouse's, not yours: every seat sees the same counts. Note them in your retro rather than
   fixing or explaining them. For each bead on the `closer-unknown` line:

   - If you closed it, write the close note now, as the work-graph skill says (subject the bead
     id, tag `close-note`, two lines).
   - If you rebuild a note from the record for a bead you did close, begin it with
     `Reconstructed:`.
   - If neither the work graph nor you can say who closed it, write no note. A reconstructed note
     for work you cannot remember is an untrue record. Say `closer unknown, no note written` in
     your Health answer.

   The `closer-unknown` line is a prompt for you to read, not a finding against you: nothing on it
   is counted as missing. If you did close one, write its note.

   It also has a **Review fixes** section: your review-fix beads in the window, grouped by the
   `miss:<kind>` the reviewer gave each finding (one count for each checklist item of a round bead) (the kinds are in the Wheelhouse's own conduct skill,
   if it keeps a `references/review-fixes.md` there), each with the
   `missed because` line you wrote, and those with no label apart. It is a list, not a check, and it
   never changes the verdict. Read it before you answer: it is the evidence for what keeps coming back.

   The bead list is a start for the charter-fit question, not the whole record. Work that left no
   bead of yours (a review, a design, a comment on another's bead) is not in it: if your work is
   mostly comments, add what you did from your own comments.

2. **Answer the coach's opening questions** in one comment on the bead, in your own words, under
   these headings, in this order:

   ```
   ## Health
   ## Charter fit
   ## What got in the way
   ## Wellbeing
   ## One change
   ## For the humans
   ```

   `For the humans` only if you have something for them. Under One change put one change, which
   may be a suggestion for a charter, rule, skill or script: you never edit those yourself.

3. **Hand the bead to the coach**, so it can read while you report (whether you are free for other work depends on how you were opened, below):
   `bd update <bead-id> --assignee <coach> --status open --actor <you>` (the coach hands its own to
   `<desk>`, the desk, which holds the coach's retro). Open, so the coach can take it. Then report back.
   - **In a session a human opened**, wait in it for round 2: the coach posts it promptly and sends
     it to your open session, so don't end the session, and do no other work meanwhile. End it only
     if you must stop: then note where you stopped on the bead and leave it with the coach as above,
     and round 2 will need a fresh session.
   - **As a delegate the coach woke**, your session is headless and ends when you report back; a
     delegate takes no new task, so you cannot wait. The bead is with the coach and you are free;
     round 2 will come in a fresh session.

## Round 2: follow-ups, reflection and the dream

The coach assigns the bead back to you, open, with its `Round 2` comment, and tells your waiting
session (a session a human opened; after a delegate, or if you stopped after round 1, a fresh
session is opened for it). Claim it again
(`bd update <bead-id> --claim --actor <you>`) before you start.

1. **Answer the follow-ups** in one comment on the bead (or say there were none).

2. **Write one reflection, straight away**, while the conversation is fresh: your own account of
   the cycle, under the same six headings, with no others. It may say more than the bead did: it
   is your memory. Write the text to a file, then record it. The cycle number `<N>` is in the
   bead. In these commands `<wheelhouse>` is your Wheelhouse's name:
   `bash <skills>/work-graph/scripts/memory.sh namespace --seat <you>` prints your namespace whole.

   ```bash
   ynm remember --type reflective --namespace wheelhouse/<wheelhouse>/seat/<you> --subject seat:<you> \
     --tags retro --tags cycle-<N> --data '{"cycle":<N>}' --content "$(cat <file>)"
   ```

   Note the printed memory id, and check it is not empty or null before the next steps (read ids
   from the text output, or check).

3. **Dream, alone.** Tidy your own `wheelhouse/<wheelhouse>/seat/<you>` memory, and nobody else's.

   **Check your brief first.** List it with each item's sources:

   ```bash
   ynm brief list wheelhouse/<wheelhouse>/seat/<you> --json
   ```

   Check every item against the sources printed with it, not against what you remember: does each
   claim, name and date stand in them, and is it still true? Correct what does not, with the reason:

   ```bash
   ynm brief rewrite wheelhouse/<wheelhouse>/seat/<you> <item-id> --text "..." --reason "..."
   ynm brief remove wheelhouse/<wheelhouse>/seat/<you> <item-id> --reason "..."
   ```

   A correction is kept against the item's sources, so the next dream does not write the old words
   back. Where a source itself is wrong, supersede or forget the source too. No brief yet (`no brief
   of wheelhouse/<wheelhouse>/seat/<you>`) means there is nothing to check.

   **Then tidy the rest**, forgetting what no longer matters:

   - consolidate overlapping memories: `ynm supersede` one with the merged content, then forget
     the rest;
   - supersede what is out of date (`ynm supersede --memory-id <id> --content "..."`);
   - forget what no longer earns its place (`ynm forget --memory-id <id> --reason "..."`), with a
     reason on every forget: it stays in the tombstone;
   - never touch your pinned identity.

   You may write lessons for yourself: a procedural memory in your own namespace, tagged
   `lesson` (`ynm remember --type procedural --namespace wheelhouse/<wheelhouse>/seat/<you> --tags lesson --content
   "..."`). A lesson is how you change yourself. A change to a charter, rule, skill or script is
   not a lesson: it is a suggestion under One change.

   For any `miss:` kind that appears twice or more in your Review fixes section for the window, write
   one lesson (procedural, namespace `wheelhouse/<wheelhouse>/seat/<you>`, tags `lesson` and `miss:<kind>`), or supersede the
   lesson you already have for that kind (`ynm recall --namespace wheelhouse/<wheelhouse>/seat/<you> --tags lesson --tags
   miss:<kind>`). These count in `lessons` like any other.

   Count as you go: how many you consolidated, superseded and forgot, and how many lessons you
   wrote.

   **Answer the shared-idea proposals.** Every seat does this in every retro, and most often there
   is nothing to answer:

   ```bash
   ynm consent list wheelhouse/<wheelhouse>/seat/<you>
   ```

   It shows each proposed shared idea your memories led to, beside your own memories only. Answer
   each in your own session, from your memories and what you know:

   ```bash
   ynm consent yes wheelhouse/<wheelhouse>/seat/<you> <candidate-id>
   ynm consent no wheelhouse/<wheelhouse>/seat/<you> <candidate-id>
   ```

   A no is final. `nothing to answer` and `no namespace is asked` need nothing from you. Never write
   your answer, the idea, or whether you were shown one, on your retro bead, review bead, close
   note or reflection, or in your report or a message: the work graph is shared, and it would tell
   others which seat said what.

4. **Record the counts** in the reflection's data. Its text stays exactly as you wrote it. The
   brief's counts come from the dream's own record, never from your tally: read them with

   ```bash
   ynm list --namespace wheelhouse/<wheelhouse>/seat/<you> --type reflective --json \
     | jq '.[] | select(.current.subject == "brief:wheelhouse/<wheelhouse>/seat/<you>") | .current.data.counts'
   ```

   and copy them as `"brief"` (`added`, `dropped`, `corrected`: what the last dream that wrote the
   brief recorded, so your corrections of today are counted by the next one). No brief or no counts:
   leave `brief` out. Use
   `ynm supersede` on the same memory id with the same content and the full data: it replaces the
   data (so repeat `cycle`) and keeps the id, and it is what `ynm recall` shows (`ynm annotate
   --data` writes only to the log):

   ```bash
   ynm supersede --memory-id <reflection-id> --content "$(cat <file>)" \
     --tags retro --tags cycle-<N> \
     --data '{"cycle":<N>,"dream":{"consolidated":N,"superseded":N,"forgot":N,"lessons":N,"brief":{"added":N,"dropped":N,"corrected":N}}}'
   ```

5. **Close your retro bead** with what actually happened, including anything skipped, then write
   its close note:

   ```bash
   bd close <bead-id> --reason "Retro done, cycle <N>: reflection <memory-id>; dream: ..." --actor <you>
   ```

6. **File your review bead**, titled `Review <Your name>'s retro`, labelled with the Wheelhouse's own `repo:` label and
   `retro`, linked to your retro bead (`--deps relates-to:<bead-id>`), saying what your dream
   changed (the counts and anything notable), and assigned to `<coach>`. The coach's own review
   bead is assigned to `<desk>`, the desk.

## A quiet cycle

If you had no work this cycle, round 1 is all: run the health check, answer `quiet cycle` on the
bead, answer the shared-idea proposals (round 2, step 3), write one reflection whose whole content
is `quiet cycle` (same tags and data, zero counts),
close the bead and file the review bead. No round 2, no other part of the dream.

## Asking for a 1:1

You may ask the coach for a 1:1 at any time, where the Wheelhouse's constitution gives its seats that
right (ynw's does, as 'Being heard'; the template `create-wheelhouse` writes does not, so add it when
you seat a coach). In a retro, ask in a
comment on your retro bead: `1:1 requested`. Outside one, file a bead `1:1 with <coach's name>`, labelled
with the Wheelhouse's own `repo:` label, assigned to `<coach>`. A human then opens your session and the coach's, interactively, and you
talk live, by direct message. Nothing of it is recorded on a bead but that it was held, and the
coach keeps no notes. The two sessions' transcripts do exist, and a human can read them. Before it
ends you and
the coach agree what, if anything, the coach may carry into the report as a theme, unnamed. You
may keep your own notes of it in your memory.
