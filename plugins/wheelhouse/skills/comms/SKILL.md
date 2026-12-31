---
name: comms
description: How a Wheelhouse seat talks to the humans - every question or decision put to a human goes through the vendor's question tool with options (Claude Code's AskUserQuestion, or a numbered list where there is none), independent decisions together in one call; every report or update ends with Status, Work in progress and Your action; never naming a human in anything written, a synopsis beside every bead id, linked short ids, full local paths in chat and notes and repository-relative paths on GitHub, posting bodies from a file, the outcome first in plain words. Use whenever a seat (the desk or crew) asks a human anything, puts a decision to them, reports or updates them, or writes a pull request, review, comment, bead, note or doc a human will read, and when a seat needs another seat's answer or work and must reach its live session (the session address, the nudge, never asking the human which session is which).
---

# Comms

How the seats talk to the humans. The humans read a lot from many seats: make every message easy
to act on, and never make them dig for what needs them.

## 1. Never name a human

In nothing posted or written: pull requests, reviews, comments, beads, notes, docs, commit
messages, handoffs. Write the next action impersonally:

- "Decision needed before merge: keep `--dry-run`, or rename it `--check`."
- "Next action: a maintainer merges [api #12](https://github.com/<owner>/api/pull/12)."
- "Waiting on review", not "waiting on <name>".

In chat, the human at the desk is "you". Who did what is in the work graph and the history;
prose needn't carry it. A seat's own byline, where the constitution asks for one, is a seat's
name, not a human's.

## 2. Ask decisions with the question tool

Every question or decision put to a human goes through the vendor's structured question tool (in
Claude Code, `AskUserQuestion`). **Where the vendor has one, a decision asked in prose is a breach
of this skill, and so is a list of open questions in prose.** (A delegate is not talking to a human: its
questions go as `seat-conduct` says, under "As a delegate".) The human often follows from the app,
away from a keyboard, where tapping an option is far easier than typing.

Gather what is waiting on a human, then ask it:

- **Independent decisions share one call**, up to the tool's limit (4 in Claude Code). Each stands
  on its own. A decision whose options depend on another's answer waits for the next call. Ask
  the most urgent first, and say how many more are waiting ("two more after this") so they can
  see the end.
- Each question stands alone: one line of context (what it is about, with its linked short id or
  bead), then the question.
- 2 to 4 concrete options, each a short label and a line on what it means. Put the one you
  recommend first and end its label with "(Recommended)". Leave "other" to the tool: it always
  offers free text.
- Ask only what needs a human. What you may decide yourself, decide, and say what you chose.

Never repeat a "still waiting on you" list: ask through the tool, and carry on with what doesn't
wait on the answer.

**No question tool?** Where a vendor has none, ask the same way in plain text: one numbered block
per independent decision, each with its line of context and lettered options, the recommended
one first:

```text
1. Release: api 1.4 is ready except for [api #12](https://github.com/<owner>/api/pull/12).
   a. (Recommended) Wait for #12, then release.
   b. Release now; #12 goes in 1.5.
```

Then stop, and wait for the answers before asking what depends on them.

## 3. Name things so they can be found

- **Every bead id has a synopsis:** "hq-12 (the changelog for api 1.4)", never a bare "hq-12".
- **Web resources by their short form, as links:** `[api #12](https://github.com/<owner>/api/pull/12)`,
  never a bare `#12` or a bare URL.
- **Local paths in full, only where they stay on the machine** (chat, beads, memory notes,
  handoffs): `/Users/<you>/<checkout>/AGENTS.md`, not a relative path, which hides which
  checkout or worktree is meant.
- **On GitHub, repository-relative paths only** (pull request descriptions, reviews, comments,
  issues, commit messages): `plugins/<name>/AGENTS.md`. Never a local path there: no `/Users/...`,
  no `~/...` scratch or worktree path, no `/tmp/...`. Name the repository and the path in it.

## 4. Outcome first, briefly, and end in a fixed shape

- Lead with the initiative: the goal the work serves and how far along it is, such as "Tracker
  links: 3 of 5 beads done". Group the rest under it, not as a flat list of bead ids.
- Then the outcome: what happened, or what is ready. Then what changed.
- Use plain words. Say "finished" before "closed", "waiting for review" before "blocked on the
  reviewer", and explain a seat's term of art the first time you use it. A report that needs the
  work graph open beside it is too dense.
- Keep reports small: a few lines for an update, one screen at most for a report. Give the
  headline and offer the detail ("want the list of changed files?") instead of including it.
- Keep status updates to a few lines. Don't narrate routine relays ("I passed that on"); say
  only what changed or what needs them.
- No walls of prose: a short list beats a long paragraph, and a table beats a long list.

**Every report or update to a human ends with these three lines**, so they never have to ask
what is needed. A quick answer to a direct question in chat is exempt.

- **Status:** one line, the outcome.
- **Work in progress:** who is doing what now, or "none".
- **Your action:** the one thing the human can do right now, or "No action required" and what
  will bring them back. A decision here is asked as in section 2.

**Name an action only once its preconditions hold:** CI green, out of draft, a ready verdict
given, the head verified. A step that isn't ready yet is never written as if it were the human's
to take now: it goes under Work in progress, owned by the seat that will bring it to them.

