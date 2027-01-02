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
| Shared helpers | `skills/work-graph/scripts/wheelhouse-lib.sh`: the one place the scripts' common helpers live (`limited`, `die`, `need`, the `bd` envelope, the roster path, backend detection, the seat tests, the model tiers), sourced by every script from beside itself or from the work-graph skill's `scripts/` folder (ynh delivers only skill folders, so the library rides in a skill every seat picks) |
| No copies | a Wheelhouse keeps none of these scripts: seats run them where ynh installed them, in the `scripts/` folder of the skill that owns each; `create-wheelhouse` and `refresh` copy nothing, and the hooks find `wake.sh` through the vendor's plugin root (the `wake` skill's "The hook command") |

## Skills

| Skill | Use it to |
|---|---|
| `create-wheelhouse` | start a Wheelhouse: its constitution, roster, desk, work graph and memory, and, if asked and `ynr` is installed, an optional telemetry relay (`telemetry.sh`) |
| `add-seat` | add a named seat: its harness, charter, standing orders, model and roster entry; one seat at a time, each a trial on a branch with a draft pull request until the human makes it official or drops it (a throwaway sandbox the human names as one skips the trial); a seat other than the desk picks the wheelhouse skills, leaving `refresh` out; the starter team's roles are offered one at a time: designer, reviewer, dispatcher, CI watcher, releaser, an optional programme manager, an optional verifier, workers and optional specialist workers; `<skills>/add-seat/scripts/model.sh` resolves the model a seat launches with |
| `work-graph` | find, claim, break down and close work in Beads, as a named seat; ask a human for what only a human can do (a merge, a decision, a credential) with a bead in their inbox, labelled with the repository it touches; give them reports to read, listed last; and leave them notes; read and write seat and human memory through the `work-graph` skill's `memory.sh`, over ynm or Beads as `wheelhouse.json` says; link every build bead to its tracker item (GitHub issue, JIRA key, other) as the Wheelhouse's `tracker.json` says, and read its release from the item; open draft pull requests with `<skills>/work-graph/scripts/open-pr.sh`, which sets the release and the closing link and refuses a bead with no tracker item |
| `handoff` | end a session by writing your own notes and asking to restart, and pick up from them |
| `kudos` | pass praise on to a seat, with no work attached, and read it when the seat wakes |
| `birth` | a seat's first session: read its charter, meet the team, write who it is in its own words |
| `wake` | start every session with purpose: identity, mandate, handoff notes, Kudos, record and waiting work; the desk's wake opens with the humans' inbox |
| `worktrees` | make, find and remove a seat's git worktrees where the Wheelhouse's `worktrees.json` says (`{repo}/.worktrees/{seat}/{branch}` in ynw; the scratchpad when there is no policy), with `<skills>/worktrees/scripts/worktree.sh`: `add` prints the path and notes it on the bead, `list` shows seat, repo, branch and bead and flags the stale, `remove` refuses force, a path outside the layout and uncommitted work |
| `patrol` | diff the Wheelhouse's pull requests, issues and CI against the last patrol and print only what changed, so a CI watcher on a 5-minute timer wakes only for news |
| `refresh` | the desk's, after a pull: map the git diff to the `ynh install`s, the `ynh trust accept local/<seat>` for each seat ynh no longer counts as trusted, the `ynh install --trust` it runs itself for a seat whose content alone changed (from a clean `origin/main` only; `refresh_accept` in `wheelhouse.json`), and the restarts it needs, run the safe steps and the doctor, and report any seat not installed or born |
| `comms` | talk to the humans: never name one in anything written, ask decisions through the question tool with options, one question at a time, a synopsis beside every bead id, post bodies from a file and never an unquoted heredoc, the outcome first |
| `doctor` | check ynm and Beads are set up right for a Wheelhouse, and the humans: one default human, the inbox script, no bead assigned to anyone outside the roster and the seats on trial (a harness on the checked-out branch), a model for every seat, and, when a Wheelhouse opted in to telemetry, its relay, key file, ynr and ynh endpoint |
| `vet-skill` | vet and pin a skill someone else wrote before a seat includes it: publisher and license, every file read, a SkillSpector scan of the folder as included, a full commit SHA, a `pinned-skills.md` record; and the one-finding exception rule, accepted only by a human in their own message and never granted by a worker |
| `wheelhouse-scripts` | the Wheelhouse's own rules for the plugin's shell scripts: one job per script, a size SkillSpector parses whole, source `wheelhouse-lib.sh`, a time limit (`limited`) on every outside call, and no temp files outside the repository; for general bash it points to the vetted `shellcheck-configuration` skill |
| `diataxis` | write, restructure and review documentation with the Diataxis framework: tutorials, how-to guides, reference and explanation, each page exactly one kind; the framework text (Daniele Procida, CC-BY-SA 4.0) is pinned in the skill's `references/` |
| `docs-conventions` | the house rules for documentation beside Diataxis: the main text is the working path, everything off it is a labelled panel (Note, Tip, Watch out, Danger, Known issue, Early access, Differs by version or vendor) sorted by the reader's question, terms said in words and linked on first use, reference pages facts only, no invented reasons; Early access is decided only by the roadmap's owner |

