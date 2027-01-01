---
name: refresh
description: Apply merged Wheelhouse changes after a pull - works out from the git diff which seats to reinstall (ynh install), which seats ynh no longer counts as trusted (any change to a seat's sensors, hooks, MCP servers, workspace or focuses) and need the human to run ynh trust accept local/<seat>, accepts seats whose content alone changed with ynh install --trust from a clean origin/main, and which seats to restart, runs the safe steps, then the doctor. Also checks every roster seat is installed and born, and offers ynh update when a seat's cached wheelhouse plugin is behind upstream and its include floats; an include pinned to a full commit SHA is never updated, it is reported as pinned and moves only by a pin bump pull request. The desk's skill. Use after the human pulls the Wheelhouse repository, when the CI watcher reports merges to it, or when asked what needs reinstalling or restarting.
allowed-tools: Bash Read
---

# Refresh

Merged changes don't reach the running seats by themselves. A seat is an installed ynh harness,
so a changed charter, roster or desk skill needs `ynh install`; a change to a seat's sensors, hooks,
MCP servers, workspace or focuses leaves it not accepted, and it loses its workspace folders until
the human runs `ynh trust accept local/<seat>`; a change to its instructions, skills, agents, rules or
commands leaves it `accepted (content changed)`, and its unattended runs open at permission `none` until it
is accepted again (see "Acceptance"); a changed script needs a restart. `refresh.sh` works out which,
from the diff, so nobody has to remember the sequence.

This is the desk's skill, and no other seat's. The desk runs it whenever the human pulls, or when
the CI watcher reports merges to the Wheelhouse repository itself.

Run it from the Wheelhouse's root, by the path ynh installed it at (`<skills>` is the folder that holds the skill folders: the parent of this skill's base directory), with `--dir` pointing at the Wheelhouse repository (the one with
the desk's `.agents/harness/` and `.beads/`), after the pull:

```bash
bash <skills>/refresh/scripts/refresh.sh --dir . --dry-run   # what it would do
bash <skills>/refresh/scripts/refresh.sh --dir .             # do the safe steps
```

The dry run only previews: it installs nothing and skips the doctor (`doctor: "skipped: dry run"`). When you are asked to apply what changed, run the second command too, and report from its output; stop after the dry run only when asked just to look, or when you are told to ask before `--update`.

## What the diff means

It reads `git diff --name-only <from>..<to>`, by default `ORIG_HEAD..HEAD`, which is what the pull
just moved. After anything else that moved `ORIG_HEAD` since the pull, give the range:
`--from <old> --to <new>` or `<old>..<new>`.

| Path | Needs |
|---|---|
| `harnesses/<seat>/...` | `ynh install harnesses/<seat>` |
| the root `AGENTS.md`, the root `.agents/harness/plugin.json`, `.agents/skills/roster/...` | `ynh install .` and every seat (they include `../..`) |
| another `.agents/skills/<name>/...` | `ynh install .`, and each seat whose `../..` include picks that skill |
| a change to a harness's workspace, sensors, hooks or MCP servers (top level or in any profile, and a profile's `includes`), launch focus (its name, and the profile and prompt of that entry in `focuses`) or `delegates_to` entries in its `plugin.json`, or a seat ynh lists as `changed` or `unreviewed` after the installs | **printed** `ynh trust accept local/<seat>`, never run (see "Acceptance" for the override) |
| `scripts/...` (the Wheelhouse's own) | a restart of every seat: hooks run them from disk, and a running session keeps the old ones |
| anything else, such as `docs/` or a `pinned-skills.md` | nothing |

A seat folder that is gone is reported with `ynh uninstall local/<seat>` and not run.

Trust is asked of ynh, not inferred: after the installs (and any `--update`) it reads
`ynh trust ls --format json` (a full listing takes about 40s, so it has its own limit, `WL_TRUST_SECS`, 120; a listing that times out or does not parse is a failure: `failed` is true and the exit is 3, never a quiet note) and lists every roster seat whose state is `changed` or `unreviewed`,
whatever the cause, including a wheelhouse plugin update that changed a hook. The diff's changes to
those fields are listed too, because a `--dry-run` installs nothing and so can't see the state
afterwards; it says so in `notes`. What the diff cannot see, only `ynh trust ls` does: the prompt of a delegate's focus (it lives in the
delegate's own harness, so a changed prompt shows only after the installs), and anything an include
brings in from the included harness.

A seat ynh lists as `unavailable` (what it runs could not be read in full, usually an include that
isn't cached) is reported in `notes` with the problems ynh gives. It loses its workspace folders, and
`ynh trust accept` does not fix it: `ynh update local/<seat>` fetches the include, and then refresh
is run again. For an include pinned to a full SHA that fetches the pinned commit and does not move
the pin, so it is safe to run.

## Acceptance

After the installs, a seat ynh reports `accepted` with `content.state` `changed` is accepted by refresh
itself, with `ynh install <folder> --trust`, when all of these hold:

- the checkout is clean (nothing uncommitted or untracked, and no git-ignored file among `.agents/`, `harnesses/`
  or the desk's own instructions and artifacts) and `HEAD` is `origin/main` (as last fetched: refresh does not fetch);
- the seat is installed from this checkout;
- no include source is new (a changed pick list or pin of the same source is not new), and no native delegate's content changed;
- every remote include is pinned to a full commit SHA, and an include of this repository names no other ref;
- every `local` or relative include resolves to a folder inside the checkout that git does not ignore, and
  no symlink among the seat's or an included folder's files leads outside it or to an ignored file. This is
  checked for the seat and for every folder it includes, at every depth and in every profile;
- its composition holds no slash command: ynh keeps one content digest per source, so it cannot say whether a
  command or a skill changed (checked with `ynd compose`, so `ynd` must be on `PATH`);
- for a seat with `delegates_to`: every delegate is a seat of this Wheelhouse, in this checkout, and no seat needs a person.
  Accepting such a seat accepts its a2a delegates with it, whatever state they are in.

Anything else waits for a person: it is listed under `acceptance.held` with why, and in `trust` as the
`ynh trust accept` command. That includes a change to what the seat runs or may reach (commands, hooks, sensors,
MCP servers, workspace folders, settings) and a seat never accepted.

**Override.** `"refresh_accept": "all"` in `wheelhouse.json` makes refresh accept every changed or unreviewed
seat, new powers included, still only from a clean `origin/main` and a seat installed from this checkout.
It is the human's to set: never add or change it yourself. The default is `"content"`, the rules above.

**Known risk.** A merged `main` is not proof that a person reviewed it: where seats share one GitHub account
and the merge guards only log, a seat could merge a change that refresh then accepts.

## With no diff

When the diff is empty, or with `--upstream`, it also compares each seat's cached `wheelhouse`
include with upstream (`ynh ls --check-updates`) and lists the `ynh update local/<seat>` each one
needs. `--update` runs them, and the seats it updates are listed to restart.
A seat whose include is pinned to a full commit SHA (ynh's `is_pinned`) is different: the pin, not the cache,
decides what it runs, so refresh never offers or runs `ynh update` for it. It lists the seat under
`upstream.pinned` (`pinnedAt`, `available`, `bumpDue`): report "pinned at <sha>", and when `bumpDue` is true,
that a pin bump is due. A pin moves only by a pin bump pull request that changes the `ref` and the ledger SHA together,
which a human merges; then run refresh again. Refresh copies no script: a Wheelhouse
keeps none of the plugin's scripts, and seats run them where ynh installed them, so `ynh update` is the whole way a fix reaches a seat.
A copy left in `scripts/` by an older Wheelhouse is a fork the update never reaches; the doctor warns about each, and the fix is to delete it. Ask before `--update`: it changes what the seats run.

## What it prints

One JSON object. `--dry-run` fills `install`, `trust`, `restart` and the rest, and runs nothing.

- `install`, `ran`: the installs planned, and each one run with its outcome. A failed install
  doesn't stop the rest; `failed` is true and the exit code is 3.
- `acceptance`: `mode` (`content` or `all`), `accepted`, each `{seat, state, changed, command, ok}` (`changed` names the
  content sources that differ; `ok` is null on a dry run), and `held`, each `{seat, state, changed, why}`. A failed
  `ynh install --trust` also lists the seat in `trust`.
- `trust`: `ynh trust accept local/<seat>` commands for the human to run themselves. `ynh trust accept` records that they read what
  the harness executes; a seat doing it for them defeats it. When `ynh trust ls` times out (limit `WL_TRUST_SECS`, 120) or
  its output does not parse, `failed` is also true and the exit code is 3, and `trust` is empty because trust was not
  checked, not because nothing changed: `notes` says which, and only a timeout is helped by raising `WL_TRUST_SECS`.
- `restart`: the seats to restart, so the new install and scripts take effect.
- `seatsNotReady`: any roster seat not installed (with the exact `install` command) or not born
  (a pinned identity in the seat's own namespace, read from ynm or, when `wheelhouse.json`
  says `"memory": "beads"`, from Beads through `memory.sh`). A seat's birth is its roster entry's `seated-by`
  first; a seat with none falls back to the dispatcher when it is a worker, else the human. The entry's
  `reminder` says which.
  Install it for the human to run, don't birth it.
- `upstream`: `updates`, each `{seat, installed, available, command}`.
- `doctor`: the `doctor` skill's `ok` and its failing checks, run after the installs, "plugin included once" among them: a harness (a profile too) that includes a plugin twice is flagged here, before a differing `ref` makes ynh refuse it.
- `notes`: what it couldn't do, such as no `ynh` on `PATH`.

## Reporting

Lead with whether anything needs doing. List every entry of `acceptance.accepted` with what changed, and every
entry of `acceptance.held` with why. Then, in the order the human acts: the `trust` commands
(they come first, since a restart before the trust starts the seat without its new folder); the
seats to restart; the seats not installed or born; the doctor's failures. Name nothing the report
doesn't list, and never run `ynh trust accept`.

## Moving a pin

A Wheelhouse pins the wheelhouse plugin, and so each seat's include of it, to a release tag in
`ref` (`@eyelock-assistants/wheelhouse@<version>`), so `ynh update` fetches that release and
nothing newer. To move to a newer release, a human reviews the plugin's CHANGELOG "Upgrading"
notes and agrees the new version; then one pull request changes the `ref` in the desk's manifest
and in every seat's manifest to it together, so no seat runs a different release from the desk.
After the merge, run refresh with `--update` (ask first, as above): it installs the changed
manifests and updates each seat's cached include, and a changed `ref` is a changed include, so
the seats may need `ynh trust accept local/<seat>`, which refresh prints and never runs. List
the tags with `git ls-remote --tags https://github.com/eyelock/assistants '@eyelock-assistants/wheelhouse@*'`.
Never move a pin to `develop` to pick up a fix: ask for a release.

An include pinned to a full commit SHA instead of a release tag moves the same way, by a pull request that changes the `ref`
(and the ledger SHA beside it) and that a human merges; `ynh update` never moves it, so refresh doesn't offer it.
