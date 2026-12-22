#!/usr/bin/env bash
# The standard Wheelhouse report: a blockers-first board over the initiative map, built only from
# the record (beads, ynh ps, the patrol snapshot), never from a seat's recollection.
#
#   report.sh [--since TIME] [--stall-hours N] [--json] [--map] [--no-save] [--dir DIR]
#   report.sh --stalls [--repeat] [--no-save] [--dir DIR]
#
# Sections, in this order, each line naming the bead with a synopsis and the pull request as a
# short-form link:
#   1. Needs you   open beads in the humans' inbox, oldest first, with age. A merge bead shows only
#                  when its pull request is out of draft and CI is green; the rest are counted. A pull
#                  request with no merge bead also shows here, as a ready-to-merge row, when it is out
#                  of draft and green and its work bead's latest review note is a "review <sha7> ✅"
#                  (what ready-for-merge.sh now writes in place of a merge bead).
#   2. Blocked     open beads waiting on an open bead, what blocks them and since when.
#   3. Stalled     (the overnight case) ready beads while a worker slot is free; a pull request with
#                  no movement for N hours (default 4); a review fix pushed with no re-review open;
#                  a pull request with no review bead; a seat holding its session (a file in
#                  .wheelhouse/sessions) with no live session; a patrol older than twice its interval. (Record sensors are the wake's,
#                  not repeated here.)
#   4. In play     each open pull request: stage (building, in review, fix needed, ready to
#                  merge; read from the latest "review <sha7> ✅|❌|❓" note on the work bead, else from
#                  review and merge beads), owner seat, last movement, CI.
#   5. Done        beads closed and pull requests merged since the last report (the stored
#                  timestamp in .wheelhouse/report.json) or --since.
# The board is one screen: each section shows its first few lines and folds the rest to "and N more"
# (--json has them all). The initiative map (initiatives.sh, beside this script) is left out unless
# asked: the desk runs --map after the inbox to append it here.
#
# "Movement" of a pull request is the latest update of any bead that names it (its work bead, review
# bead, review fix beads, merge bead): the patrol snapshot holds no push times.
# A seat held by a session hold file is live when ynh ps has a session whose harness is local--<seat>;
# a delegate runs under its parent's harness name, so that line asks for a check rather than
# declaring the seat dead, and only fires when the seat has held its session more than N hours.
#
# Every read is bounded (REPORT_BD_SECS, default WL_BD_SECS; REPORT_PS_SECS, default WL_YNH_SECS;
# REPORT_MAP_SECS, default 60). A read that fails or times out is listed under "Could not read" and
# the section built from it says so: a failed read is never shown as an empty section. The stored
# timestamp moves only after a report with every read made, and never with --since or --no-save.
# --stalls: only section 3, for the hourly check: prints the stall lines NEW since the last --stalls
# run (a stall is named by its kind and pull request or bead, so its growing age is not news), or what
# could not be read; prints nothing when there is nothing new; never saves the report timestamp. It
# exits 10 when there are new stalls, 11 when a read failed (stalls unknown), else 0. The stalls it
# has shown are kept in .wheelhouse/stalls.json (only after a full read, never with --no-save); a
# stall that clears is forgotten, so it is news again if it returns. --repeat shows every stall
# and keeps nothing. On 10, wake the dispatcher with the lines.
# --since TIME: epoch seconds, ISO 8601, or Nh/Nd/Nm ago. --json: the whole report as JSON.
# REPORT_WORKER_CAP (default 3) is the number of worker slots the idle line counts against.
# Read-only except the timestamps. Exit: 0 printed (even with unread parts), 1 bad args,
# 2 not a Wheelhouse, 3 jq or bd missing.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="report.sh: "

dir=.; since=""; json=0; stalls=0; map=0; save=1; repeat=0; hours=${REPORT_STALL_HOURS:-4}
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir=${2:-}; shift ;;
    --since) since=${2:-}; shift ;;
    --stall-hours) hours=${2:-}; shift ;;
    --json) json=1 ;;
    --map) map=1 ;;
    --no-map) map=0 ;;
    --repeat) repeat=1 ;;
    --stalls) stalls=1; map=0 ;;
    --no-save) save=0 ;;
    -h|--help) sed -n '2,/^set -u/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
    *) die 1 "unknown option $1" ;;
  esac
  shift
done
case "$hours" in ''|*[!0-9]*) die 1 "--stall-hours needs a whole number" ;; esac
[ -d "$dir/.beads" ] || die 2 "$dir is not a Wheelhouse (no .beads/)"
need jq; need bd
dir=$(cd "$dir" && pwd)

now=$(date +%s)
state="$dir/.wheelhouse/report.json"
if [ -n "$since" ]; then
  case "$since" in
    *[!0-9]*)
      if [[ "$since" =~ ^([0-9]+)([mhd])$ ]]; then
        n=${BASH_REMATCH[1]}; case "${BASH_REMATCH[2]}" in m) n=$((n*60)) ;; h) n=$((n*3600)) ;; d) n=$((n*86400)) ;; esac
        since=$((now-n))
      else
        since=$(jq -nr --arg t "$since" '$t | sub("\\.[0-9]+";"") | fromdateiso8601' 2>/dev/null) ||
          die 1 "--since: not a time: $since"
      fi ;;
  esac
  save=0; sincefrom="--since"
elif [ -f "$state" ] && s=$(jq -r '.at // empty' "$state" 2>/dev/null) && [ -n "$s" ]; then
  since=$s; sincefrom="the last report"
else
  since=$((now-86400)); sincefrom="a day ago (no earlier report)"
fi

