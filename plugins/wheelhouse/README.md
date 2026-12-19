# wheelhouse

A Wheelhouse is a bespoke set of named agents for one space, such as developing a set of tools or
running your day. The pattern comes from Steve Yegge's
[The Shape of Things to Come](https://yegge.ai/essays/the-shape-of-things-to-come/), built here
from parts that work on any vendor:

| Layer | Built with |
|---|---|
| Seats: named roles, each with only the tools its job needs | [ynh](https://github.com/eyelock/ynh) harnesses, one per seat |
| The desk: the seat you talk to | the Wheelhouse repository's own harness, delegating to the seats |
| Work: tasks, dependencies, claims, an honest record | [Beads](https://github.com/steveyegge/beads), one graph per Wheelhouse |
| Memory: facts, handoff notes, what happened | [ynm](https://github.com/eyelock/ynm) |
| Models: what each seat starts on | the roster, by vendor-agnostic tier (`fast`, `balanced`, `deep`) with per-vendor overrides, applied at launch with `--model` or the Agent tool's `model` |
| Who's who | a `roster` skill in the Wheelhouse repository: its naming pools, the seats, and the humans who work with it, one of them the default human |
| The humans' inbox | beads assigned to a human and notes left for them in ynm, through the `work-graph` skill's `inbox.sh`, shown at the desk's wake |
| Shared helpers | `skills/work-graph/scripts/wheelhouse-lib.sh`: the one place the scripts' common helpers live (`limited`, `die`, `need`, the `bd` envelope, the roster path, backend detection, the seat tests, the model tiers, `WL_JQ_WAKERS`, the jq definitions that say who wakes whom), sourced by every script from beside itself or from the work-graph skill's `scripts/` folder (ynh delivers only skill folders, so the library rides in a skill every seat picks) |
| No copies | a Wheelhouse keeps none of these scripts: seats run them where ynh installed them, in the `scripts/` folder of the skill that owns each; `create-wheelhouse` and `refresh` copy nothing, and the hooks find `wake.sh` through the vendor's plugin root (the `wake` skill's "The hook command") |

## Skills

| Skill | Use it to |
|---|---|
| `create-wheelhouse` | start a Wheelhouse: its constitution, roster, desk, work graph and memory, and, if asked and `ynr` is installed, an optional telemetry relay (`telemetry.sh`) |
| `add-seat` | add a named seat: its harness, charter, standing orders, model and roster entry; one seat at a time, each a trial on a branch with a draft pull request until the human makes it official or drops it (a throwaway sandbox the human names as one skips the trial); a seat other than the desk picks the wheelhouse skills, leaving `refresh` out; the starter team's roles are offered one at a time: designer, reviewer, dispatcher, CI watcher, releaser, an optional programme manager, an optional verifier, workers and optional specialist workers; `<skills>/add-seat/scripts/model.sh` resolves the model a seat launches with, and `<skills>/add-seat/scripts/waker.sh` finds the seat that wakes it (the desk, or the dispatcher for a worker) and writes its `delegates_to` entry |
| `report` | the standard report, built only from the record: what needs a human, what is blocked, what has stalled, the pull requests in play and what is done (`report.sh`, with `--map` for the initiative map and `--stalls` for the hourly check), and the initiative map (`initiatives.sh`: each open epic with its goal, stage and beads done of total, and `resolve <bead>` to name a bead with its initiative) |
| `work-graph` | find, claim, break down and close work in Beads, as a named seat; ask a human for what only a human can do (a merge, a decision, a credential) with a bead in their inbox, labelled with the repository it touches; give them reports to read, listed last; and leave them notes; read and write seat and human memory through the `work-graph` skill's `memory.sh`, over ynm or Beads as `wheelhouse.json` says; link every build bead to its tracker item (GitHub issue, JIRA key, other) as the Wheelhouse's `tracker.json` says, and read its release from the item; open draft pull requests with `<skills>/work-graph/scripts/open-pr.sh`, which sets the release and the closing link and refuses a bead with no tracker item; and, for the reviewer after a ready verdict, `<skills>/work-graph/scripts/ready-for-merge.sh`, which sets the merge label, takes the pull request out of draft and writes the verdict as a `review <sha7> ✅ merge:<method>` note on the work bead (no merge bead is filed: `inbox.sh show` lists it under "Ready to merge"); and, optionally on a schedule, `<skills>/work-graph/scripts/bd-push.sh`, which pushes the work graph to its Dolt remote, bounded and never failing a wake |
| `retro` | a seat's side of the fortnightly retro cycle: the scripted health check (`retro/scripts/health.sh`), two rounds of written questions on its retro bead, one reflection, tidying its own memory, and asking for a 1:1; needs a seat with `"role": "coach"` in the roster and ynm memory |
| `coach` | the coach's side of the cycle: file the cycle's beads and go-ahead, open each seat's retro, ask and follow up, review, close what was not taken, and gather the reflections into a report; needs a seat with `"role": "coach"` in the roster, ynm memory, and a constitution that names the forced reassignment of a gone seat's retro bead as sanctioned |
| `handoff` | end a session by writing your own notes and asking to restart, and pick up from them |
| `kudos` | pass praise on to a seat, with no work attached, and read it when the seat wakes |
| `birth` | a seat's first session: read its charter, meet the team, write who it is in its own words |
| `wake` | start every session with purpose: identity, mandate, handoff notes, Kudos, record and waiting work; the desk's wake opens with the humans' inbox |
| `worktrees` | make, find and remove a seat's git worktrees where the Wheelhouse's `worktrees.json` says (`{repo}/.worktrees/{seat}/{branch}` in ynw; the scratchpad when there is no policy), with `<skills>/worktrees/scripts/worktree.sh`: `add` prints the path and notes it on the bead, `list` shows seat, repo, branch and bead and flags the stale, `remove` refuses force, a path outside the layout and uncommitted work |
| `patrol` | diff the Wheelhouse's pull requests, issues and CI against the last patrol and print only what changed, so a CI watcher on a 5-minute timer wakes only for news |
| `patrol-watch` | arm the patrol as a 5-minute background watch (Claude Code's Monitor) that prints only changes, pushes the work graph each tick with `bd-push.sh`, and prints a `push timeout:` or `push failed:` line once for each run of failures |
| `refresh` | the desk's, after a pull: map the git diff to the `ynh install`s, the `ynh trust accept local/<seat>` for each seat ynh no longer counts as trusted, and the restarts it needs, run the safe steps and the doctor, and report any seat not installed or born |
| `comms` | talk to the humans: never name one in anything written, ask decisions through the question tool with options, one question at a time, a synopsis beside every bead id, post bodies from a file and never an unquoted heredoc, the outcome first |
| `seat-conduct` | the conduct every seat shares, held once: words for people and the byline, never changing a shared checkout, acting in the work graph, handing a bead back and asking another seat or a human, a review fix on your own pull request, outward actions and the freezes that stop them, and retro beads. Every seat loads it; a charter names it in one line and repeats none of it |
| `worker-conduct` | how a seat that builds a bead into a handover shares its work: the draft pull request through `open-pr.sh` (or uncommitted changes), keeping a build bead open until it merges, ending a headless run with a report to the desk, and asks. Loaded by workers and any seat that builds a bead, beside `seat-conduct` |
| `doctor` | check ynm and Beads are set up right for a Wheelhouse, and the humans: one default human, the inbox script, no bead assigned to anyone outside the roster and the seats on trial (a harness on the checked-out branch), a model for every seat, every seat has an entry in its waker's `delegates_to` and every entry names a roster seat, and, when a Wheelhouse opted in to telemetry, its relay, key file, ynr and ynh endpoint |
| `vet-skill` | vet and pin a skill someone else wrote before a seat includes it: publisher and license, every file read, a SkillSpector scan of the folder as included, a full commit SHA, a `pinned-skills.md` record; and the one-finding exception rule, accepted only by a human in their own message and never granted by a worker |
| `wheelhouse-scripts` | the Wheelhouse's own rules for the plugin's shell scripts: one job per script, a size SkillSpector parses whole, source `wheelhouse-lib.sh`, a time limit (`limited`) on every outside call, and no temp files outside the repository; for general bash it points to the vetted `shellcheck-configuration` skill |
| `diataxis` | write, restructure and review documentation with the Diataxis framework: tutorials, how-to guides, reference and explanation, each page exactly one kind; the framework text (Daniele Procida, CC-BY-SA 4.0) is pinned in the skill's `references/` |
| `docs-conventions` | the house rules for documentation beside Diataxis: the main text is the working path, everything off it is a labelled panel (Note, Tip, Watch out, Danger, Known issue, Early access, Differs by version or vendor) sorted by the reader's question, terms said in words and linked on first use, reference pages facts only, no invented reasons; Early access is decided only by the roadmap's owner |

## Guards

`hooks/guard.sh` is the plugin's one `before_tool` hook (matched to `Bash`, to `Edit`, `Write` and the like, and to GitHub's MCP tools, whose names carry a `plugin_<harness>_` prefix when a seat declares the server). It reads the tool call on stdin, runs each guard over it, and stops at the first that objects, with a message that says what to do instead. It is one self-contained file because ynh copies only the file a hook command names, so it reads `wheelhouse.json` itself rather than sourcing `wheelhouse-lib.sh`. Guards catch mistakes: a command wrapped in a script or `bash -c` passes them.

- **Seat and root.** The seat is the `seat` run label (`YNH_LABELS=seat:<command>`), so every seat's manifest needs `"labels": {"seat": "<command>"}`. The Wheelhouse's root is `$WHEELHOUSE_ROOT`, else the nearest folder at or above `ynh info local/<seat>`'s harness path that holds `wheelhouse.json` or `.beads` (the desk's harness is the Wheelhouse root itself, a seat's is `harnesses/<seat>`), else the session's folder if it holds `wheelhouse.json`. With no `jq` it allows the call and says so.
- **Modes.** `guards.mode` in `wheelhouse.json` is `block` (the default: the hook exits 2 and the call does not run) or `log` (the call runs, the message is printed and one line, `<UTC time> <seat> <guard> <command>`, is appended to `.wheelhouse/guard.log`, which the `guard-log` sensor counts). `guards.overrides` sets one guard to `log`. A missing or unreadable `wheelhouse.json` means `block`, but only for a call a guard objects to.
- **`shared-checkout`.** In a path listed in `shared_checkouts`: `git switch`, `checkout`, `commit`, `reset`, `pull`, `merge`, `rebase`, `cherry-pick`, `revert`, `am`, `restore` and `clean` (each commits or changes the checkout, which the conduct rules forbid), a worktree placed inside it, and `Edit` or `Write` into it are refused. `git stash` is refused anywhere. `git worktree prune`, `move`, `lock`, `repair` and `remove --force` are refused for a shared checkout or any worktree of its repository. A branch created in that repository whose name lacks `<seat>/` is refused, by `branch`, `worktree add -b` or a `git fetch` that names a local branch as its destination (`pull/1/head:other/x`). Quoted text is never read as a command: `bd comment x "never run git stash"` runs. `git show`, `diff`, `log` and `worktree add` or `remove` for a path outside the shared checkouts run. The guard reads `git -C <path>` and a leading `cd <path> &&`, not the session's folder.
- **`outward`.** A seat never merges, releases, tags or publishes. Refused: `gh pr merge`, `gh release create`, a `git push` of a tag (`--tags`, `--follow-tags`, `tag <name>`, `refs/tags/...`, or a bare name that is a tag in the local repository, such as `git push origin v1.2.3`), a `git push` to a branch listed in `protected_branches` in `wheelhouse.json` (by name, by a source:destination pair, as a delete, with `--all` or `--mirror`, or bare from a protected branch; `HEAD` and `@` as the destination are read as the current branch), and a package publish (`npm`, `pnpm`, `yarn npm`, `cargo`, `uv` or `poetry publish`, `twine upload`, `gem push`). It also matches GitHub's MCP tools, whatever `plugin_<harness>_` prefix the name carries: `merge_pull_request` is always refused, and `push_files`, `create_or_update_file` and `delete_file` are refused for a protected branch or with no branch named. A push to the seat's own branch runs. With no `protected_branches` entry, only the tag, merge, release and publish checks apply. Each message says to open a draft pull request and ask for the merge through the inbox. `guards.overrides` uses the key `outward` to set this guard to `log`. It reads the command line only: a command wrapped in a script or `bash -c` passes, so the real boundary is a GitHub ruleset.

Adding the hook changes each including seat's trust digest, so every seat needs `ynh trust accept` once; later edits to `guard.sh`'s body do not.

## Record sensors

Eight advisory sensors under `sensors/record/` count what the Wheelhouse's own record gets wrong, each a plain-bash script that runs without ynh in the Wheelhouse's root, prints one line per item and exits 1 when there is any (3 when it could not read what it counts):

| Sensor | Counts |
|---|---|
| `stale-claims` | in-progress beads whose lease has lapsed and that no open pull request is waiting on |
| `merged-not-closed` | open beads whose `PR: <url>` note names a merged pull request |
| `ready-without-ask` | pull requests out of draft whose review holds `✅ ready to merge`, with neither an open merge bead (label `inbox:merge`) nor a work bead whose latest review note is `review <sha7> ✅ merge:<method>` |
| `ask-for-merged` | open merge beads whose pull request is merged or closed |
| `finished-uncut` | open milestones with nothing open, a closed issue and no tag for their version |
| `scope-after-open` | issues put into an open milestone on a later day than it was created (from the repository's issue events, last 100) |
| `patrol-alive` | 1 when `.wheelhouse/patrol.json` is older than twice its `interval_minutes` |
| `guard-log` | lines in `.wheelhouse/guard.log` (`$WHEELHOUSE_GUARD_LOG`), each starting with its UTC time, newer than the patrol's last run |

They have no ratchet. `sensors/run-record-sensors.sh`, run by the patrol, keeps each count in `.wheelhouse/record-sensors.json` beside the patrol's snapshot, and a count that rose since its last run is a `record-sensor-rose` change in the patrol's output. The desk's wake prints one line per sensor above zero. **Including the plugin brings them.** The plugin's manifest declares all eight, and a sensor travels with an include unless the include sets `"sensors": false`, so every seat that includes the plugin carries them, the desk too (`pick` does not drop them). That is intended. Two things follow: each seat's trust digest changes when the plugin updates, so every seat needs `ynh trust accept` once; and `ynh check` on a seat runs them under `ynh check <seat> --only <name>`, reading the work graph and GitHub across the repositories. ynh keeps the plugin's own files, the sensors included, in its clone under `$YNH_HOME/cache` (default `~/.ynh`), and copies only the skills into a seat's run folder. So an installed patrol looks in three places, in order: `$WHEELHOUSE_SENSORS_DIR`; the plugin beside the skill (a checkout); then the cache clone at the commit the running seat's own installed record (`$YNH_HOME/installed/*.json`) names for `plugins/wheelhouse`, and only then any other installed harness's record whose clone matches its sha. An empty or runner-less sensors folder at an earlier place falls through to the next. Set `WHEELHOUSE_SENSORS_DIR` to point it elsewhere. They read the work graph and GitHub, so run them where the patrol runs, not in GitHub's CI. The repositories come from `$WHEELHOUSE_REPOS` or the checkouts `AGENTS.md` names under "What it reaches".

## Setting up

Needs `ynh`, Beads 1.3.0 or later (`brew install beads`; the `doctor` fails on an older `bd`, as `bd update --if-assignee` and `--if-status` arrived in 1.3.0) and, when memory is in ynm, `ynm` (`brew install eyelock/tap/ynh eyelock/tap/ynm`). `create-wheelhouse` asks where Agent Tasks (Beads) and Agent Memory (ynm or Beads) live, and records the answer in `wheelhouse.json`. Telemetry is optional: it needs `ynr` (a Wheelhouse without it is made exactly as before), and `create-wheelhouse`'s `telemetry.sh` sets up the relay's key and spool and tells the human how to start it.

- Start Beads with `bd init --skip-agents --non-interactive --role maintainer`. In a terminal,
  `bd init` otherwise asks questions. Without `--skip-agents`, Beads writes its own agent
  setup, which tells agents to keep memory in `bd remember` instead of through the `work-graph` skill's `memory.sh`. `bd init` also commits the
  files it finds, so run it in a clean tree.
- With ynm memory, run `ynm init` in the Wheelhouse repository, and `ynm client install ynh` in each harness folder. With Beads memory, skip this and the next step.
- Beads takes over the repository's git hooks, so `ynm init` can't add its pre-push sync. Append
  `ynm sync` to `.beads/hooks/pre-push`, after the Beads block; the `doctor` skill prints the line.
- `.claude/settings.json` can't be changed from inside a Claude Code session, so remove any Beads
  hook there yourself.

Run the `doctor` skill to check all of this.

## Rule sensors

The plugin declares ten `command` sensors in `.agents/harness/plugin.json`, nine blocking and one advisory (`guards-not-relaxed`), one script each under `sensors/rules/`. They are plain bash and `jq`, run in the root of a Wheelhouse repository (the tree under test), read nothing from ynh and print one line per violation, exiting 1 if there is any. Each has a fixture built to trip it under `sensors/fixtures/<name>/`, and `sensors/fixtures/clean/` is a Wheelhouse that passes all ten.

| Sensor | Fails when |
|---|---|
| `includes-pinned` | A git include (or delegate) in any seat's manifest has no `ref`. An include of a path in the same repository is not a git include here |
| `references-exist` | The constitution or a charter names a path, skill or seat that is not there: a path in backticks, "the X skill", `seat/X`, `--actor X` or `--seat X` |
| `roster-consistent` | The roster, the `harnesses/` folders, the desk's delegates and the charters' headings, identity lines and bylines disagree on who the seats are; a seat is not started by its own name; or the roster has no default human or more than one |
| `no-forked-scripts` | The Wheelhouse keeps a copy of a plugin script in its `scripts/`, or a seat's session-start hook runs a `wake.sh` other than the installed wake skill's, which skips the session hold |
| `work-in-beads` | The Wheelhouse has no `.beads/`, or carries Beads' own agent setup |
| `seat-skills-match-role` | A seat's manifest `pick`s a skill that the roster's `skills` list for its group (desk, crew, standing, workers) does not name, nor the seat's own `skills` in its roster entry. A group with no list is not checked |
| `facts-single-source` | The constitution or a charter restates the sanctioned `--force` cases that `wheelhouse.json` holds in `sanctioned_force`: a count of them ("one of the two sanctioned uses") or the wording of a case (its `on` text). Nothing else in `wheelhouse.json` is read yet |
| `charter-dupes` | A sentence of 60 characters or more is held by two or more charters, or by a charter and a skill (the plugin's own or the Wheelhouse's `skills/`), so a rule has been copied instead of pointed at. A charter's title, "You are" line, **Mandate:**, **You may:** and **You may not:** paragraphs and its pointer line to the conduct skills are not counted, nor two skills sharing a sentence, nor the constitution. The conduct skills are `conduct_skills` in `wheelhouse.json` (default `seat-conduct` and `worker-conduct`) |
| `prose-budget` | The constitution has more words than `budgets.constitution_words`, or a charter more than `budgets.charter_words`, in `wheelhouse.json`. A budget not set is not checked. Declared with `ratchet: count` |
| `guards-not-relaxed` | `guards.mode` is `log`, or `guards.overrides` puts a guard in `log`. **Advisory**: it reports a guard left relaxed and does not block, as a Wheelhouse starts its guards in `log` |

`roster-consistent`, `no-forked-scripts` and `work-in-beads` wrap the doctor's checks (`skills/doctor/scripts/static-checks.sh`), which moved behind the sensors and were not rewritten. To adopt them, include the plugin in the Wheelhouse's desk and run `ynh check <desk> --calibrate`, then `ynh check <desk>` in CI. A `pick` include of the plugin still carries all its sensors and its hooks (it is the `pick` that narrows skills only), so an include that must not carry the sensors needs `"sensors": false`.
