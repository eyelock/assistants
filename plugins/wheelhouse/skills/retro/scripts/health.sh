#!/usr/bin/env bash
# The scripted half of a seat's fortnightly health check-in (one per retro cycle): checks the seat's record
# and its tools without model time, so the seat spends its turn on charter fit,
# wellbeing and dreaming.
#
# Record is true:
#   - claims: each bead the seat holds in progress. A claim is stale after 48
#     hours in progress with no sign of work: the bead not updated (no notes), no
#     commit naming it (the id whole: ynw-3oj.3 does not match ynw-3oj.30) in the
#     bead's own repository, and no open or recently active pull request linked
#     in its notes. A stale claim fails. The bead's repository is its repo: label,
#     found through the repo-paths memory (ynm, in the namespace named for the Wheelhouse, its directory's name), resolved from the
#     Wheelhouse the seat's installed harness lives in; the Wheelhouse's own repo: label is the Wheelhouse
#     itself. If that path cannot be found, the commit check is skipped and the
#     claim warns rather than fails.
#   - record-sensors: the Wheelhouse's S8 record-sensor counts, read from the patrol's stored
#     results (.wheelhouse/record-sensors.json in the Wheelhouse, beside the patrol's snapshot;
#     HEALTH_RECORD_SENSORS overrides the path). The counts belong to the Wheelhouse, not the seat.
#     Warns, never fails, listing each sensor above zero, each that could not be counted, and
#     results older than twice the patrol's interval. No file, or an unreadable one, warns that
#     the record has not been checked (that is not a clean record). Zero everywhere passes.
#   - handoff: the seat's handoff note exists (warn if absent or over 14 days old).
#   - close notes: bd records no closer (list JSON has no closer field; the events
#     journal is off by default, per replica and kept 7 days), so the script cannot
#     prove which beads the seat closed and can no longer warn about a missing close
#     note. It looks at beads assigned to the seat and closed in the cycle (the --weeks
#     ISO weeks ending with --week, two by default). Those with a close note (tag
#     close-note, subject the bead id, namespace seat/<command>) are counted and pass.
#     The rest are listed on a closer-unknown line (a pass, never a warn or a fail) for
#     the seat to read: if it closed one, it writes the note in its dream phase. A bead
#     is left out of both when (a) another seat's namespace holds a close note for it,
#     or (b) its close reason reads as a merge or a review verification, which is how
#     the dispatcher and the reviewer close a seat's beads (regex HEALTH_OTHER_CLOSER_REASON overrides
#     the default). A reason that opens '<repo> #N' and then says 'merged' (an optional
#     '(url)' between) is a merge close too; a worker's own 'Merged origin/... into ...'
#     does not open with a repo and number.
# Tools work:
#   - harness: installed, and ynh counts it trusted (ynh trust).
#   - ynm and bd respond.
#   - workspace: each folder the harness's workspace asks for is reachable. Folders
#     resolve from the installed harness's source path (the ynh trust entry), as
#     ynh does; only a harness that is not installed falls back to --dir.
#
# Beads section (not a check; it never changes the verdict): every bead updated in
# the last 14 days (--since <YYYY-MM-DD> overrides) that the seat was assigned or
# created, one line each with its status and whether the seat held it, made it or
# both, so the retro's charter-fit check needs no hand command. Beads the seat only
# commented on are not listed: bd has no commenter filter and its list JSON carries
# only a comment_count, so finding them costs one `bd comments <id>` per bead.
#
# Review fixes section (not a check; it never changes the verdict either): the seat's
# review-fix beads (label review-fix, assigned to the seat) updated since the same
# date, grouped by the miss:<kind> label the reviewer gave each one, with a count per kind,
# and each bead's "missed because ..." line from its comments, if the seat wrote one.
# A bead with no miss: label is grouped under "(no miss: label)". In the JSON,
# review_fixes: {<kind>: [{id, title, missed_because}]}. The list of kinds lives in the
# seat-conduct skill, references/review-fixes.md.
#
# Each check is pass, warn or fail with a one-line reason. Read-only: it changes
# neither the work graph nor memory.
#
# Run it from the Wheelhouse repository's root, or pass --dir <wheelhouse repo>.
# Output: JSON on stdout by default, {seat, week, weeks, ok, checks [{group, name,
# status, reason}]}, or a Markdown block with --format text. Diagnostics on stderr.
# Exit codes: 0 nothing failed, 1 bad args or no seat named, 2 not a Wheelhouse,
# 3 a tool it needs (jq, ynm, bd) is missing, 4 at least one check failed.
# HEALTH_NOW (epoch seconds) replaces the clock, for tests.
set -uo pipefail

