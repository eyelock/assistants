# Adopt the guards and sensors in a Wheelhouse

Give a Wheelhouse the `wheelhouse` plugin's guards (hooks that refuse a seat's forbidden command) and rule
sensors (checks that fail when a written rule is broken), without breaking the seats you already have. You
start every guard in `log` mode, so nothing is refused while you watch what it would have refused, then turn
each to `block`.

You need a Wheelhouse that includes the `wheelhouse` plugin in its desk, and `ynh` and `jq` on your `PATH`.
A Wheelhouse made by the `create-wheelhouse` skill already has steps 2 and 3, and step 1's `"hooks": true`, with
two things still to do. Its `wheelhouse` include has a release tag as its `ref`, not a commit SHA: pin it as
[step 1](#1-pin-the-plugin-and-let-its-hooks-run) says. Its `wheelhouse.json` has no `sanctioned_force` key, so the
`force` guard refuses every `--force`: add it as [step 3](#3-fill-wheelhousejson-and-start-in-log-mode) says. Then
accept the changed seats (the end of step 3) and go on to [step 4](#4-run-the-check-and-commit-a-baseline).

## 1. Pin the plugin and let its hooks run

An included plugin's hooks run only when the include says so. In the desk's
`.agents/harness/plugin.json`, give the `wheelhouse` include a full commit SHA as its `ref` and add
`"hooks": true`:

```json
{
  "git": "https://github.com/eyelock/assistants",
  "path": "plugins/wheelhouse",
  "ref": "<full 40-character commit SHA of a wheelhouse release>",
  "hooks": true
}
```

Every other seat that includes the plugin gets the same `"hooks": true`. Its sensors travel with the include
without it.

## 2. Label every seat

The guards learn who is acting only from the `seat` run label. In the desk's manifest and in each seat's
(`harnesses/<command>/.agents/harness/plugin.json`), set it to that seat's own command:

```json
"labels": { "wheelhouse": "<name>", "seat": "<command>" }
```

## 3. Fill `wheelhouse.json` and start in `log` mode

Create `wheelhouse.json` at the Wheelhouse's root, beside `tracker.json`:

```json
{
  "tasks": "beads",
  "memory": "ynm",
  "guards": { "mode": "log" },
  "shared_checkouts": ["../ynh", "../ynm"],
  "protected_branches": ["main"],
  "sanctioned_force": []
}
```

- `guards.mode: "log"` lets every command run, prints what the guard would have said, and appends one line to
  `.wheelhouse/guard.log` for each sub-command a guard objects to:
  `<UTC time> <seat> <guard> <sub-command> | rule: <rule>`. A call no guard objects to is logged too, as
  `<UTC time> <seat> inward <command>`, which shows it was judged.
- `shared_checkouts` lists the folders seats share and must never switch, commit in or edit, as paths absolute or
  relative to the Wheelhouse's root.
- `protected_branches` lists the branches a seat may never push to.
- `sanctioned_force` lists each case where a seat may run `bd close` or `bd update` with `--force`. It starts
  empty, and the `force` guard refuses every `--force` until an entry names the seat. Fill it before you turn
  `force` to `block` (step 6).

Then accept the changed seats, once each, so ynh runs the new hooks:

```bash
ynh trust show <desk>
ynh trust accept <desk>
```

Repeat for each seat.

## 4. Run the check and commit a baseline

```bash
ynh check <desk> --calibrate
ynh check <desk>
```

`--calibrate` proves each sensor still fails on the fixture the plugin ships for it. The second run runs them
all in your Wheelhouse. A finding that already exists is not a reason to stop: record it as debt, and every new
one still fails.

```bash
ynh check <desk> --update-baseline
ynh baseline <desk>
git add wheelhouse.json .ynh/baseline
git commit -m "adopt the wheelhouse guards and sensors"
```

`guards-not-relaxed` is advisory, so a guard left in `log` is reported and never fails the check.

## 5. Watch the log

Work as usual for a few days of sessions. Read what the guards would have refused, leaving out the `inward`
lines:

```bash
awk '$3 != "inward"' .wheelhouse/guard.log
```

Each line left is a sub-command a guard would have blocked, with the rule it matched. Expect two kinds of line early on: a `bd` command that
changes the work graph with no `--actor`, or with an `--actor` that is not the seat (the `work-graph` guard),
and a `bd close` or `bd update` with `--force` (the `force` guard). For each, either the seat should stop doing it, or the
guard's setting is wrong for your Wheelhouse (a missing `shared_checkouts` entry, say). For a `--force` the Wheelhouse allows, add a `sanctioned_force` entry:

```json
"sanctioned_force": [
  { "who": "reviewer", "on": "review-fix bead held by its author", "via": "bd close --force" }
]
```

`who` is a seat's command, or its roster group or role; `on` says the case; `via` is the `bd` call allowed (the
same subcommand, with every flag the `via` gives), or the script that runs it, such as `inbox.sh close`.
Fix either, until a
day's work adds no new line to that command's output. The whole log keeps growing with `inward` lines, so
do not wait for it to stop.

## 6. Turn a guard to `block`

Move one guard at a time. The guards are `shared-checkout`, `outward`, `pr`, `force` and `work-graph`. Keep
the others in `log` by listing them as overrides, with the mode set to `block`:

```json
"guards": {
  "mode": "block",
  "overrides": { "outward": "log", "pr": "log", "force": "log", "work-graph": "log" }
}
```

Turn `force` to `block` only once `sanctioned_force` names every seat that may use `--force`: in `block` mode a
`bd close` or `bd update` with `--force` that no entry names is refused, a reviewer's close of a review fix
bead included.

A guard in `block` mode exits 2: the command does not run, and the seat reads what to do instead. Once a guard
has been quiet in the log (no new line with its name as the third field), remove its override. When none is left:

```json
"guards": { "mode": "block" }
```

Commit each change on its own, so a guard that proves wrong is reverted alone. When the last override is gone,
`guards-not-relaxed` passes.

## 7. Run the check in CI

Add `ynh check <desk>` to the Wheelhouse's CI, so a broken rule fails a pull request.

> **Watch out:** the guards read a command line, so a command wrapped in a script or `bash -c` passes. They catch
> mistakes; the real boundary for a merge or a push is a GitHub ruleset.

> **Note:** `wheelhouse.json` also takes `pin_exceptions`, which only the patrol reads, to skip a pin bump for
> a repository. Adopting the guards and sensors does not need it.

> **Note:** the record sensors (`stale-claims`, `guard-log` and the others) read the work graph and GitHub, so
> the patrol runs them, not CI. See the [plugin README](../../plugins/wheelhouse/README.md#record-sensors).

For what each guard and sensor does, and every `wheelhouse.json` key, see the
[plugin README](../../plugins/wheelhouse/README.md#guards).