# Reads land in variables, never in temp files. unread holds one JSON object per failed read.
unread=""
note_unread() { unread="$unread$(jq -nc --arg w "$1" --arg y "$2" '{what:$w,why:$y}')"$'\n'; }
# read_into VAR WHAT SECS CMD...: CMD's stdout goes to VAR; on failure VAR is empty and why is recorded.
read_into() {
  local var=$1 what=$2 secs=$3 why rc; shift 3
  wl_capture limited "$secs" "$@"; rc=$?
  if [ "$rc" = 0 ]; then printf -v "$var" '%s' "$WL_OUT"; return 0; fi
  why="failed (exit $rc): $(printf '%s' "$WL_ERR" | head -1 | cut -c1-120)"
  [ "$rc" = 142 ] && why="timed out after ${secs}s"
  note_unread "$what" "$why"; printf -v "$var" '%s' ""; return 1
}

# From here on the script works from the Wheelhouse's own folder; every path below is absolute.
cd "$dir" || die 2 "cannot enter $dir"
r_beads=""; r_ps=""; r_map=""
read_into r_beads beads "${REPORT_BD_SECS:-$WL_BD_SECS}" bd list --all --json -n 0 &&
  { jq -e 'type == "array"' >/dev/null 2>&1 <<<"$r_beads" || { note_unread beads "bd printed something that is not a list"; r_beads=""; }; }
[ -n "$r_beads" ] || r_beads='[]'
read_into r_ps "ynh ps" "${REPORT_PS_SECS:-$WL_YNH_SECS}" ynh ps --json &&
  { jq -e '.sessions | type == "array"' >/dev/null 2>&1 <<<"$r_ps" || { note_unread "ynh ps" "printed no session list"; r_ps=""; }; }
[ -n "$r_ps" ] || r_ps='{"sessions":[]}'

# The seats' session holds: local files, one for each seat that holds its session (session.sh). An unreadable one is
# named, never dropped; none at all is an empty list.
r_holds='[]'
if compgen -G "$dir/.wheelhouse/sessions/*.json" >/dev/null; then
  r_holds=$(for f in "$dir"/.wheelhouse/sessions/*.json; do
    s=$(basename "$f" .json)
    jq -c --arg s "$s" '{seat: $s, started: .started}' "$f" 2>/dev/null || echo "{\"seat\":\"$s\",\"started\":null}"
  done | jq -sc '.' 2>/dev/null) || { note_unread "session holds" "could not read .wheelhouse/sessions"; r_holds='[]'; }
fi

patrol="$dir/.wheelhouse/patrol.json"
if [ -f "$patrol" ] && jq -e '.repos' "$patrol" >/dev/null 2>&1; then r_patrol=$(cat "$patrol")
else
  note_unread "patrol snapshot" "$( [ -f "$patrol" ] && echo 'unreadable' || echo 'missing: no patrol has run here' ): $patrol"
  r_patrol='{}'
fi

mapjson=null
if [ "$map" = 1 ]; then
  read_into r_map "initiative map" "${REPORT_MAP_SECS:-60}" bash "$here/initiatives.sh" --dir "$dir" --orphans-shown 5
  [ -n "$r_map" ] && mapjson=$(jq -Rs . <<<"$r_map")
fi

report=$(jq -n --slurpfile beads <(printf '%s' "$r_beads") --slurpfile ps <(printf '%s' "$r_ps") \
  --slurpfile patrol <(printf '%s' "$r_patrol") --slurpfile holds <(printf '%s' "$r_holds") --slurpfile unread <(printf '%s' "$unread") \
  --argjson now "$now" --argjson since "$since" --arg sincefrom "$sincefrom" --argjson hours "$hours" \
  --argjson cap "${REPORT_WORKER_CAP:-3}" --argjson map "$mapjson" -f "$here/report-build.jq") ||
  die 3 "could not build the report"

if [ "$stalls" = 1 ]; then
  seen="$dir/.wheelhouse/stalls.json"; seenkeys='[]'
  if [ "$repeat" = 0 ] && [ -f "$seen" ]; then seenkeys=$(jq -c '.keys // []' "$seen" 2>/dev/null) || seenkeys='[]'; fi
  jq -r --argjson seen "$seenkeys" '(.unread[] | "could not read \(.what): \(.why)"),
    (.stalled.items[] | select(("\(.kind):\(.key)") as $k | ($seen | index($k)) == null) | "[\(.kind)] \(.text)")' <<<"$report"
  if jq -e '.unread | length > 0' >/dev/null <<<"$report"; then exit 11; fi
  keys=$(jq -c '[.stalled.items[] | "\(.kind):\(.key)"]' <<<"$report")
  new=$(jq -n --argjson seen "$seenkeys" --argjson keys "$keys" '$keys | map(select(. as $k | ($seen | index($k)) == null)) | length')
  if [ "$save" = 1 ] && [ "$repeat" = 0 ]; then
    mkdir -p "$dir/.wheelhouse" && jq -nc --argjson at "$now" --argjson keys "$keys" '{at:$at,keys:$keys}' >"$seen" 2>/dev/null || true
  fi
  [ "$new" -gt 0 ] && exit 10
  exit 0
elif [ "$json" = 1 ]; then printf '%s\n' "$report"
else
  jq -r --argjson now "$now" --argjson hours "$hours" -f "$here/report-render.jq" <<<"$report"
fi

if [ "$save" = 1 ] && [ -z "$unread" ]; then
  mkdir -p "$dir/.wheelhouse" && jq -nc --argjson at "$now" '{at:$at}' >"$state" 2>/dev/null || true
fi
exit 0
