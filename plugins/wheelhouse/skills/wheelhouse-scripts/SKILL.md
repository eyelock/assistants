---
name: wheelhouse-scripts
description: The Wheelhouse's own rules for the shell scripts the wheelhouse plugin ships - one job per script, a size SkillSpector parses whole, source the shared wheelhouse-lib.sh instead of copying a helper, a time limit (limited) on every outside call to bd, gh, ynh or ynm, and no temp files outside the repository. Use when writing, changing, splitting or reviewing a script under plugins/wheelhouse/skills/*/scripts, when a SkillSpector scan reports AE1 (static_parse_limit) on one, or when asked how the plugin's scripts should be built. For general bash practice it points to the vetted shellcheck-configuration skill.
allowed-tools: Read Bash
---

# Wheelhouse scripts

The wheelhouse plugin's scripts grew one fix at a time, and the growth cost real things: copies of
the same helper that drifted apart, calls that hung a seat's start, and scripts too long for the
scanner to read. These five rules keep new ones from doing it again. They are the Wheelhouse's own;
for everything else about writing bash, load the vetted `shellcheck-configuration`
skill and follow it, and do not repeat it here.

## The rules

1. **One job per script.** A script does one thing and is named for it. When a second job appears
   (a sync beside a gather beside a render), it becomes its own script, which the first calls, so the
   command a seat runs stays the same. A flag that turns a script into a different program
   (`--end` that shares no code with the rest) is a second script.
2. **A size SkillSpector parses whole.** The scanner reads a script it can parse in full; one too long
   or too tangled gets finding AE1 (`static_parse_limit`), and a baseline rule for it hides the
   growth instead of fixing it. Keep a script under about 300 lines and treat AE1 as the signal to
   split it, not to baseline it. Move shared code into the library, and rendering into a `.jq` file.
3. **Source the shared library.** `wheelhouse-lib.sh` (in the work-graph skill's `scripts/` folder)
   holds `limited`, `die`, `need`, the `bd` envelope, the roster path, backend detection, the seat
   tests and the model tiers. A script sources it from beside itself, else from the work-graph
   skill's folder, and defines none of these again. A helper that two scripts need is added to the
   library, never copied. Before writing a helper, look in the library for it.
4. **A time limit on every outside call.** Every call to `bd`, `gh`, `ynh` or `ynm` goes through
   `limited <secs> <command>`, so a busy tool cannot hang a seat's start or the session-end hook. Use
   the library's limit for each tool, not a number of your own: `WL_BD_SECS` for `bd`, `WL_GH_SECS`
   for `gh`, `WL_YNH_SECS` for `ynh`, `WL_YNM_SECS` for a `ynm` read and `WL_YNM_WRITE_SECS` for a `ynm` write
   (remember, supersede, pin, forget: about 30s, so the read limit kills it) (`WL_SYNC_SECS` for a sync). The one exception is
   `ynh trust ls`, which digests every harness and takes about 35s with 42 of them: it has its own limit,
   `WL_TRUST_SECS` (120), so use that for it and `WL_YNH_SECS` for every other `ynh` call. Never call
   `timeout` (macOS has none). `limited` kills the whole process group and says so when perl is
   missing.
5. **No temp files outside the repository.** A seat may run sandboxed, with no write access beyond
   its folders. Do not `mktemp` into `TMPDIR` or `/tmp`. Hold output in a variable, and to keep
   standard output and standard error apart, capture them in the one substitution (see `wl_capture` in
   `wheelhouse-lib.sh`). Do not put one in the repository either: a script that needs two outputs of one command takes them from a variable or a pipe, never from a scratch file it must clean up.

## Checking a script

- `shellcheck` is clean, and the script runs on macOS (bash 3.2) and Linux: no `mapfile`,
  `readarray`, associative arrays, `sed -i` or `readlink -f`.
- Every script has a test beside the others in `plugins/wheelhouse/evals/`, which runs the real
  script against stubs of `bd`, `ynm`, `gh` and `ynh`. `script-coverage.test.mjs` fails a script no
  test names.
- Run `grep -n 'mktemp\|/tmp' <script>` and `grep -nE '(^|[^_a-z])(bd|gh|ynh|ynm) ' <script>` and
  check that every hit is inside `limited` or is the library itself.

## Reviewing a script

Read the diff against the five rules in order and name the rule a hit breaks. A baseline rule for AE1
is a finding, not a fix.