## Record sensors

Eight advisory sensors under `sensors/record/` count what the Wheelhouse's own record gets wrong, each a plain-bash script that runs without ynh in the Wheelhouse's root, prints one line per item and exits 1 when there is any (3 when it could not read what it counts):

| Sensor | Counts |
|---|---|
| `stale-claims` | in-progress beads whose lease has lapsed and that no open pull request is waiting on |
| `merged-not-closed` | open beads whose `PR: <url>` note names a merged pull request |
| `ready-without-ask` | pull requests out of draft whose review holds `✅ ready to merge`, with no open merge bead (label `inbox:merge`) |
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
- With ynm memory (0.8.0 or later), run `ynm init --no-clients` in the Wheelhouse repository (without the flag ynm also registers a server and hooks of its own there, with no seat's settings), then `skills/add-seat/scripts/ynm-setup.sh` once for the desk (the root) and once for each seat (`--harness harnesses/<command>`). It installs ynm in the harness with exactly one session-start hook, loading that seat's own notes, `common`, the Wheelhouse's shared notes and the user's own (`@me`), and no other seat's, and setting the ynm server and hooks to save in the seat's namespace. It also pins a ynm include that has no `ref` to the commit of the installed ynm's release tag. Never run `ynm client install ynh` in a harness: the hook it writes loads every seat's notes. With Beads memory, skip this and the next step.
- Memory names carry the Wheelhouse's name, the desk's `labels.wheelhouse` (lowercase letters, digits, `.`, `_`, `-`): `wheelhouse/<name>/seat/<seat>`, `wheelhouse/<name>/human/<human>`, `wheelhouse/<name>/shared` and `wheelhouse/<name>/roadmap`, so two Wheelhouses may use one seat name. Every script builds them through `work-graph`'s `memory.sh` (`memory.sh namespace --seat <seat>` prints one). A desk with no name is an error, never another name.
- **A Wheelhouse made before 0.6.0** keeps its notes under `seat/<seat>` and `human/<human>` until they are moved. With the seats stopped and the memory stores backed up, run `ynm-setup.sh` for each harness, then the `ynm move` commands it prints (`memory.sh unmoved` lists them; without `--yes` each is a dry run), then `ynh update` and `ynh trust accept`. Until then the wake and `memory.sh` still read the project store's old notes and say so, the doctor reports them as an error, and a session start does not load them. The personal store holds every Wheelhouse's notes, so check no other one has a seat of the same name before moving. Shared facts and events under the Wheelhouse's name alone (`<name>`), and those already in `common`, are still read; the first are marked as old and move with the rest.
- Beads takes over the repository's git hooks, so `ynm init --no-clients` can't add its pre-push sync. Append
  `ynm sync` to `.beads/hooks/pre-push`, after the Beads block; the `doctor` skill prints the line.
- `.claude/settings.json` can't be changed from inside a Claude Code session, so remove any Beads
  hook there yourself.

Run the `doctor` skill to check all of this.

## Rule sensors

The plugin declares ten `command` sensors in `.agents/harness/plugin.json`, nine blocking and one advisory (`guards-not-relaxed`), one script each under `sensors/rules/`. They are plain bash and `jq` (`memory-isolation` also runs `git` and `ynm`), run in the root of a Wheelhouse repository (the tree under test), read nothing from ynh and print one line per violation, exiting 1 if there is any. Each has a fixture built to trip it under `sensors/fixtures/<name>/`, and `sensors/fixtures/clean/` is a Wheelhouse that passes all ten.

| Sensor | Fails when |
|---|---|
| `includes-pinned` | A git include (or delegate) in any seat's manifest has no `ref`. An include of a path in the same repository is not a git include here |
| `references-exist` | The constitution or a charter names a path, skill or seat that is not there: a path in backticks, "the X skill", `seat/X`, `--actor X` or `--seat X` |
| `roster-consistent` | The roster, the `harnesses/` folders, the desk's delegates and the charters' headings, identity lines and bylines disagree on who the seats are; a seat is not started by its own name; or the roster has no default human or more than one |
| `no-forked-scripts` | The Wheelhouse keeps a copy of a plugin script in its `scripts/` |
| `work-in-beads` | The Wheelhouse has no `.beads/`, or carries Beads' own agent setup |
| `seat-skills-match-role` | A seat's manifest `pick`s a skill that the roster's `skills` list for its group (desk, crew, standing, workers) does not name, nor the seat's own `skills` in its roster entry. A group with no list is not checked |
| `facts-single-source` | The constitution or a charter restates the sanctioned `--force` cases that `wheelhouse.json` holds in `sanctioned_force`: a count of them ("one of the two sanctioned uses") or the wording of a case (its `on` text). Nothing else in `wheelhouse.json` is read yet |
| `prose-budget` | The constitution has more words than `budgets.constitution_words`, or a charter more than `budgets.charter_words`, in `wheelhouse.json`. A budget not set is not checked. Declared with `ratchet: count` |
| `guards-not-relaxed` | `guards.mode` is `log`, or `guards.overrides` puts a guard in `log`. **Advisory**: it reports a guard left relaxed and does not block, as a Wheelhouse starts its guards in `log` |
| `memory-isolation` | A session would load a note that is not its own, or would miss one that is. It plants one codeword for the desk, each seat and each shared namespace in a scratch store, and ones no session may see (the same seat in another Wheelhouse, its name from before 0.6.0, another person's `user/` note), then runs each harness's own ynm start commands, as its manifest holds them, at the three block sizes. A harness with no such command fails too. With Beads memory it checks nothing |

`memory-isolation` needs `ynm` 0.8.0 or later on the `PATH`, in CI too: a missing `ynm` fails it, it never skips. It writes only a scratch folder in `TMPDIR`, which it removes, and never reads or writes your memory stores. It takes a few seconds for each harness. It covers the start hook and where the ynm server saves: ynm's other tools and commands, and where a session starts, are ynm's to test.

`roster-consistent`, `no-forked-scripts` and `work-in-beads` wrap the doctor's checks (`skills/doctor/scripts/static-checks.sh`), which moved behind the sensors and were not rewritten. To adopt them, include the plugin in the Wheelhouse's desk and run `ynh check <desk> --calibrate`, then `ynh check <desk>` in CI. A `pick` include of the plugin still carries all its sensors and its hooks (it is the `pick` that narrows skills only), so an include that must not carry the sensors needs `"sensors": false`.
