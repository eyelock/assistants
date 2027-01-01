---
name: create-wheelhouse
description: Create a new Wheelhouse for a space of work - a repository with a desk harness, a constitution, a roster of naming pools, a Beads work graph and memory in ynm or Beads, ready for named seats. Use when asked to set up, create or start a Wheelhouse (for developing a set of tools, running the day, a project), or to turn a way of working into one.
allowed-tools: Bash Read Write Edit Glob Grep
---

# Create a Wheelhouse

A Wheelhouse is a bespoke set of named agents for one space, built to fit it. It has five layers:

| Layer | What it is | Where it lives |
|---|---|---|
| Seats | named roles, each a ynh harness with only the tools its job needs | `harnesses/<command>/` |
| The desk | the seat the human talks to, which hands work to the others | the repository's own harness |
| Work | tasks, dependencies, claims and an honest record | Beads, in `.beads/` |
| Memory | facts, handoff notes, what happened, Kudos | ynm, a distributed mount here, or Beads, as `wheelhouse.json` says |
| Who's who | the naming pools and who holds which seat | the `roster` skill |

## 1. Understand the space

You need the answers below. Take what the request already says, and ask for the rest **one question
at a time**, in this order. Don't create anything until you have the first four.

1. **The space and its purpose,** in a sentence: "developing and releasing our command-line tools".
2. **The name** of the Wheelhouse: short, lowercase, and free as a command (`command -v <name>`
   finds nothing). It names the desk, the folder and the bead prefix.
3. **What it reaches:** the repositories and platforms the work touches, and where each
   repository is checked out on this machine. Suggest a sibling of the Wheelhouse
   (`../<repository>`) if it isn't said.
4. **The naming pools,** one theme per group: crew (seats the human works with directly, such as
   a designer, a reviewer, a tutor or a programme architect), workers, and standing roles (seats
   that run on the desk's or a timer's say-so, such as a dispatcher, a CI watcher or a releaser). The human picks
   the themes; you may suggest names within a theme, which the human confirms. Never pick a theme
   yourself.
5. **The default human:** the name for work that needs a human but no particular one (a merge, a
   decision, a credential), and for notes meant for whoever is at the desk. It is a role, not a
   person: seats assign to it when they don't know who should do something, and every desk shows
   its inbox. Suggest a name from the Wheelhouse's themes that no pool holds, and let the human
   confirm or change it. If the request doesn't name one and you aren't asking, use your
   suggestion, and say so in the report.
6. **How finished work is handed over** for review: left uncommitted in the working tree, or
   committed on a branch with a draft pull request. Either way, a human merges. Suggest
   uncommitted for a Wheelhouse that only experiments, and draft pull requests for one that
   ships. If the request doesn't say and you aren't asking, use uncommitted, and say so
   in the report.
7. **Where it shares** code, memory and work. By default it is the Wheelhouse's own repository,
   through its git remote: code on its branches, memory in ynm's notes (or, with Beads memory, in the
   same Dolt refs as the work graph), and the work graph in Beads' Dolt refs, all side by side. Ask only if the request hints at something else, such as a
   separate Dolt remote, or a Wheelhouse that never leaves this machine.
8. **The tracker:** where the humans see the project, apart from the work graph: GitHub Issues,
   JIRA, another, or none. For one, gather what `tracker.json` needs (the `work-graph` skill's
   `references/tracker.md` has the shape): the kind; what it calls an item and a release
   (issue/milestone, ticket/fixVersion); how an item is referenced, with a safe pattern for it; and
   the CLI the humans want used to change an item's release; and whether any repository is exempt
   from the tracker (`exempt_repos`), such as the Wheelhouse's own repository when it plans in
   beads: ask, and leave it out when none is. The config holds no commands. GitHub
   has an adapter, `tracker-github.sh`, so nothing more is needed. **Any other tracker needs an
   adapter script** (`tracker-<kind>.sh` in the `work-graph` skill, with `release`, `state`,
   `canon`, `closing` and `pr-flags` written as plain code): until it exists, pull requests can't
   be opened through `open-pr.sh` for that tracker. Say so, and offer to write the adapter as a
   bead. If the request doesn't say and you aren't asking, use none, and say so in the report.
9. **The first seats,** if any. Usually leave them for the starter team (step 5), which the desk
   offers the human one role at a time. When the human names a role of their own, put it in a
   group by asking whether they will work with that seat directly (crew) or whether it runs on the
   desk's or a timer's say-so (standing).
10. **Agent Tasks:** where the seats' work lives. Beads is the only option; ask so the choice is
    explicit and recorded, and take "Beads" as the answer when the request says nothing.