usage() {
  cat <<'EOF2'
Usage: health.sh [--seat <name>] [--dir <wheelhouse repo>] [--week <YYYY-Www>]
                 [--weeks <n>] [--since <YYYY-MM-DD>] [--format json|text]
       health.sh <name> [...]

Checks a seat's record and tools, read-only. The seat is --seat <name> or the
name given bare; it defaults to $BEADS_ACTOR. --dir defaults to the current
directory. The check-in is fortnightly: close notes are checked for the cycle,
the --weeks ISO weeks (default 2) ending with --week (default the current ISO
week). --since <date> starts the beads section there (default 14 days ago). --format defaults to json. A bead with no close note is listed, never warned; exit 0 when
nothing fails, 4 when a check fails.
EOF2
}

seat="${BEADS_ACTOR:-}"
positional=""
dir="."
format="json"
week=""
weeks=2
beads_since=""
while [ $# -gt 0 ]; do
  case "$1" in
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --format) [ $# -ge 2 ] || { usage >&2; exit 1; }; format="$2"; shift 2 ;;
    --week) [ $# -ge 2 ] || { usage >&2; exit 1; }; week="$2"; shift 2 ;;
    --weeks) [ $# -ge 2 ] || { usage >&2; exit 1; }; weeks="$2"; shift 2 ;;
    --since) [ $# -ge 2 ] || { usage >&2; exit 1; }; beads_since="$2"; shift 2 ;;
    --help | -h) usage; exit 0 ;;
    -*) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
    *)
      [ -z "$positional" ] || { echo "more than one seat named: $positional and $1" >&2; usage >&2; exit 1; }
      positional="$1"; shift ;;
  esac
done
[ -z "$positional" ] || seat="$positional"
case "$format" in json | text) ;; *) echo "--format must be json or text" >&2; exit 1 ;; esac
now="${HEALTH_NOW:-$(date -u +%s)}"
[ -n "$week" ] || week=$(date -u -d "@$now" +%G-W%V 2>/dev/null || date -u -r "$now" +%G-W%V)
[[ "$week" =~ ^[0-9]{4}-W[0-9]{2}$ ]] || { echo "--week must look like 2026-W45" >&2; exit 1; }
[[ "$weeks" =~ ^[1-9][0-9]?$ ]] || { echo "--weeks must be a number from 1 to 99" >&2; exit 1; }
if [ -z "$beads_since" ]; then
  # GNU date takes -d @secs, BSD date -r secs.
  beads_since=$(date -u -d "@$((now - 14 * 86400))" +%F 2>/dev/null || date -u -r "$((now - 14 * 86400))" +%F)
