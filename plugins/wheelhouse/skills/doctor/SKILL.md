---
name: doctor
description: Check a Wheelhouse is set up right - ynm installed and healthy, with a distributed mount in the Wheelhouse repository and registered with ynh, Beads installed with a work graph and none of its own agent setup, shared through the repository's remote, and the humans: one default human, and every bead assigned to someone in the roster or to a seat on trial (its harness on the checked-out branch). Use when asked to check, validate or diagnose a Wheelhouse, its memory or its work graph, after creating one, or when a seat finds ynm or bd missing or misbehaving.
---

# Doctor

Run `<skills>/doctor/scripts/check.sh` from this skill's folder, with `--dir` pointing at the Wheelhouse
repository (the one with the desk's `.agents/harness/` and `.beads/`). From the Wheelhouse root:

```bash
bash path/to/doctor/scripts/check.sh --dir .
```

`check.sh` calls `scripts/memory-checks.sh` for the checks that depend on the memory backend, `scripts/ynm-hook-checks.sh` for what each harness loads from ynm, and `scripts/static-checks.sh` for the five that read only the Wheelhouse's own files (no copy of a plugin script, every seat started by its own name, one default human, no Beads agent setup, each plugin included once per harness). The plugin's rule sensors run the other four too, so CI and the doctor never disagree on them; no rule sensor runs "plugin included once" yet, so only the doctor (and the refresh skill's doctor step) reports it.

It prints JSON: `ok`, and one entry per check with `name`, `ok`, `level`, `detail` and `fix`. It
changes nothing. `ok` is false when any check has level `error`.

## Where the scripts are

The plugin's scripts are not copied into the Wheelhouse: they run where ynh installed them, in the `scripts/` folder
of the skill that owns each. `<skills>` below is the folder that holds the skill folders, the parent of this
skill's base directory (the wake skill says more). Run them from the Wheelhouse's root.

## What it checks

| Check | Why it matters |
|---|---|
| memory backend | `wheelhouse.json`'s `memory` key (`ynm`, or `beads`; ynm when there is none), read through `memory.sh`. The ynm checks below run for ynm only; a Beads Wheelhouse needs no ynm. A key that is neither is an error (and so is a `wheelhouse.json` naming a backend when no `memory.sh` exists anywhere to read it) |
| wheelhouse.json keys | `wheelhouse.json` may hold `memory`, `tasks`, `shared_checkouts`, `protected_branches`, `sanctioned_force`, `budgets`, `guards`, `refresh_accept` (`content`, the default, or `all`: what `refresh` accepts itself; see the refresh skill) and `telemetry` (the plugin's guards and sensors read all but `telemetry` through `wl_conf` in `wheelhouse-lib.sh`, and `telemetry.sh` and the doctor's telemetry checks read `telemetry` with `jq`; each has a default when the file or key is missing). An unknown key, or a known one of the wrong shape, is an error whose detail names the key and the fix |
| plugin script memory.sh, inbox.sh | the work-graph skill's scripts, beside this skill where ynh installed them: `memory.sh` (how `wake.sh`, `inbox.sh` and the skills read and write memory for either backend) and `inbox.sh` (how seats ask the humans for things and how the desk's wake shows their inbox). An error when one is missing: the seat that runs the doctor has no work-graph skill, so its wake, inbox and memory stop (exit 3). The fix is to add `skills/work-graph` to the seat's `pick`. The memory backend row errors only for an unreadable or unknown `memory` key |
| plugin script copies | a Wheelhouse keeps none of the plugin's scripts, so a `scripts/` file with the name of one is a copy the plugin's fixes never reach. A warning naming each; delete it, and point hooks and docs at the installed script |
| beads memory readable (Beads memory) | `bd --readonly memories --json` must parse: seats keep their identity, handoff notes and Kudos there. An error when it doesn't |
| beads memory shared (Beads memory) | memory shares through the work graph's Dolt remote; a warning without one, as memory then stays on this machine |
| ynm installed (ynm memory) | seats keep their memory, handoff notes and Kudos in ynm |
| errors ynm itself reports (`ynm doctor`) | a store ynm can't read loses or hides memories |
| what each seat loads from ynm and where it saves (`ynm-hook-checks.sh`: the desk, every seat and trial seat, in every wake mode) | an error for any ynm session-start hook with no `--namespace`, even beside a correct one (it loads every seat's notes), for a harness that does not load `wheelhouse/<wheelhouse>/seat/<command>`, loads another seat's notes or still names one from before 0.6.0, for one whose ynm server or hook lines do not set `YNM_NAMESPACE` to its own namespace with a `YNM_CONTEXT_NAMESPACES` list, for one whose hook `--namespace` flags and `YNM_CONTEXT_NAMESPACES` (hook line or server env) name different lists (fix: `ynm-setup.sh`), for notes still under the old names (with the `ynm move` commands; ynm 0.8.0 or later), for no block size (`context.size` in the Wheelhouse's `.ynm/config.json`, or `--memory` on the hook) and for a Wheelhouse with no name (the desk's `labels.wheelhouse`) or a harness whose label is missing or differs from the desk's; a warning when `common`, the shared namespace or `@me` is not loaded, a `user/` namespace is named, or a harness has two such hooks |
| ynm vendor server, ynm vendor hooks (`ynm-client-checks.sh`) | nothing but the harnesses may set ynm up for the Wheelhouse's folder, as plain `ynm init` does. An error, with the removal command, for a ynm server Claude Code has for the folder (local scope in `~/.claude.json`, or `.mcp.json`), for one at user scope unless every harness sets `mcp_isolation`, for `mcp.ynm` in `opencode.json`, for Pi's `.pi/extensions/ynm.ts` and for any `ynm hook` in `.claude/settings*.json`. Claude Code runs a registered server in place of the seat's, so a save that names no namespace goes to `user/<id>`, which every seat loads |
| ynm distributed mount | without `ynm init --no-clients` here, seats can't share what they learn |
| ynm syncs on push | Beads owns the git hooks, so `ynm init --no-clients` can't add its pre-push sync; until it is appended, `git push` doesn't share memory |
| ynm registered with ynh | seats are ynh harnesses; without it they get none of ynm's tools or hooks, on any vendor (fix: the add-seat skill's `ynm-setup.sh`, never `ynm client install ynh`, whose hook loads every seat's notes) |
| Beads installed, work graph readable | all work lives in Beads |
| Beads version | `bd` is at least 1.3.0 (`WL_BD_MIN` in `wheelhouse-lib.sh`), the release that added `bd update --if-assignee` and `--if-status` (a stale guard exits 13), which the claim and session-hold scripts rely on. An error below it; a warning when `bd version` prints no version to compare |
| no Beads agent setup | `bd init` without `--skip-agents` writes skills, hooks and AGENTS.md blocks that tell agents to keep memory in `bd remember`, splitting it from ynm |
| seats wired (once the roster has seats) | each seat is started by its own name and wakes as itself: a harness of its own whose wake hook (the installed wake.sh, as the wake skill's "The hook command" gives it) names it, and no `BEADS_ACTOR` passed through for a stray shell variable to override |
| seats push at end (once the roster has seats) | each seat's session-end hook (`wake.sh --end`) pushes the memory and work it wrote; without it, they wait on this machine for the next `git push`, write or wake |
| seats wake by themselves (once the roster has seats) | each seat's `launch_focus` (ynh 0.15.0) names a focus it has, so started by its name it acts on its wake block instead of waiting bare |
| seats labelled (once the roster has seats) | the desk and every seat's harness carries `"labels": {"wheelhouse": "<name>"}`, the Wheelhouse's own name (the desk's), and no other Wheelhouse's. ynh stamps a harness's labels on every run record, so `ynr query runs --label wheelhouse:<name>` picks out this Wheelhouse's records when several share the laptop spool. A harness without it, or with another's, is a warning; needs ynh 0.17.0 or later, which an older ynh refuses |
| seats pick work-graph (once the roster has seats) | every harness's include of the wheelhouse plugin (path `plugins/wheelhouse`) delivers `skills/work-graph`, which carries `wheelhouse-lib.sh`, the library every wheelhouse script sources; without it a seat's scripts exit 3. An include with no pick, as the desk has, is the whole plugin and has it; another plugin included whole does not count. A pick that leaves it out is a warning, and a harness with no wheelhouse include is not checked |
| workspace folders (once the roster has seats) | every folder a seat's `workspace` asks for exists; ynh refuses one that doesn't. Granting them stays the human's |
| seats available to ynh (once the roster has seats, and ynh is installed) | `ynh trust ls --format json` lists no roster seat as `unavailable`. An error names each one with the problems ynh gives; a ynh that gives no readable answer is a warning |
| seat models (once the roster has seats) | each seat has a model: its own `model` tier, or its group's default in `models.groups`, mapping to a model for the claude vendor. A seat with none starts on whatever the launcher defaults to, which may be the dearest |
| general worker (once a worker has specialities) | a worker with no `specialities` takes what the specialists can't: their overflow, and beads none of them covers |
| plugin included once | no harness (the Wheelhouse's own or a seat's) includes one plugin (same `git` and `path`) twice, counting its profiles' includes, which add to the harness's: ynh refuses the duplicate sensors and the seat becomes unavailable when the two differ in `ref` (before ynh 0.19.0, even when they do not). A warning naming the manifest, the plugin and where it repeats; the fix is to delete the second include (`static-checks.sh` runs it, so the refresh skill's doctor step reports it too) |
| seats born (once the roster has seats) | a seat with no pinned identity in its own namespace hasn't had its birth; the check names whose birth it is to run. With Beads memory it asks `memory.sh` for the seat's identity key |
| default human (once the roster exists) | the roster's `humans` holds exactly one human, with `"default": true`: the name for work that needs a human but no particular one. Any other human is per session and never in the roster. None is a warning (nothing to assign to, and no inbox at the desk); two or more is an error (the inbox script refuses to guess) |
| assignees known (once the roster exists) | every open bead is unassigned or assigned to a seat (in the roster, or on trial: `harnesses/<command>/AGENTS.md` on the checked-out branch, no roster entry yet), the default human, a human command with a `human/<command>` namespace in memory (ynm, or Beads' `human/<command>/` keys), or any human command on a bead labelled `inbox` (which `inbox.sh assign` puts on every bead it makes); one assigned to anyone else is in no seat's queue and no inbox |
| pushed | work and memory reach other machines only when pushed; it warns about commits not yet pushed (as of the last fetch), and notes when there is no remote yet |
| work graph shared (once there is a remote) | `git push` doesn't carry the work graph: it shares through a Dolt remote on the repository's own origin, and pushes itself after each write once `dolt.auto-push` is on, or on a schedule the Wheelhouse runs itself (auto-push off, and a script, harness or workflow that runs `bd dolt push`). Auto-push off is information, never a warning: with a scheduled push found it is accepted, and with none it names both options |
| memory syncs itself (once there is a remote) | ynm's `sync.auto` (ynm 0.5.0) syncs memory in the background after a turn; without it, what a seat remembers mid-session waits for a push, a wake or its session end, and a crash skips the end. An error when ynm is older than 0.5.0, which refuses a config with a `sync` block |
| telemetry (only when `wheelhouse.json` holds `telemetry.relay_port`, which `telemetry.sh init` writes) | five checks, each named `telemetry ...`; a Wheelhouse that did not opt in has none, and no line saying so. **ynr**: on PATH at 0.6.0 or later (`WL_YNR_MIN`), the first with the standing relay's holder record in `ynr info` and the attribute report in `ynr doctor`; an error otherwise. **relay**: `ynr info` shows a standing relay on the configured port; a warning when none runs (start it yourself with `telemetry.sh start`), an error when it listens on another port. **key file**: present, mode 0600, outside the repository and the spool, read with `stat` and never set; an error otherwise, since a key others can read or that could be committed defeats the hashing. **ynh endpoint**: `YNH_TELEMETRY_RELAY_ENDPOINT`, else `telemetry_relay_endpoint` in `$YNH_HOME/config.json`, is `http://127.0.0.1:<port>`; a warning when ynh is not pointed at the relay, an error when it points elsewhere. **attributes**: `ynr doctor`'s `vendor` check, which counts vendor attribute names its pinned list does not know, shown as a warning with the names (never values) |
| record sensors | the record half: reads the patrol's stored results in `.wheelhouse/record-sensors.json` (`WHEELHOUSE_RECORD_SENSORS` names another file) and runs no sensor itself. A warning naming each sensor above zero with its count, each one that could not be counted, and results older than twice the patrol's interval (the patrol may be down); a file that cannot be read is a warning too. With no file it says plainly that no patrol has run yet, so the record has not been checked, which is not a clean record (`ok` stays true: a new Wheelhouse has not failed anything). Every sensor at zero and fresh reports as such |

## Reporting

1. Lead with the verdict: set up right, or not. Report what the check found, and what you looked
   up just now; never what you remember from earlier in a session or another one. Which seats
   are born, what is pushed and what is in the work graph change between sessions, so check
   them rather than recall them.
2. List each failing check, most serious first, with its detail and its fix, as a command where
   there is one. Leave out the checks that passed, unless asked.
3. Note warnings briefly, after the errors.

## Fixing

**Ask before running any fix.** Each one changes something outside this conversation:
`ynm init --no-clients` writes the repository's ynm config, `ynm-setup.sh` changes a harness's manifest,
`bd init` creates and commits files, `bd dolt push` publishes the work graph, and `brew install`
installs software. When the human says
yes, run the fixes one at a time, then run the check again and report what changed.

**Never repair, purge or rewrite a memory store yourself**, even when ynm reports it corrupt (or Beads' memory won't read). Say
what ynm reported and where, suggest the human looks at it with `ynm doctor`, and leave the store
alone. Memories that look broken may be the only copy.

If removing Beads' agent setup, take out only what Beads wrote: every `BEGIN BEADS ...` to
`END BEADS ...` block (Beads writes more than one, such as `INTEGRATION` and `CODEX SETUP`),
`.agents/skills/beads`, `.cursor/rules/beads.mdc` and the `bd` hook entries. Leave everything
else in those files as it is.

**`.claude/settings.json` is the human's to change.** Claude Code protects the settings it runs
under: an edit or delete from inside a session doesn't stick. Don't try. Tell the human the exact
entry to remove (the hook whose command is `bd prime --hook-json`), and run the check again after
they have. Never report it removed while the check still finds it.

After any fix, run the check again before you reply, even when part of the fix is left to the
human, and report what it still finds.
