# What health.sh checks

Reference for `scripts/health.sh`, the scripted half of a seat's fortnightly health check-in. It needs ynm memory (it refuses on a Beads-memory Wheelhouse, exit 3).

```text
The scripted half of a seat's fortnightly health check-in (one per retro cycle): checks the seat's record
and its tools without model time, so the seat spends its turn on charter fit,
wellbeing and dreaming.

Record is true:
  - claims: each bead the seat holds in progress. A claim is stale after 48
    hours in progress with no sign of work: the bead not updated (no notes), no
    commit naming it (the id whole: ynw-3oj.3 does not match ynw-3oj.30) in the
    bead's own repository, and no open or recently active pull request linked
    in its notes. A stale claim fails. The bead's repository is its repo: label,
    found through the repo-paths memory (ynm, in the namespace named for the Wheelhouse, its directory's name), resolved from the
    Wheelhouse the seat's installed harness lives in; the Wheelhouse's own repo: label is the Wheelhouse
    itself. If that path cannot be found, the commit check is skipped and the
    claim warns rather than fails.
  - record-sensors: the Wheelhouse's S8 record-sensor counts, read from the patrol's stored
    results (.wheelhouse/record-sensors.json in the Wheelhouse, beside the patrol's snapshot;
    HEALTH_RECORD_SENSORS overrides the path). The counts belong to the Wheelhouse, not the seat.
    Warns, never fails, listing each sensor above zero, each that could not be counted, and
    results older than twice the patrol's interval. No file, or an unreadable one, warns that
    the record has not been checked (that is not a clean record). Zero everywhere passes.
  - handoff: the seat's handoff note exists (warn if absent or over 14 days old).
  - close notes: bd records no closer (list JSON has no closer field; the events
    journal is off by default, per replica and kept 7 days), so the script cannot
    prove which beads the seat closed and can no longer warn about a missing close
    note. It looks at beads assigned to the seat and closed in the cycle (the --weeks
    ISO weeks ending with --week, two by default). Those with a close note (tag
    close-note, subject the bead id, namespace wheelhouse/<wheelhouse>/seat/<command>) are counted and pass.
    The rest are listed on a closer-unknown line (a pass, never a warn or a fail) for
    the seat to read: if it closed one, it writes the note in its dream phase. A bead
    is left out of both when (a) another seat's namespace holds a close note for it,
    or (b) its close reason reads as a merge or a review verification, which is how
    the dispatcher and the reviewer close a seat's beads (regex HEALTH_OTHER_CLOSER_REASON overrides
    the default). A reason that opens '<repo> #N' and then says 'merged' (an optional
    '(url)' between) is a merge close too; a worker's own 'Merged origin/... into ...'
    does not open with a repo and number.
Tools work:
  - harness, three outcomes: pass when it is installed and ynh counts it trusted
    (ynh trust show); fail when it is not installed; warn 'not checked' when the
    ynh read times out or fails, never a fail.
  - ynm and bd respond. A call that times out is named: 'timed out after N seconds'.
  - workspace: each folder the harness's workspace asks for is reachable. Folders
    resolve from the installed harness's source path (the ynh trust entry), as
    ynh does; a harness that is not installed, and one whose ynh read timed out
    or failed (so no source path is known), both fall back to --dir's harness.

Beads section (not a check; it never changes the verdict): every bead updated in
the last 14 days (--since <YYYY-MM-DD> overrides) that the seat was assigned or
created, one line each with its status and whether the seat held it, made it or
both, so the retro's charter-fit check needs no hand command. Beads the seat only
commented on are not listed: bd has no commenter filter and its list JSON carries
only a comment_count, so finding them costs one `bd comments <id>` per bead.

Review fixes section (not a check; it never changes the verdict either): the seat's
review-fix beads (label review-fix, assigned to the seat) updated since the same
date, grouped by miss:<kind>, with a count per kind. A round bead (one for each review round) counts once for each
line of its checklist (`- [ ] miss:<kind> ...` in its description), and each item takes its own "missed
because ..." line from the bead's comments, in order, if the seat wrote one. A bead with no checklist is
counted once, by its miss: label; with no miss: label, under "(no miss: label)". In the JSON,
review_fixes: {<kind>: [{id, title, missed_because}]}. The list of kinds lives in the
seat-conduct skill, references/review-fixes.md.

Each check is pass, warn or fail with a one-line reason. Read-only: it changes
neither the work graph nor memory.

Run it from the Wheelhouse repository's root, or pass --dir <wheelhouse repo>.
Output: JSON on stdout by default, {seat, week, weeks, ok, checks [{group, name,
status, reason}]}, or a Markdown block with --format text. Diagnostics on stderr.
Exit codes: 0 nothing failed, 1 bad args or no seat named, 2 not a Wheelhouse,
3 a tool it needs (jq, ynm, bd) is missing, 4 at least one check failed.
HEALTH_NOW (epoch seconds) replaces the clock, for tests.
```
