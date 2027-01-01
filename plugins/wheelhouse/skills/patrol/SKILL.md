---
name: patrol
description: Patrol a Wheelhouse's repositories - pull requests, issues and CI - with its patrol script, which compares them with the last patrol and prints only what changed (merged, closed, draft or ready, retargeted, conflicting, new, CI red or green again), so a CI-watcher seat on a 5-minute timer is woken only when there's news. Use when asked to patrol, to watch pull requests or CI, to report what changed since last time, or to set up a patrol timer.
allowed-tools: Bash Read
permissions:
  - network
---

# Patrol

Watching is a script's job, not a model's. `<skills>/patrol/scripts/patrol.sh` reads each repository's open and
recently updated closed pull requests and issues, and its CI, with `gh`; compares them with the snapshot
the last patrol left; prints what changed as a JSON list; and saves the new snapshot. It costs
`gh` calls and no tokens, so it can run every 5 minutes, and a seat is woken only when the
list isn't empty.

Run it from the Wheelhouse root, where ynh installed it (it finds its two `.jq` files beside itself);
`<skills>` is the folder that holds the skill folders (see "Where the scripts are"):

```bash
bash <skills>/patrol/scripts/patrol.sh
```

## Where the scripts are

The plugin's scripts are not copied into the Wheelhouse: they run where ynh installed them, in the `scripts/` folder
of the skill that owns each. `<skills>` below is the folder that holds the skill folders, the parent of this
skill's base directory (the wake skill says more). Run them from the Wheelhouse's root.

## What it reads

- **Repositories:** each `--repo <owner/name>`; else `$WHEELHOUSE_REPOS` (space-separated); else
  the Wheelhouse's own GitHub remote and that of each checkout the constitution names under
  "What it reaches" as a relative path in backticks, such as `` `../api` ``.