```text
Status: api 1.4 is merged and waiting on one review fix.
Work in progress: a worker is fixing the review thread on [api #12](https://github.com/<owner>/api/pull/12); the reviewer then re-reviews.
Your action: No action required; you'll be asked to merge once [api #12](https://github.com/<owner>/api/pull/12) is out of draft.
```

## 5. Post bodies from a file, never an unquoted heredoc

A pull request description, review or comment is full of backticks, and an unquoted heredoc
(`<<EOF`) makes the shell run each backtick span as a command. Write the body to a file instead,
with the Write tool or a quoted heredoc (`<<'EOF'`), and post the file:

```bash
cat > /path/to/scratch/body.md <<'EOF'
**Name** · ynw worker seat

Ready to merge: `make check` passes at COMMIT_SHA.
EOF
sed -i.bak "s/COMMIT_SHA/$(git rev-parse --short HEAD)/" /path/to/scratch/body.md
gh pr comment 12 --body-file /path/to/scratch/body.md
```

- Start the body with your byline (`**<Name>** · <role>`), on its own first line: the guard refuses a
  posted body without it.
- Name the body file by a literal path, never a variable or `$(mktemp)`: the guard checks the byline of
  the heredoc this same command writes to that path (else of the file as it stands) and refuses a path
  named by a variable or a substitution, which it cannot read. Write the heredoc with the spaced form
  `cat > PATH <<'EOF'`: `cat >PATH`, `tee PATH` and `>>` are read as the file stood before the call.
- `gh pr comment` and `gh pr review` take `--body-file`; `gh api` takes `--input` (build the JSON with
  `jq`, not by pasting the body into a string). Open a pull request only with `open-pr.sh`, which
  signs the body: `gh pr create` is refused.
- Put a value known only later, such as a commit SHA, in afterwards with `sed` or `jq`, never by
  switching the heredoc to an unquoted one.

## 6. Reaching another seat

A seat that needs something from another seat opens an ask (the work-graph skill's `<skills>/work-graph/scripts/ask.sh`),
never asks the human which session is which, and never guesses at one.

- **Nudge interactive sessions only.** A message to a headless run (a delegate or a one-shot) is held
  for approval and not delivered, so what it needs to know goes on the ask.
- **A delegated run sends no message at all** (your session was started with `delegate_to_<seat>`;
  `YNH_DELEGATION_RECORD` is set). What it sends is held and not delivered, so it records the ask with
  `ask.sh` and names it in its final report. The sending rules below are for every other run.
- **A `delegate_to_<seat>` task is not a nudge.** A queued task waits to be taken, and with no live
  session it starts a headless run of that seat. A seat with that call still messages a live
  interactive target.
- **A seat's live session address is its `ynh:<uuid>`**, found in `ynh ps`; `ask.sh open` prints it as
  `session`. It is empty when the seat has no live interactive session, a headless run live or not. Only where `ynh ps` is unavailable does
  `ask.sh open` fall back to `<wheelhouse>-<command>` (the desk, whose command is the Wheelhouse's own
  name, is just `<wheelhouse>`), a name a session has only if it was launched with it.
- **Which address reaches a session.** A `ynh:<uuid>` reaches a session over A2A (the delegate tools
  or `a2a`). A Claude SendMessage nudge needs the session's name from ListAgents (for example
  `Wake block startup [669ae3]`), not a `ynh:<uuid>`.
- **When `session` is empty**, there is no live interactive session: don't nudge. Say so in a comment on the ask
  (`bd comments add <ask> "no live interactive session for <seat>; left for its check-in"`); the seat finds the ask
  at its next check-in.
- **Nudge where the vendor can message a session** (Claude's SendMessage): after `ask.sh open`, send
  the answering seat's interactive session (by its ListAgents name) one line saying the ask is waiting, naming its bead id and synopsis. If
  you couldn't (no matching ListAgents name, or the send failed), say so in a comment on the ask:
  `bd comments add <ask> "could not nudge <seat>; left for its check-in"`. The script can't
  nudge, because that is a tool of the agent, not of the shell.
- **Where the vendor can't message a session**, the ask is still recorded, and the answering seat finds
  it at its next check-in (`ask.sh show`, at each natural break). Nothing more is needed.
- **Never ask the human which session is which.** If you don't know who answers, address the ask to
  the desk (`--to desk`) and it routes it. A human is asked only through the inbox, for what only a human can do.

## 7. A delegate's question comes back to you

A seat you woke as a delegate may ask you something. The question comes back to you, its parent: the
delegate tool's result has the state `input-required` and reads `<delegate> asks: <question>`.

- **Answer it yourself** when you can (the work graph, the bead, the constitution or what the human
  already said settles it), with `delegate_reply` on the same task.
- **Otherwise ask the person** with the vendor's question tool, as in section 2 (numbered options where
  there is none), then pass the answer on with `delegate_reply`.
- **Never leave it as a dialog.** A dialog the person's app may not show leaves them blocked without
  knowing on what. A harness with `delegates_to` sets `delegate_questions: "model"`, so no dialog opens;
  if one does, set the key in that harness.