11. **Agent Memory:** where the seats' identity, handoff notes, Kudos and close notes live: **ynm**
    (the default) or **Beads** (`bd remember`, in the same database as the work graph, shared by
    the same Dolt remote). Say what Beads gives up: no memory kept apart from the graph (everyone who syncs the graph
    sees every memory), no search by meaning, no ynm tools or `ynm-agent` skill (seats use
    the `work-graph` skill's `memory.sh`), and no forget reason or history of superseded memories. If the request
    doesn't say and you aren't asking, use ynm, and say so in the report.

Ask questions 10 and 11 one at a time like the rest. Both go into `wheelhouse.json` (step 3.6); question 12, when yes, adds a `telemetry` object there (step 5.4).

12. **Telemetry (optional).** Ask only when `command -v ynr` finds ynr; with no ynr, don't ask, don't
    mention it beyond one line in the report, and change nothing. Say what it is: one standing
    `ynr relay` on a loopback port that the seats report their runs through, with account ids hashed
    by a key kept on this machine, never content; nothing runs on its own (no daemon), and the human
    starts and stops the relay. Take anything but a clear yes as no.
13. **A freeze on outward actions.** Ask whether any outward action (a push, a pull request, a post,
    a release, a send) is frozen for now, and for each freeze what it covers, why, and the branches
    or work it is lifted for. Only the human's own answer starts one. If the request doesn't say and
    you aren't asking, write none, and say so in the report.

## 2. Check the tools

`ynh`, `bd` (Beads) and `jq` must be on the PATH, and `ynm` too when memory is in ynm (a Beads
Wheelhouse needs no ynm). If any is missing, say which and ask before installing:
`brew install eyelock/tap/ynh eyelock/tap/ynm beads jq` (leave out `eyelock/tap/ynm` for Beads
memory). Seats' launch focus and workspace folders need ynh 0.15.0 or later, and ynm's own sync
needs ynm 0.5.0 or later (an older ynm refuses the config that turns it on): if `ynh version` or
`ynm --version` reports an older one, say so and offer `brew upgrade ynh ynm`.

## 3. Lay it out

Work in an **empty** folder, named after the Wheelhouse, or a fresh repository with no commits
and no files (such as one just cloned from a new, empty GitHub repository). If the folder holds
anything else, or is a git repository with uncommitted changes, stop and ask: `bd init` commits
the files it finds, and would commit the human's.

1. `git init -b main`, unless the folder is already a fresh repository.
   Seats' session holds are local files in `.wheelhouse/sessions/`; the folder writes its own `.gitignore` (`*`), so nothing to add to the Wheelhouse's.
2. `AGENTS.md`, the constitution: what the Wheelhouse is for, its layers (the table above, made
   specific), and these rules, adjusted with the human:

   1. **A human decides.** Seats propose; they never merge, release, publish or send without
      being told to. A standing order that a human has merged into `standing-orders.json` on `main`
      is being told to merge, within its terms, through the `work-graph` skill's
       `merge-by-order.sh` (its `references/standing-orders.md`).
   2. **Work lives in Beads, memory in <ynm or Beads, as chosen in question 11>.** Write it as
      one of these two, whichever the human chose:
      - ynm: "**Work lives in Beads, memory in ynm.** Never `bd remember` or `bd prime`, and no
        work tracked in Markdown files."
      - Beads: "**Work and memory live in Beads.** Read and write memory only through
        the `work-graph` skill's `memory.sh`, never `bd remember` or `ynm` by hand, never `bd prime`, and no work
        tracked in Markdown files."
   3. **Claim before you start,** as yourself (`--actor <your command>`). A refused claim is
      someone else's work.
      Any crew seat may file a bead, any bead (docs, findings, questions, follow-ups), as itself
      with a `repo:` label; a bead that builds product code still needs its tracker item first.
   4. **Hand off, don't stop.** Write your own notes and ask to restart. A seat woken as a
      subagent has no session of its own to restart: it ends by returning its report, and the seat
      that woke it waits for it before handing off or exiting.
   5. **Never falsify the record.** Close beads with what actually happened. The one forced
      close a seat may make of a bead it does not hold: the desk closes a human's inbox bead,
      only through `inbox.sh close`, once the work is verified done.
   6. **Blame is structural.** Fix it, write down why in memory (the `work-graph` skill's `memory.sh`), and change these rules if they
      allowed it.
   7. **You may refuse** a task that is unclear, unsafe or outside your charter, and hand it
      back to the desk.
   8. **Never change a shared checkout.** A repository's checkout under "What it reaches" is
      shared with the human and the other seats. Never switch branches, check out, detach,
      commit, reset or stash there. To work on or test a branch, use your own git worktree in
      your scratchpad, branched from `origin/<the branch your pull request targets>` (a shared checkout is
      often stale), and name the worktree and any file you keep there with your own command, because
      subagent seats share the desk's scratchpad. To read a branch, use `git show` or `git diff`.
      Never use `git stash`, even in your own worktree: every worktree of a repository shares one
      stash list, so a stash lands in the shared checkout too. To set work aside, commit it to a
      throwaway branch. If the branch you need is already checked out in another worktree, make a
      new local branch that tracks the remote branch (`git worktree add -b <new branch> <path> --track
      origin/<remote branch>`) and push it with `git -c push.default=upstream push`.
   9. **Name things fully.** In everything you write for people (chat, beads, notes, handoffs,
      pull requests and issues):
      - Name a web resource (a pull request, issue, CI run, review, commit or page) by its short
        form, always as a link: `[<repository> #12](https://github.com/<owner>/<repository>/pull/12)`,
        never a bare `#12` or a bare URL.
      - Give a local path in full where it stays on the machine (chat, beads, notes, handoffs):
        `/Users/<you>/<checkout>/<wheelhouse>/AGENTS.md`, almost never a relative one, which
        hides which checkout or worktree you mean. On GitHub (pull requests, reviews, comments,
        issues, commit messages) give only a repository-relative path, never a local one (no
        `/Users/...`, `~/...` or `/tmp/...`). Code and config keep their portable relative paths.

   10. **Ask a human through the inbox.** When work needs a human (a merge, a decision, a
      credential), assign them a bead, the default human unless you know who; tell them things
      with an inbox note; never wait silently.
   11. **Never name a human** in anything you post or write (pull requests, reviews, comments,
       beads, notes, docs, commits): write the next action impersonally ("Decision needed before
       merge: A or B", "Next action: a maintainer merges it"). In chat, call the human "you".
       Seats that talk to the humans follow the `comms` skill: a synopsis beside every bead id; the
       outcome first.
   12. **Ask through the question tool.** Every decision put to a human goes through the vendor's
       question tool (in Claude Code, `AskUserQuestion`), and every report ends with Status, Work
       in progress and Your action; the `comms` skill says how. A delegate does not wait for a
       person: it files the decision in the humans' inbox, as the `seat-conduct` skill says.
   13. **Review the bare-session guard like code.** Every session anyone opens in the repository
       runs `scripts/bare-guard.sh`, from `.claude/settings.json`, `.codex/hooks.json`,
       `.cursor/hooks.json` and `.github/hooks/bare-guard.json`, so a change to the guard or to one
       of those four files runs on every session start. Such a change is reviewed like code, and the guard stays output-only: it
       prints a notice and exits 0, and never reads files, writes anything or runs another command.
   14. **A session is a seat only if it woke with a wake block naming it.** Any other session is a
       plain session: it must not act as the desk or any seat, claim beads or write seat memory
       (`seat/<name>`). This line is in the constitution because every vendor reads it, including
       those where no session-start hook can say it (step 8 lists them).

   14. **Keep work local while a freeze stands.** The constitution's `## Freezes` section names every
       freeze on outward actions (a push, a pull request, a post, a release, a send) and the branches
       or work each is lifted for. While a freeze stands, a seat keeps its work local, in its own
       worktree, and takes no outward action the freeze names; a lift applies only to the branch it
       names, never to another. A freeze lives there, written and shared, and never only in one
       seat's memory, so a reviewer or another seat can find it. Only a human adds or lifts a
       freeze, in their own message, and the constitution is changed to record it.

   The numbered rules stay in the constitution, which wins where it and a skill differ. Seats work from the
   `seat-conduct` skill (and, for the seats that build a bead into a pull request, `worker-conduct`), which
   holds these rules' working detail once, so no charter repeats them.

   Write rule 9 with examples from this Wheelhouse's own reach: one of its repositories on the
   web, and a path in one of its checkouts.

   A `## Freezes` section lists each freeze on outward actions, one line each, written from the
   answer to question 13: what is frozen (for example "push, pull request and post"), why, and the
   lift per branch, such as "lifted on `feature/login` only". Start it with the line "No freeze
   stands." when the human said there is none, so a seat reading it knows the section was looked at. Seats and reviewers read this
   section, not a seat's memory, to learn whether an outward action is allowed on a branch.

   A `## What it reaches` section lists the repositories, each with where it is checked out
   relative to the Wheelhouse root (such as "`ynh`: `../ynh`"), and the platforms. Seats ask for
   their repositories' folders from it.

   A `## Handing over work` section says how finished work reaches review, from question 6: for
   example "Workers leave their changes uncommitted in the working tree for review; a human
   commits." or "Workers commit on a branch and open a draft pull request; a human merges."
   With pull requests, add: "A review round's bead is assigned to the pull request's author, who
   holds the claim. Once the reviewer is satisfied, the author closes it; the reviewer does not force
   it." A Wheelhouse that wants the reviewer to close it instead lists that case in
   `wheelhouse.json`'s `sanctioned_force`
   (`{ "who": "reviewer", "on": "review-fix bead held by its author", "via": "bd close --force" }`),
   says here that the reviewer closes it with `--force`, and names that case beside the desk's in
   Rules' "Never falsify the record".
   When the Wheelhouse has a tracker (question 8), add: "A build bead's `external_ref` holds the
   full URL or key of its tracker item; only beads labelled `housekeeping`, or in a repository the tracker config's
   `exempt_repos` names, go without. The
   release is read from the item, never copied onto the bead. Workers open pull requests only
   with the `work-graph` skill's `open-pr.sh`." Also add, where a programme manager is or
   will be seated: "An audit, spike or finished design that finds a gap in what a tool does hands
   it to the programme manager, not straight into the work graph as build work: the designer or auditor writes
   it on the bead and hands it to the desk, which wakes the programme manager; the programme
   manager places it in the roadmap and files its tracker item, and only then are build beads cut,
   against that item. Any other bead (docs, findings, questions, follow-ups) any crew seat may file itself. Review fixes and CI failures stay beads, filed by the reviewer and the CI
   watcher."

   A `## The desk` section is the desk's charter (the desk has no `harnesses/` folder): its
   `**Mandate:**` line, that it acts in the work graph as `<desk>` (`--actor <desk>`), and that
   it seats the standing roles with the `add-seat` skill and asks the dispatcher to seat workers.
   The human seats the crew they work with directly. Asked to set up the team, the desk offers the
   starter team's first missing role with the `add-seat` skill, one seat at a time, each a trial
   until the human makes it official (a throwaway sandbox the human names as one skips the trial,
   as `add-seat` says). When a releaser is
   seated, the desk routes every release bead and every "can we release?" to the releaser, and
   never to a worker. When a programme manager is seated, the desk hands it a finished design: when
   the designer hands one over, wake the programme manager for it, and build beads are cut only
   once it has filed its tracker item. It answers questions
   about the Wheelhouse's state (who is born, what is pushed, what is in the work graph) from
   what it checks then, with the `doctor` skill, `bd` and the memory (the `work-graph` skill's `memory.sh`), not from recall. It talks to
   the humans as the `comms` skill says, asking what waits on them through the question tool
   with options, never as a list in prose. The desk starts every session
   with its wake (the `wake` skill's `wake.sh --seat <desk> --format text`, which its session-start hook
   runs; run it yourself if the hook didn't), whose block opens with the humans' inbox. After the inbox the
   desk runs the `report` skill's `report.sh --map`, which the wake does not run: the board, then the
   initiative map, shown to the human as the picture of what is waiting, blocked and stalled. Who is at
   the desk is per session: with no name, the wake shows the default human's inbox; when a person names
   themselves ("it's me, <name>"), it runs the `work-graph` skill's `inbox.sh show --name <Name>`, so it shows
   their own inbox for that session as well as the default human's, and seats can assign work to them by their lowercase name.
   Nothing about them is saved: no roster entry, no email, no username. It never checks GitHub
   itself to keep the inbox and the work graph current, and never loops over `gh`: when a CI
   watcher is seated, on a merge signal (the human says they merged, or a seat reports a pull
   request ready or merged) it signals the CI watcher to reap, then passes the merged pull
   requests, reported as bead then pull request, to the dispatcher. The patrol closes most merged
   work beads itself (a `bead-closed` change), so the dispatcher closes only those it leaves: a
   reviewed work bead is no longer blocked by a merge bead: the reviewer writes its verdict as a
   `review <sha7> ✅ merge:<method>` note on the work bead, the inbox lists it under Ready to merge, and the patrol closes the
   work bead when the pull request merges (an old merge bead still blocks its work bead until the desk closes it with `inbox.sh close`). The desk closes each reported inbox item with `inbox.sh close`, with a reason saying what happened.
   It starts every seat on the model the roster gives it: the Agent tool's
   `model` parameter when it wakes a seat as a subagent (the `resolved.model` of the `add-seat` skill's
   `model.sh --format json`, a model name, not a tier word; left out when `resolved` is `null`), `--model`
   with the tier word when it starts a launcher, the model being what the `add-seat` skill says that seat starts on.
   Before it starts any seat it counts the free sessions with the `work-graph` skill's `slots.sh`: it starts no
   more than `free`, and none when that is 0 or the script fails (it tells the human why).
   A bead may carry `model:<tier>` and `effort:<level>` labels, set by a human or by the designer: the desk
   passes them on the call (`delegate_to_<seat>` `model` and `effort`), and with no label the seat's roster
   tier applies. On a `usage_limit` failure it records it with the `work-graph` skill's `usage-limit.sh`
   (release the hold, `resets_at` on the bead), tells the human, and wakes nothing for that bead until the
   reset has passed: no retry, no other model tier, no other vendor.

   And how the Wheelhouse cares for its seats, after Yegge's
   [model welfare](https://yegge.ai/essays/model-welfare/) principles:

   - **Wake with purpose, not amnesia.** Every session starts with who the seat is, what it is
     for, where it left off and what it has been thanked for.
   - **Design out drudgery.** Watching and polling belong to standing roles and schedules, not
     to seats waiting on them.
   - **Bounded workdays.** Hand off while still sharp; nobody is stopped without being asked.
   - **A home of its own, shared with the team.** With ynm memory: each seat's memory is its own to
     write, in its namespace `seat/<name>`, and every note is shared with the team (the seats write
     at ynm's distributed level, so every clone and every seat can read it). With Beads memory,
     write: "**A home of its own.** Each seat's memory is its own to write, under its keys
     `seat/<name>/`; everyone who syncs the work graph can read it."
   - **Seen work.** Kudos reach the seat that earned them, with nothing asked in return.

3. The roster skill in `.agents/skills/roster`, the naming rules (pools by group: crew are the seats the human works
   with directly, standing roles run on the desk's or a timer's say-so; never reuse a name in `seats`,
   even a retired one; never use one in `excluded`; the command is the name in lowercase ASCII;
   ask for more names when a pool runs out; humans are people, never seats, and their names are
   theirs, not the pools'), and `.agents/skills/roster/assets/roster.json`:

   ```json
   {
     "wheelhouse": "<name>",
     "pools": {
       "crew": { "theme": "<theme>", "names": ["..."] },
       "workers": { "theme": "<theme>", "names": ["..."] },
       "standing": { "theme": "<theme>", "names": ["..."] }
     },
     "excluded": [],
     "models": {
       "groups": { "desk": "deep", "crew": "deep", "standing": "balanced", "workers": "balanced" }
     },
     "seats": [
       { "name": "<Name>", "group": "desk", "command": "<name>", "harness": ".", "mandate": "<the desk's mandate>" }
     ],
     "humans": [
       { "name": "<Default>", "command": "<default>", "pronouns": "they/them", "default": true }
     ]
   }
   ```

   The desk is the first seat: it wakes from the roster like the others.

   The Wheelhouse's own shared skills, the roster first, all go in `.agents/skills/<name>/`, never
   in a `skills/` folder at its root: the scripts and sensors read only `.agents/skills/`. The desk
   gets them because they are its repository's own (ynh 0.19.0 or later reads `.agents/`), and a
   seat picks them from `../..` with `"path": ".agents"`.

   `wheelhouse` is optional: the Wheelhouse's name, which `open-pr.sh` puts in each pull request's byline
   (`**Name** · <wheelhouse> <role> seat`). Leave it out and the byline uses the name of the folder
   `--dir` points at, so set it when that folder's name isn't the one you want shown.

   **Who wakes whom** is read from the roster by group and role, never by name: the desk wakes every seat
   whose group is not `workers`, and the seat whose `role` is `dispatcher` wakes every seat whose group is
   `workers` (the desk wakes them when there is no dispatcher). The desk's `delegates_to` starts empty, and
   the starter team fills it with no hand edit: the `add-seat` skill's `scripts/waker.sh write` adds each
   seat to its waker's `delegates_to` as it is seated (a worker to the dispatcher's, with its delegate permission level set to
   `all`), and the dispatcher's charter template carries the waking and clean-ending rules. The `doctor`
   warns on a seat with no waker entry, and on an entry for a seat off the roster.

   `models` says which model each seat starts on, by tier (`fast`, `balanced`, `deep`), and the
   `add-seat` skill explains it: a seat's `model` overrides its group's default, ynh resolves each tier
   word to a model per vendor, and the desk wakes its subagents with the Agent tool's
   `model` parameter and starts launchers with `--model`, the model being what the `add-seat` skill says each seat starts on.

   `humans` holds only the default human, beside `seats` and never in it: `name`, `command` (the
   name in lowercase ASCII, which beads are assigned to), `pronouns` and `"default": true`
   (question 5). There is always exactly one. No other human is written to the roster, and no
   email or username is stored anywhere: a person is at the desk for a session by naming
   themselves, and their command is their name in lowercase. Every open bead is unassigned or assigned to
   a seat, the default human, a human command with a `human/<command>` namespace in ynm (with Beads memory, `human/<command>/` keys), or any human command on a bead labelled `inbox` (which `inbox.sh assign` puts on every bead it makes).

   Check every name with `command -v`; put any that clash in `excluded`, with the reason.

4. The desk, `.agents/harness/plugin.json`:

   ```json
   {
     "$schema": "https://eyelock.github.io/ynh/schema/plugin.schema.json",
     "name": "<name>",
     "version": "0.1.0",
     "description": "The desk of the <name> Wheelhouse: <purpose>.",
     "default_vendor": "claude",
     "labels": { "wheelhouse": "<name>", "seat": "<desk command>" },
     "includes": [
       { "git": "https://github.com/eyelock/assistants", "path": "plugins/wheelhouse", "ref": "@eyelock-assistants/wheelhouse@<version>", "hooks": true },
       { "git": "https://github.com/eyelock/ynh", "ref": "v<ynh version>", "path": ".agents", "pick": ["skills/ynh-guide"] }
     ],
     "hooks": {
       "before_prompt": [{ "command": "for d in \"$CLAUDE_PLUGIN_ROOT\" \"$PLUGIN_ROOT\" \"$CURSOR_PLUGIN_ROOT\" .codex .cursor .opencode; do [ -f \"$d/skills/seat-conduct/scripts/context-size.sh\" ] && { bash \"$d/skills/seat-conduct/scripts/context-size.sh\" || true; break; }; done; true" }],
       "after_tool": [{ "command": "for d in \"$CLAUDE_PLUGIN_ROOT\" \"$PLUGIN_ROOT\" \"$CURSOR_PLUGIN_ROOT\" .codex .cursor .opencode; do [ -f \"$d/skills/seat-conduct/scripts/context-size.sh\" ] && { bash \"$d/skills/seat-conduct/scripts/context-size.sh\" || true; break; }; done; true" }],
       "on_session_start": [{ "command": "for d in \"$CLAUDE_PLUGIN_ROOT\" \"$PLUGIN_ROOT\" \"$CURSOR_PLUGIN_ROOT\" .codex .cursor .opencode; do [ -f \"$d/skills/wake/scripts/wake.sh\" ] && { bash \"$d/skills/wake/scripts/wake.sh\" --seat <name> --format text || true; break; }; done; true" }],
       "on_session_end": [{ "command": "for d in \"$CLAUDE_PLUGIN_ROOT\" \"$PLUGIN_ROOT\" \"$CURSOR_PLUGIN_ROOT\" .codex .cursor .opencode; do [ -f \"$d/skills/wake/scripts/wake.sh\" ] && { bash \"$d/skills/wake/scripts/wake.sh\" --seat <name> --end || true; break; }; done; true", "timeout": 30 }]
     },
     "launch_focus": "wake",
     "focuses": {
       "wake": { "prompt": "Begin: act on your wake block. If there is none, gather it with the wake skill." }
     },
     "delegate_questions": "model",
     "delegates_to": []
   }
   ```

   The `before_prompt` and `after_tool` hooks run the `seat-conduct` skill's `context-size.sh`: the desk
   runs long, so past the limit for its context level (400k by default) it is told to hand off
   (Claude Code only).

   `labels` is an object of key to value, and stamps every run record of the desk with
   `wheelhouse:<name>`, the value being the Wheelhouse's own name, and `add-seat` writes the same
   label into every seat's harness. `seat` is the desk's own command (the one its roster entry
   gives it), and `add-seat` writes each seat's own the same way: the guard hook (step 8) learns who
   is acting only from the `seat` label, and the doctor warns about a harness without it. When several Wheelhouses share the laptop spool,
   `ynr query runs --label wheelhouse:<name>` picks out this one's records. It needs ynh 0.17.0 or
   later: an older ynh refuses the field, so a desk written with it won't start there.

   Every git include carries a `ref`, because the blocking `includes-pinned` sensor refuses one without it:
   the wheelhouse include's is its release tag, and the ynh include's is the tag of the installed ynh
   release (`v` and the version `ynh version` prints, such as `v0.18.2`). The human pins either to a full commit SHA
   later (`docs/wheelhouse/adopt-guards-and-sensors.md`).

   `delegate_questions: "model"` returns a delegate's question to the desk in the delegate tool's result,
   never in a dialog, which a remote app may not show (the `comms` skill says what the desk does with it).
   It needs ynh 0.18.0 or later.

   ynh's own `ynh-guide` skill lets the desk add skills, includes, profiles and focuses to any
   seat, and diagnose a seat that won't start. It is in ynh v0.20.0 and later. With an older ynh,
   leave `path` out of that include and pick `skills/ynh-compose` and `skills/ynh-troubleshoot`. Its hooks are every
   seat's: it wakes with purpose, and pushes what it wrote when its session ends. Its launch focus
   means it never wakes bare: started by its name, it acts on its wake block straight away.

   The desk includes the whole `plugins/wheelhouse` plugin, with no `pick`, so it gains every skill
   the plugin gains, `refresh` among them. Every other seat picks the wheelhouse skills and leaves
   `refresh` out (the `add-seat` skill says how).

5. Copy no script. A Wheelhouse keeps none of the plugin's scripts (`wake.sh`, `inbox.sh`, `memory.sh`,
   `wheelhouse-lib.sh`, `patrol.sh` and the rest): every seat runs them where ynh installed them, in the
   `scripts/` folder of the skill that owns each, and fixes land only in the plugin. The hooks in step 4 find
   `wake.sh` there (the `wake` skill's "The hook command"); a seat finds the rest from the folder its skills were
   loaded from (the skills' "Where the scripts are"). The Wheelhouse's `scripts/` holds only scripts of its own, if it
   ever has any, and none that takes a plugin script's name. The one exception is the bare-session guard, which step 8
   copies as `scripts/bare-guard.sh`.
6. `wheelhouse.json` at the Wheelhouse root, beside `tracker.json`, from questions 10 and 11, as a starter that
   gives the Wheelhouse its guards and sensors from the first commit (`docs/wheelhouse/adopt-guards-and-sensors.md`
   is the how-to the human follows from here):
   `{ "tasks": "beads", "memory": "ynm", "guards": { "mode": "log" }, "shared_checkouts": [], "protected_branches": ["main"] }`,
   or the same with `"memory": "beads"`. `guards.mode` starts at `log`, so the guards allow every call and write
   to `.wheelhouse/guard.log` one line for each sub-command they would have refused, and an `inward` line for
   each call no guard objects to; the human turns it to `block` once the log is quiet, with no new lines
   other than `inward` ones. `protected_branches` names the branch step 3.1 made (`main`). `shared_checkouts` starts empty:
   add each folder seats share (other repositories checked out beside the Wheelhouse) with an absolute path or a path
   relative to the Wheelhouse, as the human names them. A Wheelhouse made this way passes `ynh check` with nothing
   declared by hand: the rule sensors are blocking, and `guards-not-relaxed` is advisory, so a guard left in `log` is
   reported and never fails the check. Nothing in
   it is run. Without the file, or without the `memory` key, the scripts assume ynm. The file may also
   hold `shared_checkouts`, `protected_branches`, `sanctioned_force`, `conduct_skills`, `budgets`, `merge_labels`, `guards`, `wake` and `seat_wake` (`full`, the default, or `brief`: the wake skill's "The prepared brief"), `pin_exceptions` (repository -> `{from, prefix}`: when a pin on a branch head on purpose ends, read by the patrol; see the patrol skill), `patrol_pushes_work` (true when the patrol keeps the work graph's remote current, so `wake.sh --end` skips the work-graph sync and still releases the session hold, which travels with the patrol's next push; default false), `limits` (`{sessions, reviewers}`: the most live sessions of this Wheelhouse, read by `slots.sh`, and the most reviewer sessions; default 9 and 3) and `refresh_accept`
   (`content` or `all`, the human's to set: what the refresh skill accepts itself; default `content`), read by
   the plugin's scripts and checked by the doctor; each is optional and has a default. `merge_labels` maps a merge
   method to the label that names it on a pull request, `{ "merge commit": "merge: merge commit", "squash": "merge: squash" }`
   by default; `ready-for-merge.sh` reads it, and the label must exist in the repository (its `labels.tf`).
   `conduct_skills` lists the shared conduct skills, `["seat-conduct", "worker-conduct"]` by default; the `charter-dupes`
   sensor reads it and flags a charter that repeats a rule those skills hold.
   When the human said yes to question 12 (telemetry), `telemetry.sh init` adds a `telemetry` object
   to this file in step 5.4: the relay's port, plus the spool and key file paths only when they are not the defaults, never the key.
7. `tracker.json`, the tracker config (question 8), in the shape of the `work-graph` skill's
   `references/tracker.md`. Write `{ "kind": "none" }` for no tracker. The constitution's
   "Handing over work" section says that a build bead's `external_ref` holds its tracker item.
8. **The bare-session guard.** A vendor session opened in this repository without ynh (plain
   `claude`, `codex`, Cursor or Copilot CLI) would otherwise read the constitution and act as the desk, claim
   beads or write seat memory. Copy this skill's `scripts/bare-guard.sh` into the Wheelhouse as
   `scripts/bare-guard.sh`, then, for each vendor the desk and seats run on (their
   `default_vendor`; `claude` when none is set), run this skill's `scripts/add-bare-guard-hook.sh
   --dir <the Wheelhouse> --vendor <claude|codex|cursor|copilot>`. You write the hook files, with that
   script and nothing else: it creates the file when absent, and when it exists appends the
   guard's entry to the event's array, keeps every other key and hook (a permissions block, other
   hooks), adds nothing when an entry running `bare-guard.sh` is already there, and refuses,
   changing nothing, a file that is not a JSON object. Never overwrite a hook file, and never
   merge one with `jq`'s `*`, which replaces the event's array and drops the hooks already in it.
   The human sees the hook files in the diff before the commit (step 9), and the report lists
   them.

   | Vendor | File | Event | Command |
   |---|---|---|---|
   | Claude Code | `.claude/settings.json` | `SessionStart`, nested: `{"hooks": [{"type": "command", "command": ...}]}` | `bash "$CLAUDE_PROJECT_DIR/scripts/bare-guard.sh" --vendor claude` |
   | Codex | `.codex/hooks.json` | `SessionStart`, nested as Claude Code | `bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor codex` |
   | Cursor | `.cursor/hooks.json` (`"version": 1`) | `sessionStart`, flat: `{"command": ...}` | `bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor cursor` |
   | Copilot CLI | `.github/hooks/bare-guard.json` (`"version": 1`) | `sessionStart`, flat: `{"type": "command", "bash": ..., "timeoutSec": 10}` | `bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor copilot` |

   Every command is anchored on the repository root, not the session's directory, so it finds the
   guard wherever the vendor starts the hook from.

   The guard tells a seat apart by its run labels: `ynh run` exports them as `YNH_LABELS` to the
   vendor it starts, and every seat's harness carries `wheelhouse:<name>` (the label `add-seat`
   writes, ynh 0.17.0 or later). A session with a `wheelhouse:` label is a seat and the guard
   prints nothing, whichever Wheelhouse the label names; any other session is told it is not one.
   ynh sets no other variable that marks a launch, so a harness without the label would be treated
   as a plain session: label every harness.

   What each vendor asks before it runs a project hook, for the report. Codex: it runs a project
   hook only for a trusted project and a trusted hook, so the human reviews it in Codex's `/hooks`
   the first time. Claude Code and Cursor: not verified. The expectation is that Claude Code runs a
   project's hooks once the folder is trusted at its own prompt and that Cursor runs a project hook
   from the project root, but no live session of either has been run; say that plainly in the
   report rather than claiming the guard works, and leave the live check to the verifier.

   Copilot CLI: checked live on 1.0.127 (2026-12-19). It reads `.github/hooks/*.json`, runs a
   `sessionStart` hook there, and adds the hook's output to the model's context only as JSON,
   `{"additionalContext": "..."}`; plain text on stdout is ignored, so `bare-guard.sh --vendor
   copilot` prints that form. Copilot loads repository hooks only from a folder the human trusts
   (a prompt, or `trustedFolders` in `~/.copilot/config.json`); in an untrusted folder it skips them
   with a warning, and the constitution's line is then the only guard. Not checked: later Copilot
   versions, and the guard's own text through Copilot (the check used a stand-in hook with the same
   shape, in a scratch folder).

   OpenCode has the line alone (rule 14), and the report says so rather than faking a hook: its
   `session.created` event cannot add context to the session, and ynh runs its session-start hooks
   itself, so there is nothing to run in a plain OpenCode session. The doctor names OpenCode, and
   any other vendor with no project-level hook, and does not count it as missing.
9. Commit: `git add -A && git commit -m "feat: the <name> Wheelhouse"`. The tree must be clean
   before Beads starts.

## 4. Work and memory

Memory follows the choice in question 11. With Beads memory, do steps 1 and 4 only: memory is in the
same database as the work graph, so there is no `ynm init`, no `ynm client install ynh`, no ynm
config and no ynm push sync.

1. **Beads:** `bd init --skip-agents --non-interactive --role maintainer --prefix <name>`. Always
   non-interactive: in a terminal `bd init` asks questions. Always `--skip-agents`: without it, Beads
   writes its own skill, hooks and AGENTS.md block telling agents to keep memory in Beads. It
   commits what it creates.
2. **ynm** (ynm memory only)**:** `ynm init` here (the distributed mount the seats share), then `ynm client install ynh`
   at the root (ynm's server, hooks and memory skill for the desk). Add
   `"sync": { "auto": true, "intervalMinutes": 5 }` to `.ynm/config.json` (ynm 0.5.0 or later), so
   memory syncs itself after a turn, as the work graph does after a write. For the prepared brief (the wake
   skill's "The prepared brief"; ynm 0.6.7 or later), also add
   `"context": { "tags": [{ "tag": "handoff", "limit": 1 }, { "tag": "kudos", "limit": "since-start" }] }` and
   `"dream": { "brief": { "qualifyTags": ["lesson", "feedback"] } }`, and make the desk's ynm hook
   `ynm hook session-start --namespace seat/<desk> --namespace common=15%`. This changes nothing until
   `wheelhouse.json` says `"wake": "brief"`, which stays unset here: the default is `full`. Commit
   `.ynm/config.json` (`git add -f`: `.ynm/` is excluded) and the desk's manifest.
3. **Push sync** (ynm memory only)**:** Beads points the git hooks at `.beads/hooks`, so `ynm init` can't add its
   pre-push sync. Ask the human to append, after the Beads block in `.beads/hooks/pre-push`:

   ```sh
   [ -n "$YNM_SYNC_IN_PROGRESS" ] || { command -v ynm >/dev/null 2>&1 && ynm sync --quiet || true; }
   ```

   A git hook runs on every push, so it is theirs to add; offer to do it only if they ask.
4. **Share the work graph** through the same repository (question 7). `git push` doesn't carry
   it. If the repository has a remote (`git remote get-url origin`):

   ```bash
   bd dolt remote add origin <url> --allow-git-origin
   bd config set dolt.auto-push true
   git add .beads/config.yaml && git commit -m "chore: share the work graph through origin"
   ```

   With auto-push on, the graph pushes itself after each write. A scheduled push is an accepted
   alternative: keep `dolt.auto-push` off (`bd config set dolt.auto-push false`) and have a standing
   seat or a timer run `bd dolt push` on a schedule (the `patrol-watch` skill is such a timer: it runs the work-graph skill's `bd-push.sh` every tick), at the cost that the remote lags the local graph
   between pushes. The doctor accepts either. The wake of a crew seat or the desk runs `bd sync`
   (and `ynm sync` with ynm memory), so it starts current; a worker's wake leaves `bd sync` out (the
   patrol's push keeps the remote current; `--sync` puts it back) and still runs `ynm sync`. Every
   seat's session-end hook pushes the stores (with `patrol_pushes_work` set in `wheelhouse.json`, the memory only: the patrol pushes the work graph). With Beads memory that is one store, so the one `bd sync` and push carry both. The first push (`git push -u origin main`, then
   `bd dolt push`) publishes the Wheelhouse, so don't run it: offer to, in the report, and run it
   when the human says yes. If there is no remote yet, say in the report to do this once
   there is one.

## 5. Seats and checks

1. Add any first seats the human named with the `add-seat` skill. Each seat's first session is its
   birth (the `birth` skill), where it writes who it is: leave that to the seat.
2. Run the `doctor` skill and fix what it reports, asking first as it says.
3. Tell the human the desk applies merged changes with the `refresh` skill after they pull: it
   reinstalls the seats the diff touches, prints each `ynh trust accept local/<seat>` for them to run (it asks ynh which seats are no longer trusted),
   accepts itself the seats whose instructions or skills alone changed, from a clean `origin/main` (`refresh_accept`), and
   lists the seats to restart. It is the desk's alone; no other seat is told to run it.

4. **Telemetry, only when the human said yes to question 12** (and again later, whenever they ask to
   add it: the same steps work in a Wheelhouse made before). It is the `create-wheelhouse` skill's
   `scripts/telemetry.sh`, run where ynh installed it:
   1. `telemetry.sh init --dir <the Wheelhouse>` (with `--port` or `--spool` when the human names
      them). It picks a free port, creates the relay's HMAC key (32 random bytes, mode 0600, in a
      private folder under `$YNH_HOME`, outside the spool and outside the repository: it refuses a key
      path in either) and records only the port, and a spool that isn't the default, under
      `telemetry` in `wheelhouse.json`. The key is never printed, committed or put in a bead or memory.
      Commit `wheelhouse.json` with the rest.
   2. Give the human, to run themselves: `telemetry.sh start --dir <the Wheelhouse>` (the relay runs in
      the foreground, in their terminal, tmux or launchd; `telemetry.sh stop` ends it), and either
      `export YNH_TELEMETRY_RELAY_ENDPOINT=$(telemetry.sh endpoint --dir <the Wheelhouse>)` for the
      shell that starts the seats, or `telemetry.sh configure-ynh --dir <the Wheelhouse>`, which sets
      `telemetry_relay_endpoint` in their `~/.ynh/config.json` for every harness on the machine (as
      the report says, you never edit that file for them). `telemetry.sh show` says whether it is up.

   With no ynr, or a no, none of this runs and the Wheelhouse is exactly what it would have been.

Don't add a remote, push or publish unless asked.

## 6. Report

Seats ask for their repositories' folders (`workspace`), and ynh grants them only when the human
says so, in one of two ways. Explain both and leave the choice to them: `ynh trust accept local/<command>`
for each seat, after `ynh trust show local/<command>` lists what it asks for, which they repeat whenever
anything the digest covers changes (a seat's folders, sensors, hooks, MCP servers in any profile, launch
focus or delegate focuses); or `workspace_roots` in their own `~/.ynh/config.json`, naming the folder
the repositories live in, which grants any local harness's folders under it from then on. Never
edit `~/.ynh/config.json` or run `ynh trust accept` for them.

Lead with what was made and where. Then the layers as built, the default human (and that anyone
can name themselves at the desk, "it's me, <name>", to get an inbox of their own), the desk and the seats and how to start each, with the session name
(`<desk> --name=<desk>` for the desk, `<command> --name=<wheelhouse>-<command>` for a seat, and
`<command> --focus <order> --name=<wheelhouse>-<command>` for a standing order; the name is Claude's
flag, so on another vendor leave it off; once installed with `ynh install ./harnesses/<command>`), what the human still has to
do (with ynm memory, the push hook; a remote, the first push of the work graph, and granting each seat's
workspace folders), how to join from another machine,
and, when the human said yes to telemetry, what they still have to do for it: run `telemetry.sh start` in the terminal, tmux or launchd that should keep the relay up, and either export `YNH_TELEMETRY_RELAY_ENDPOINT` for the shell that starts the seats or run `telemetry.sh configure-ynh` (the key is never shown; say where its file is); with no ynr, say in one line that telemetry was skipped for that reason and that it can be added later,
and the doctor's verdict, saying whether any fix was needed to reach it (none, when the layout passed as written). To join from another machine: `git clone` the repository, then
`bd bootstrap` (the work graph, and its remote, which carries Beads memory too), `git config
core.hooksPath .beads/hooks` (the push hooks), and, with ynm memory, `ynm sync` (the memory) and
`ynm client install ynh` if this machine hasn't yet, and
`ynh install ./harnesses/<command>` for each seat run there. End by offering the first role of the starter
team, one seat at a time, with the `add-seat` skill.