- **Per repository:** every open pull request and issue, however old, and the most recently
  updated closed ones (`--limit`, default 30); one that was open at the last patrol and is in
  neither is viewed by itself, so its merge or close is not lost. For each: its state, draft, base branch, merge state and the CI on each open pull
  request's head; and the latest run of each workflow on the default branch. A pull request's checks
  are judged by the newest result of each (a status context, or a workflow's job for one event), so a
  run that a later one superseded does not keep it red. Where same-named results from different runs
  disagree, the patrol reads each run's event with `gh api`, since `push` and `pull_request` runs of a
  job are two checks.
- **The snapshot:** `.wheelhouse/patrol.json`, in a folder that ignores itself in git (so does a
  `--snapshot <file>` named in `.wheelhouse/`, or in a sub-folder of it), or `--snapshot <file>`
  elsewhere, such as a file in the seat's scratchpad. The first run only saves it and
  prints `[]`. A repository added later starts as a baseline too.

## What it prints

`[]` and exit 0 when nothing changed. Otherwise one object per change, `{kind, repo, number,
title, url}` plus what the kind needs:

| kind | when |
|---|---|
| `pr-opened` | a new pull request (`draft`, `base`) |
| `pr-merged` | merged, with `method`: `merge` (a merge commit) or `squash` (one parent; a rebase merge reads the same) |
| `pr-closed`, `pr-reopened` | closed unmerged, or opened again |
| `pr-draft`, `pr-ready` | moved to draft, or marked ready for review |
| `pr-retargeted` | its base branch changed (`from`, `to`) |
| `pr-dirty` | it now conflicts with its base (merge state `DIRTY`) |
| `pr-ci-red`, `pr-ci-green` | its checks failed, or passed again after failing |
| `pr-stalled` | a draft, green on CI, whose last commit is older than `--stale-after` minutes (default 30) and newer than its last review, or that has no review: nobody is looking at it (a commit's time is when it was committed, not pushed, so a commit made before a push can read as stalled or as already reviewed; close enough to prompt a look) |
| `issue-opened`, `issue-closed`, `issue-reopened` | an issue's state changed (`reason` on close) |
| `ci-red`, `ci-green` | the default branch's CI failed, or passed again (`branch` instead of `number`) |
| `pin-bump-due` | a harness manifest pins a GitHub repository to a release commit, and the repository has a newer release: `repo`, `pinned` (the commit), `pinned_tag`, `tag`, `commit`, `seats` (the desk is `desk`) and `manifests` (every one that holds the pin), `title` (the bump bead's title) and `url`; no `number`: see "Pin bumps" |
| `record-sensor-rose` | a record sensor's count rose since the last patrol (`sensor`, `from`, `to`, `lines`): see below |
| `bead-closed` | the patrol closed a bead whose pull request merged (`bead`, `pr`, `sha`, `holder` when it released a claim): see below |
| `ask-overdue` | an open ask between seats (`ask.sh show --all`) passed `--ask-overdue-after` (default 24h; `$WHEELHOUSE_ASK_OVERDUE_AFTER` sets it): `id`, `title`, `ask` (its kind), `askedBy`, `assignee`, `answered`, `age`. Reported once, never again while it stays open; an `ask:report` is never overdue. Read only where the Wheelhouse has `.beads/` and an `ask.sh` |
| `error` | `gh` couldn't read a repository (`detail`), or `ask.sh` failed (`source: "asks"`; its read is bounded by `WL_ASK_SECS`, default 90, the wake's bound too, because each of `ask.sh show`'s bd reads waits its turn in the bd queue before its own limit); exit 3 |

A repository `gh` can't read keeps its last snapshot, so what happened meanwhile is reported once
`gh` reads it again, never lost and never twice. `--dry-run` prints the changes without saving the
snapshot.

## Pin bumps

A Wheelhouse pins each seat's remote includes to a full commit, so a new release reaches a seat only through a pull request that moves the pin, and nothing else notices one is due. Every patrol reads the pins in the desk's `.agents/harness/plugin.json` and each seat's `harnesses/<command>/.agents/harness/plugin.json`: each `{git, ref}` include of a `https://github.com/<owner>/<name>` repository whose `ref` is a 40-hex commit. It reads each repository's tags once with `git ls-remote --tags`, whatever the number of seats pinning it (`patrol-pins.sh` does this job, and patrol.sh runs it). When the pinned commit is a release tag (`v1.2.3`, or `@scope/name@1.2.3`: a tag ending in `X.Y.Z`, never a pre-release with anything after it) and the repository has a newer release with the same prefix (so one package's releases don't count for another's), it prints one `pin-bump-due` for that include URL and pin, whatever seats and manifests hold it, naming the repository, the pinned commit and tag, and the newer tag.

- **Shown once.** The snapshot keeps what it reported (`pins_reported`: repository, pinned commit and tag), so the next patrol is quiet about it; a pin that is no longer due drops out, so it shows again if it comes due again. A `--dry-run` reports it and remembers nothing. The first patrol reports pins already behind, since a pin is a state, not a change.
- **Skipped.** An include pinned to a branch or a tag name, to a commit that is no release (a branch head: nothing here can order it against releases without a clone), or to a repository outside GitHub. A patrol is no judge of an exception, except one the Wheelhouse sets down (next item).
- **An exception that ends.** A Wheelhouse that pins a branch head on purpose, for a time, can say when that ends in its `wheelhouse.json`: `"pin_exceptions": {"<owner>/<name>": {"from": "0.6.0", "prefix": "v"}}`. Once the repository has a release with that tag `prefix` (default `v`; a package's family such as `@scope/name@`) at version `from` or above, a pin at a commit that is no release is reported as `pin-bump-due` too, with `pinned_tag` empty and `tag` the newest release of that family. The `prefix` must match the repository's own release tags: `v` for a repository tagged `v1.2.3`, but the wheelhouse plugin in eyelock/assistants is tagged `@eyelock-assistants/wheelhouse@0.6.0`, so its exception is `{"eyelock/assistants": {"from": "0.6.0", "prefix": "@eyelock-assistants/wheelhouse@"}}`. With no setting for the repository, the pin stays skipped.
- **A repository git can't read** is an `error`, once for the repository, exit 3; what was reported before keeps its place.

Filing the bead: the CI watcher files one bead for each `repo` and `tag` of the list (the `title` field is `Bump <owner>/<name> pin to <tag>`), not one for each seat or pin, labelled `repo:<the Wheelhouse's own repository>`, since the pull request that moves the pins is the Wheelhouse's own, and listing the `seats` and `manifests` of every entry for the repository in its description. It skips a repository and tag that already has an open bead (look with `bd list --status open --title-contains "Bump <owner>/<name> pin to"`: an open bump bead for the repository, whatever its tag, covers a newer tag until it closes, and its worker moves the pin to the latest). The worker opens the Wheelhouse's pull request that moves every `ref` it names, a human merges it, and the desk runs `refresh`.

## The record sensors

Every patrol that saves its snapshot also runs the plugin's record sensors (`sensors/run-record-sensors.sh`: stale claims, merged-not-closed beads, a ready verdict with no merge bead, a merge bead for a merged pull request, a finished milestone with no tag, scope added to an open milestone, a dead patrol, guard log lines, an issue in the next release with no bead, a ready bead `open-pr.sh` would refuse). Their counts go to `.wheelhouse/record-sensors.json` beside the snapshot, which the desk's wake reads, and a count that rose is a `record-sensor-rose` change. Report it to the desk with its `lines`, one line each; it gets no bead. A `bead-not-dispatchable` rise goes to the programme manager instead, who files the tracker item: `ask.sh open --to <its command> --kind request` with the `lines` (with no such seat, the desk). `--interval <minutes>` says how often the timer runs (default 5), so the `patrol-alive` sensor can tell a dead patrol; `--no-sensors` skips them, and a `--dry-run` never runs them. The sensors are found at `$WHEELHOUSE_SENSORS_DIR`, else in the plugin beside the skill (a checkout), else in ynh's clone of the plugin under `$YNH_HOME/cache` (default `~/.ynh`), at the commit the running seat's own installed record names for `plugins/wheelhouse`, else any other installed harness's record (an installed seat's run folder holds only the plugin's skills); where none exists the patrol says so on stderr and goes on.

## Close on merge

After the record sensors, a patrol that saves its snapshot runs `<skills>/patrol/scripts/close-merged.sh`, which closes each open bead whose `PR: <url>` note names a merged pull request, and each pull request's CI bead (label `source:ci`, `external_ref` that pull request) once it merges, with the reason "pull request merged at `<sha>` (`<url>`, `<time>`)". A merge releases the author's claim (decided 2026-11-21), so a held bead is released in its holder's name and the reason says so; it never uses `--force`. It leaves a review fix bead (its `external_ref` is a pull request and it has no `source:ci` label: the reviewer or its author closes it, as `seat-conduct`'s review-fix steps say), a bead blocked by an open bead (bd refuses that close), a human's inbox bead, an ask, a retro and a session bead, an open bead that is assigned but not claimed (bd refuses the close to anyone but its assignee, who closes it: a merge may not finish an acceptance bead), and a bead whose pull request is open or closed unmerged; the `merged-not-closed` sensor still counts what it leaves. A close bd refuses puts the claim back and is an `error` change. `--no-close` skips it and `--dry-run` never closes; run the script alone with `--dry-run` to see what it would close. It acts as `$WHEELHOUSE_CLOSE_ACTOR`, else `patrol`.

## Running it every 5 minutes

Pick one; the human chooses, since each runs on their machine or account:

- **In a running session,** with the vendor's background watch (in Claude Code, the Monitor
  tool), a loop that prints only news, so each change list is one event:

  ```bash
  while true; do
    out=$(bash <skills>/patrol/scripts/patrol.sh 2>&1)
    [ "$out" = "[]" ] || echo "$out"
    sleep 300
  done
  ```

- **cron, or launchd on a Mac,** waking the seat only when there's news. The timer peeks with
  `--dry-run`, and the seat's own patrol saves the snapshot:

  ```bash
  */5 * * * * cd <the Wheelhouse root> && [ "$(bash <skills>/patrol/scripts/patrol.sh --dry-run 2>/dev/null)" != "[]" ] && <command> --focus patrol
  ```

  In that line, `<skills>` stands for the absolute path of the CI watcher's skills folder (under ynh on Claude Code,
  `~/.ynh/run/<harness>/.claude/skills`), since a timer has no session to name it.
  On a Mac, a launchd agent with `StartInterval` 300 runs the same command line.
- **A scheduled routine** in the vendor's cloud, where one exists, running the seat's patrol
  focus every 5 minutes. It needs the repositories and `gh` there, and acts only on a non-empty
  list.

## Acting on the list

Report each change to the desk as an ask: `bash <skills>/work-graph/scripts/ask.sh open --to desk --kind report --title "<the changes>" --from <you>` (a report needs no answer and blocks nothing; it is a ynm note in the desk's namespace, not a bead, and the desk retires it once it has relayed or acted on it), one line each (a `pr-stalled` one means the desk should send that pull request to review, and gets no bead), naming the pull request or issue by its short form
as a Markdown link (`[api #12](https://github.com/<owner>/api/pull/12)`), and say how a merged
one was merged. The humans don't announce merges; the patrol does. File work for what needs it as
the CI watcher's charter says (a red CI, a conflicting pull request, a pin bump due: see "Pin bumps"), skipping what an open bead
already covers. An `error` is reported too: a patrol that can't see is not a quiet one.
