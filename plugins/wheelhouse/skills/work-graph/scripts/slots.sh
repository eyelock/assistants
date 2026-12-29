#!/usr/bin/env bash
# How many more sessions may start now: the one count the seat runner, the dispatcher and the desk share, so no
# charter holds a number. From one `ynh ps`:
#
#   {"wheelhouse": {"live": N, "limit": N}, "machine": {"live": N, "limit": N}, "free": N}
#
#   wheelhouse.live   live and orphaned sessions whose harness is a seat of this Wheelhouse (every roster seat,
#                     the desk too, and a seat on trial), so local--<command> or <source>--<command>
#   wheelhouse.limit  wheelhouse.json limits.sessions (default 9)
#   machine.live      every live and orphaned session `ynh ps` lists
#   machine.limit     YNH_DELEGATION_MAX_LIVE, the limit ynh itself holds delegations to, else 16
#   free              the smaller of the two remainders, never below 0
#
# An orphaned run's owner is gone but its process still runs, so it holds its slot. An idle endpoint is no
# process and is not counted, nor is a subagent, which `ynh ps` does not list. ynh refuses only a delegation
# past its limit, never a plain `ynh run`, so whoever starts a run asks here first.
#
# A failed read gives no free slot: free is 0, the live counts are null, the reason goes to stderr and the exit
# code is not 0. So a caller that reads only `free` starts nothing.
#
# Usage: slots.sh [--dir <wheelhouse>]
# Exit: 0 counted, 1 bad args, 2 not a Wheelhouse, 3 jq or ynh missing, or a read failed (ynh ps, the roster,
# wheelhouse.json or YNH_DELEGATION_MAX_LIVE).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
[ -f "$here/wheelhouse-lib.sh" ] && . "$here/wheelhouse-lib.sh"
type wl_loaded >/dev/null 2>&1 || { echo "slots.sh: wheelhouse-lib.sh not found beside $0" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="slots.sh: "

usage() { echo "Usage: slots.sh [--dir <wheelhouse>]"; }

dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ -n "${2:-}" ] || { echo "slots.sh: --dir needs a path" >&2; exit 1; }; dir=$2; shift 2 ;;
    -h | --help) usage; exit 0 ;;
    *) echo "slots.sh: unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

wlimit=null
mlimit=null
# fail <exit code> <why>: no free slot.
fail() {
  printf '{"wheelhouse":{"live":null,"limit":%s},"machine":{"live":null,"limit":%s},"free":0}\n' "$wlimit" "$mlimit"
  echo "slots.sh: $2" >&2
  exit "$1"
}

command -v jq >/dev/null 2>&1 || fail 3 "jq is needed"
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || fail 2 "not a Wheelhouse (no $roster)"

max=${YNH_DELEGATION_MAX_LIVE:-16}
[[ "$max" =~ ^[1-9][0-9]*$ ]] || fail 3 "YNH_DELEGATION_MAX_LIVE is '$max': want a whole number above 0"
mlimit=$max

limits=$(wl_conf limits "$dir") &&
  wlimit_read=$(jq -er '.sessions | select(type == "number" and . >= 1 and . == floor)' <<<"$limits" 2>/dev/null) ||
  fail 3 "could not read limits.sessions (a whole number above 0) from $dir/wheelhouse.json"
wlimit=$wlimit_read

seats=$(jq -ce '[.seats[].command]' "$roster" 2>/dev/null) || fail 3 "could not read the seats in $roster"
# A seat on trial has a harness on the branch and no roster entry yet.
for f in "$dir"/harnesses/*/AGENTS.md; do
  [ -f "$f" ] || continue
  c=$(basename "$(dirname "$f")")
  seats=$(jq -c --arg c "$c" '. + [$c] | unique' <<<"$seats") || fail 3 "could not list the seats"
done

command -v ynh >/dev/null 2>&1 || fail 3 "ynh is needed"
wl_capture limited "$WL_YNH_SECS" ynh ps --json || fail 3 "ynh ps failed (exit $?): ${WL_ERR%%$'\n'*}"

jq -ce --argjson seats "$seats" --argjson w "$wlimit" --argjson m "$mlimit" '
  if (.sessions | type) != "array" then error("no session list") else . end
  | [.sessions[] | select(.status == "live" or .status == "orphaned") | .harness // ""] as $live
  | ($live | map(select((split("--") | last) as $n | $seats | index($n))) | length) as $wl
  | { wheelhouse: {live: $wl, limit: $w}, machine: {live: ($live | length), limit: $m},
      free: ([([$w - $wl, $m - ($live | length)] | min), 0] | max) }' \
  <<<"$WL_OUT" 2>/dev/null || fail 3 "could not read the listing from ynh ps"
