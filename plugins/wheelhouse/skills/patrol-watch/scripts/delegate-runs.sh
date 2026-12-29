#!/usr/bin/env bash
# The net for a session's own delegate runs: prints, as one JSON line each, a run the session started that
# has stopped running, and a question a delegate is waiting on, so a missed completion notice or question
# still reaches the parent within one tick. It reads only `ynh ps`, never ynh's delegation records.
#
#   {"kind":"delegate-ended","harness","status","session_id","bead"}   once for each run (status ended,
#                                                                     dead or orphaned; bead only if named)
#   {"kind":"delegate-question","delegate","handle","question","asked_at"}   once for each handle and asked_at
#
# The first run for an owner saves the runs already stopped without printing them, and prints any question
# already open. The memory is .wheelhouse/delegate-runs/<owner>.json, one file for each owner, so sessions
# never share it.
# Usage: delegate-runs.sh [--dir <wheelhouse>] [--owner <session>]
#   The owner is --owner, else $YNH_SESSION_ID (an id or a ynh:<id> address).
# Exit: 0 done, 1 unknown argument, 2 not a Wheelhouse, 3 no owner, jq or ynh missing or ynh failed,
# 4 could not save (the lines are printed first, so they come again rather than be lost).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/../../work-graph/scripts/wheelhouse-lib.sh" "$here/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found in the work-graph skill's scripts folder or beside $0" >&2; exit 3; }
# shellcheck disable=SC2034  # read by die, in the library
WL_PREFIX="delegate-runs: "

dir=.; owner=${YNH_SESSION_ID:-}
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir=${2:?--dir needs a path}; shift 2 ;;
    --owner) owner=${2:?--owner needs a session}; shift 2 ;;
    *) die 1 "unknown argument: $1" ;;
  esac
done
owner=${owner#ynh:}
case "$owner" in
  "") die 3 "no session id: YNH_SESSION_ID is not set, pass --owner <session>" ;;
  -*) die 3 "not a session id: $owner" ;;
esac
need jq
need ynh
[ -d "$dir/.beads" ] || die 2 "$dir is not a Wheelhouse (no .beads/)"
dir=$(cd "$dir" && pwd)
state="$dir/.wheelhouse/delegate-runs/${owner//[^A-Za-z0-9._-]/_}.json"

# ps_rows <ynh ps arguments...>: the listing in ROWS, or exits 3 with why (ynh's error message when it gave one).
ps_rows() {
  wl_capture limited "$WL_YNH_SECS" ynh ps "$@" --json
  local rc=$? why
  if [ $rc -eq 0 ] && jq -e '.sessions | type == "array"' <<<"$WL_OUT" >/dev/null 2>&1; then ROWS=$WL_OUT; return 0; fi
  # ynh writes its error JSON to stderr. WL_ERR is cut short, so a long one may not parse.
  why=$(jq -r '.error.message // empty' <<<"$WL_ERR" 2>/dev/null)
  [ -n "$why" ] || why=$(printf '%s' "${WL_ERR:-$WL_OUT}" | head -n1)
  die 3 "ynh ps failed (exit $rc): ${why:-no output}"
}
ps_rows --all --owner "$owner"; runs=$ROWS
ps_rows "$owner"; own=$ROWS

old='null'; [ -f "$state" ] && old=$(jq -c 'select(type == "object")' "$state" 2>/dev/null)
[ -n "$old" ] || old='null'

result=$(jq -cn --argjson old "$old" --argjson runs "$runs" --argjson own "$own" -f "$here/delegate-runs.jq") ||
  die 3 "could not read the listing from ynh ps"
jq -c '.news[]' <<<"$result"

mkdir -p "${state%/*}" && { [ -f "$dir/.wheelhouse/.gitignore" ] || printf '*\n' >"$dir/.wheelhouse/.gitignore"; } &&
  jq -c '.state' <<<"$result" >"$state.new" && mv "$state.new" "$state" || die 4 "could not save $state"