fi
[[ "$beads_since" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "--since must look like 2026-10-26" >&2; exit 1; }
for tool in jq ynm bd; do
  command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required" >&2; exit 3; }
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=/dev/null
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found" >&2; exit 3; }
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || { echo "not a Wheelhouse (no $roster)" >&2; exit 2; }
if [ -z "$seat" ]; then
  echo "no seat: pass --seat <name> (or the name bare), or set BEADS_ACTOR. The seats here: $(jq -r '[.seats[].command] | join(", ")' "$roster")" >&2
  usage >&2
  exit 1
fi
entry=$(jq -c --arg s "$seat" '[.seats[] | select(.command == $s)][0] // empty' "$roster")
[ -n "$entry" ] || { echo "$seat is not a seat in the roster" >&2; exit 1; }
dir=$(cd "$dir" && pwd) || exit 2
cd "$dir" || exit 2
harness_dir="$dir/$(jq -r .harness <<<"$entry")"

limited() {
  local secs="$1"; shift
  if command -v perl >/dev/null 2>&1; then perl -e 'alarm shift; exec @ARGV' -- "$secs" "$@"; else "$@"; fi
}
beads() { limited 30 bd "$@" --json 2>/dev/null | jq -c '.data? // .' 2>/dev/null || echo '[]'; }

checks='[]'
add() { # group name status reason
  checks=$(jq -c --arg g "$1" --arg n "$2" --arg s "$3" --arg r "$4" '. + [{group: $g, name: $n, status: $s, reason: $r}]' <<<"$checks")
}
# Seconds since an ISO timestamp, with or without fractions; empty if unreadable.
age_of() {
  jq -nr --argjson now "$now" --arg t "${1:-}" \
    '($t | sub("\\.[0-9]+"; "") | try fromdateiso8601 catch null) as $e | if $e == null then "" else ($now - $e) end'
}
hours() { echo $(($1 / 3600)); }
# The installed harness's ynh trust entry; its source path says which checkout ynh
# works from (empty when ynh is missing or the harness is not installed).
tr=""
if command -v ynh >/dev/null 2>&1; then
  tr=$(limited 30 ynh trust --format json 2>/dev/null | jq -c --arg h "local/$seat" '[.[] | select(.harness == $h)][0] // null' 2>/dev/null)
fi
[ "$tr" != null ] || tr=""
src=""
[ -z "$tr" ] || src=$(jq -r '.source // ""' <<<"$tr")
# The Wheelhouse the seat really runs from: the installed harness's checkout, else --dir.
harness_dir="$dir/$(jq -r .harness <<<"$entry")"
wh_root="$dir"
if [ -n "$src" ] && [ -d "$src" ]; then harness_dir="$src"; wh_root=$(cd "$src/../.." && pwd); fi
# Where a repo: label's checkout is, from the repo-paths memory ("<repo> ../<repo>",
# relative to the Wheelhouse); the Wheelhouse's own label (its directory's name) is the Wheelhouse
# itself. Empty if unknown.
wh_name=$(basename "$wh_root")
repo_paths=$(ynm recall --namespace "$wh_name" --tags repo-paths --limit 1 --json 2>/dev/null | jq -r '.[0].content // ""' 2>/dev/null)
repo_path() {
  local r="$1" rel
  if [ "$r" = "$wh_name" ]; then echo "$wh_root"; return; fi
  rel=$(sed -nE "s/.*(^|[^A-Za-z0-9_-])${r} (\.\.?\/[A-Za-z0-9._\/-]+).*/\2/p" <<<"$repo_paths" | head -1 | sed -E 's/[.,;]+$//')
  [ -n "$rel" ] && [ -d "$wh_root/$rel" ] && (cd "$wh_root/$rel" && pwd)
}
# ERE matching a bead id whole: not preceded or followed by more id characters.
id_regex() {
  local e; e=$(sed -E 's/[.]/\\./g' <<<"$1")
  echo "(^|[^A-Za-z0-9_.-])${e}(\$|[^A-Za-z0-9_.-]|\\.(\$|[^A-Za-z0-9_]))"
}
stale_after=$((48 * 3600))

# --- Record: claims ---------------------------------------------------------
claims=$(beads list --status in_progress --assignee "$seat" --limit 0)
if [ "$(jq length <<<"$claims")" = 0 ]; then
  add record claims pass "no claims in progress"
else
  while IFS= read -r b; do
    id=$(jq -r .id <<<"$b")
    started=$(age_of "$(jq -r '.started_at // .created_at // ""' <<<"$b")")
    if [ -z "$started" ]; then add record "claim:$id" warn "no start time on the bead, so its age is unknown"; continue; fi
    if [ "$started" -le "$stale_after" ]; then
      add record "claim:$id" pass "in progress for $(hours "$started")h, under 48h"; continue
    fi
    h=$(hours "$started")
    upd=$(age_of "$(jq -r '.updated_at // ""' <<<"$b")")
    if [ -n "$upd" ] && [ "$upd" -le "$stale_after" ]; then
      add record "claim:$id" pass "in progress ${h}h, updated $(hours "$upd")h ago"; continue
    fi
    rname=$(jq -r --arg n "$wh_name" '[(.labels // [])[] | select(startswith("repo:")) | ltrimstr("repo:")][0] // $n' <<<"$b")
    rpath=$(repo_path "$rname")
    if [ -z "$rpath" ]; then
      add record "claim:$id" warn "in progress ${h}h with no update; commits not checked: no checkout found for repo:$rname"; continue
    fi
    if [ -n "$(git -C "$rpath" log --all --since="@$((now - stale_after))" -E --grep="$(id_regex "$id")" --format=%h -1 2>/dev/null)" ]; then
      add record "claim:$id" pass "in progress ${h}h, a commit in $rname names it within 48h"; continue
    fi
    pr=$(jq -r '(.notes // "") | [scan("https://github.com/[^ /]+/[^ /]+/pull/[0-9]+")] | last // ""' <<<"$b")
    if [ -n "$pr" ]; then
      prj=$(limited 20 gh pr view "$pr" --json state,updatedAt 2>/dev/null || true)
      state=$(jq -r '.state // ""' <<<"${prj:-null}" 2>/dev/null)
      pru=$(age_of "$(jq -r '.updatedAt // ""' <<<"${prj:-null}" 2>/dev/null)")
      case "$state" in
        OPEN) add record "claim:$id" pass "in progress ${h}h, waiting on open PR $pr"; continue ;;
        MERGED | CLOSED)
          if [ -n "$pru" ] && [ "$pru" -le "$stale_after" ]; then add record "claim:$id" pass "in progress ${h}h, PR $pr active within 48h"; continue; fi ;;
        *) add record "claim:$id" warn "in progress ${h}h with no other sign of work; PR $pr state unknown (gh could not say)"; continue ;;
      esac
    fi
    add record "claim:$id" fail "stale: in progress ${h}h, no update, no commit in $rname and no PR activity within 48h"
  done < <(jq -c '.[]' <<<"$claims")
fi

# --- Record: the patrol's record-sensor counts -------------------------------
rsfile="${HEALTH_RECORD_SENSORS:-$wh_root/.wheelhouse/record-sensors.json}"
if [ ! -f "$rsfile" ]; then
  add record record-sensors warn "no stored results at $rsfile: no patrol has run, so the record has not been checked (not a clean record)"
elif ! rs=$(jq -c --argjson now "$now" '
    ((($now - .at) / 60) | floor) as $age
    | {age: $age, interval: .interval_minutes, stale: ($age > 2 * .interval_minutes),
       above: [.sensors | to_entries[] | select((.value.count // 0) > 0) | "\(.key) \(.value.count)"],
       errored: [.sensors | to_entries[] | select(.value.error != null) | "\(.key) (\(.value.error))"]}' "$rsfile" 2>/dev/null); then
  add record record-sensors warn "$rsfile could not be read as the patrol's results"
else
  rsnote=""
  [ "$(jq -r '.above | length' <<<"$rs")" = 0 ] || rsnote="$rsnote; above zero: $(jq -r '.above | join(", ")' <<<"$rs")"
  [ "$(jq -r '.errored | length' <<<"$rs")" = 0 ] || rsnote="$rsnote; could not be counted: $(jq -r '.errored | join(", ")' <<<"$rs")"
  [ "$(jq -r .stale <<<"$rs")" != true ] || rsnote="$rsnote; results are $(jq -r .age <<<"$rs") minutes old, over twice the patrol's $(jq -r .interval <<<"$rs")-minute interval"
  if [ -n "$rsnote" ]; then add record record-sensors warn "${rsnote#; }"
  else add record record-sensors pass "every sensor counted zero, $(jq -r .age <<<"$rs") minutes ago"; fi
fi

# --- Record: handoff --------------------------------------------------------
ho=$(ynm recall --namespace "seat/$seat" --subject "seat:$seat" --tags handoff --limit 1 --json 2>/dev/null | jq -c '.[0] // null' 2>/dev/null)
if [ -z "$ho" ] || [ "$ho" = null ]; then
  add record handoff warn "no handoff note (fine if the last session ended cleanly)"
else
  a=$(age_of "$(jq -r '.updatedAt // ""' <<<"$ho")")
  if [ -z "$a" ]; then add record handoff warn "handoff note present, age unknown"
  elif [ "$a" -gt $((14 * 86400)) ]; then add record handoff warn "handoff note is $((a / 86400)) days old: pick up from it and retire it"
  else add record handoff pass "handoff note present, $(hours "$a")h old"; fi
fi

# --- Record: close notes for the cycle's closed beads -----------------------
window=$(jq -nc --arg w "$week" --argjson k "$weeks" '
  ($w | capture("(?<y>[0-9]{4})-W(?<n>[0-9]{2})")) as $c
  | ([($c.y | tonumber), 0, 4, 0, 0, 0, 0, 0] | mktime) as $jan4
  | ($jan4 | gmtime | .[6]) as $wd
  | ($jan4 - ((($wd + 6) % 7) * 86400) + (($c.n | tonumber) - 1) * 7 * 86400) as $start
  | {start: ($start - ($k - 1) * 7 * 86400), end: ($start + 7 * 86400)}')
span="$week"; [ "$weeks" = 1 ] || span="the $weeks weeks to $week"
other_reason="${HEALTH_OTHER_CLOSER_REASON:-^(PR merged|Merged: |Merged in |Done: .*merged|Verified|Re-checked|Re-reviewed|Review fix verified)|merged \\(squash\\)|^[a-z][a-z-]* #[0-9]+( \\([^)]*\\))? merged}"
# ynm recall caps --limit at 200, so bound both recalls to the window with --since
# (a week of slack before its start, for a note written before the bead closed).
since=$(jq -r '(.start - 7 * 86400) | strftime("%Y-%m-%dT%H:%M:%SZ")' <<<"$window")
mine=$(ynm recall --namespace "seat/$seat" --tags close-note --since "$since" --limit 200 --json 2>/dev/null | jq -c '[.[].subject]' 2>/dev/null)
[ -n "$mine" ] || mine='[]'
others=$(ynm recall --tags close-note --since "$since" --limit 200 --json 2>/dev/null | jq -c --arg ns "seat/$seat" '[.[] | select(.namespace != $ns) | .subject]' 2>/dev/null)
[ -n "$others" ] || others='[]'
closed_all=$(beads list --status closed --assignee "$seat" --limit 0 | jq -c --argjson w "$window" --argjson o "$others" --arg re "$other_reason" '
  [.[] | select(.closed_at != null)
    | select((.closed_at | sub("\\.[0-9]+"; "") | try fromdateiso8601 catch 0) as $t | $t >= $w.start and $t < $w.end)
    | select(.id as $i | ($o | index($i)) == null)
    | select(((.close_reason // "") | test($re)) | not)
]')
# bd names no closer, so a bead of the seat with its own close note is counted and the rest are only listed.
closed=$(jq -c --argjson n "$mine" '[.[] | select(.id as $i | ($n | index($i)) != null)]' <<<"$closed_all")
unknown=$(jq -c --argjson n "$mine" '[.[] | select((.id as $i | ($n | index($i)) != null) | not)]' <<<"$closed_all")
if [ "$(jq length <<<"$closed")" = 0 ]; then
  add record close-notes pass "no beads of $seat closed in $span have a close note (bd records no closer, so a missing note cannot be proved)"
else
  add record close-notes pass "$(jq length <<<"$closed") beads of $seat closed in $span have a close note"
fi
if [ "$(jq length <<<"$unknown")" != 0 ]; then
  add record closer-unknown pass "closer unknown for $(jq length <<<"$unknown") beads assigned to $seat and closed in $span (bd records no closer), with no close note: $(jq -r 'map(.id) | join(", ")' <<<"$unknown"). If you closed one, write its close note"
fi

# --- Tools ------------------------------------------------------------------
if command -v ynh >/dev/null 2>&1; then
  if [ -z "$tr" ]; then
    add tools harness fail "local/$seat is not installed (ynh install harnesses/$seat)"
  else
    st=$(jq -r .state <<<"$tr")
    case "$st" in
      accepted | no-commands) add tools harness pass "local/$seat installed and trusted ($st)" ;;
      *) add tools harness fail "local/$seat installed but ynh counts it $st: ynh trust accept local/$seat" ;;
    esac
  fi
else
  add tools harness fail "ynh is not on the path"
fi
if limited 30 ynm status >/dev/null 2>&1; then add tools ynm pass "ynm responds"; else add tools ynm fail "ynm status failed"; fi
if limited 30 bd list --limit 1 --json >/dev/null 2>&1; then add tools bd pass "bd responds"; else add tools bd fail "bd list failed"; fi
plugin="$harness_dir/.agents/harness/plugin.json"
if [ -f "$plugin" ]; then
  n=0
  while IFS= read -r w; do
    n=$((n + 1))
    p="$harness_dir/$w"
    if [ -d "$p" ]; then add tools "workspace:$(basename "$w")" pass "$(cd "$p" && pwd) reachable"
    else add tools "workspace:$(basename "$w")" fail "$p is missing"; fi
  done < <(jq -r '.workspace[]? // empty' "$plugin" 2>/dev/null)
  [ "$n" -gt 0 ] || add tools workspace pass "the harness asks for no workspace folders"
else
  add tools workspace fail "no $plugin"
fi

# --- Beads: updated since the date, assigned to or created by the seat --------
# A failed, timed-out or unparseable read is reported as such (beads null, beads_error set),
# never as an empty list: "None" is printed only when bd answered with one.
beads_error=""
# A failed mktemp (a read-only temp directory) must not stop bd from running: send its stderr nowhere.
tmp_err=$(mktemp 2>/dev/null) || tmp_err=/dev/null
raw=$(limited 30 bd list --all --updated-after "$beads_since" --limit 0 --json 2>"$tmp_err")
rc=$?
if [ "$rc" -ne 0 ]; then
  beads_error="bd list exited $rc: $(head -n1 "$tmp_err" | tr -d '\r')"
  [ "$rc" -eq 142 ] && beads_error="bd list timed out after 30 seconds"
  recent=null
else
  recent=$(jq -c --arg s "$seat" '(.data? // .) as $l
    | if ($l | type) != "array" then error("not a list") else . end
    | [$l[] | select(.assignee == $s or .created_by == $s)
      | {id, status, title,
         role: (if .assignee == $s and .created_by == $s then "both" elif .assignee == $s then "assigned" else "created" end)}]
    | sort_by(.id)' <<<"$raw" 2>/dev/null)
  if [ -z "$recent" ]; then recent=null; beads_error="bd list answered with something that is not a list of beads"; fi
fi
[ "$tmp_err" = /dev/null ] || rm -f "$tmp_err"

# --- Review fixes: grouped by miss: label --------------------------------------
fixes_error=""
fraw=$(limited 30 bd list --all --label review-fix --assignee "$seat" --updated-after "$beads_since" --limit 0 --json 2>/dev/null)
frc=$?
fixes=null
if [ "$frc" -ne 0 ]; then
  fixes_error="bd list exited $frc"
else
  flist=$(jq -c '(.data? // .) | if type == "array" then . else error("not a list") end' <<<"$fraw" 2>/dev/null)
  if [ -z "$flist" ]; then fixes_error="bd list answered with something that is not a list of beads"
  else
    fixes='{}'
    while IFS= read -r fb; do
      [ -n "$fb" ] || continue
      fid=$(jq -r .id <<<"$fb")
      # The last comment with a line that opens "missed because" (any case).
      mb=$(limited 20 bd comments "$fid" --json 2>/dev/null | jq -r '[(.data? // .)[]? | (.text // "") | split("\n")[] | select(test("^\\s*missed because"; "i"))] | last // ""' 2>/dev/null)
      kind=$(jq -r '[(.labels // [])[] | select(startswith("miss:"))][0] // "(no miss: label)"' <<<"$fb")
      fixes=$(jq -c --arg k "$kind" --arg mb "$mb" --argjson b "$fb" \
        '.[$k] = ((.[$k] // []) + [{id: $b.id, title: $b.title, missed_because: $mb}])' <<<"$fixes")
    done < <(jq -c 'sort_by(.id)[]' <<<"$flist")
  fi
fi

json=$(jq -n --arg seat "$seat" --arg week "$week" --argjson weeks "$weeks" --arg since "$beads_since" --argjson beads "$recent" --arg beads_error "$beads_error" --argjson fixes "$fixes" --arg fixes_error "$fixes_error" --argjson checks "$checks" \
  '{seat: $seat, week: $week, weeks: $weeks, since: $since, beads: $beads} + (if $beads_error == "" then {} else {beads_error: $beads_error} end) + {review_fixes: $fixes} + (if $fixes_error == "" then {} else {review_fixes_error: $fixes_error} end) + {ok: ([$checks[] | select(.status == "fail")] | length == 0), checks: $checks}')
if [ "$format" = json ]; then
  echo "$json"
else
  jq -r '
    "# Health: \(.seat), \(.week)\n",
    (.checks | group_by(.group) | sort_by(if .[0].group == "record" then 0 else 1 end)[]
      | (if .[0].group == "record" then "## Record is true\n" else "## Tools work\n" end),
        (map("- \(.status | ascii_upcase) \(.name): \(.reason)") | join("\n")) + "\n"),
    (if .beads == null then "## Beads since \(.since)\n\nCould not read the work graph: \(.beads_error)\n"
     elif (.beads | length) == 0 then "## Beads since \(.since)\n\nNone assigned to or created by \(.seat).\n"
     else "## Beads since \(.since), assigned or created (\(.beads | length))\n\n" + (.beads | map("- \(.id) [\(.status)] \(.role): \(.title)") | join("\n")) + "\n" end),
    (if .review_fixes == null then "## Review fixes since \(.since)\n\nCould not read the work graph: \(.review_fixes_error)\n"
     elif (.review_fixes | length) == 0 then "## Review fixes since \(.since)\n\nNo review fixes for \(.seat).\n"
     else "## Review fixes since \(.since), by miss: label\n\n" + (.review_fixes | to_entries | sort_by(.key)
       | map("### \(.key) (\(.value | length))\n" + (.value | map("- \(.id): \(.title)" + (if .missed_because == "" then "" else "\n  " + .missed_because end)) | join("\n"))) | join("\n\n")) + "\n" end),
    (if .ok then "Nothing failed." else "Failed: \([.checks[] | select(.status == "fail") | .name] | join(", "))." end)
  ' <<<"$json"
fi
[ "$(jq -r .ok <<<"$json")" = true ] && exit 0
exit 4
