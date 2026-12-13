#!/usr/bin/env bash
# Pushes the work graph to its Dolt remote: the optional scheduled push, for a Wheelhouse that turned
# bd's auto-push off (dolt.auto-push: false in .beads/config.yaml) because a push after every write
# can hold bd's single-writer gate. The patrol watch (the patrol-watch skill) runs it on every tick,
# and a seat may run it when it wakes. It is bounded, so a busy bd costs one wait and never hangs the
# patrol, and it never loops. It refuses to run without perl on PATH (reported as "failed"), because
# `limited` would then run bd with no time limit.
#
# Prints one JSON line: {"push": "pushed"|"timeout"|"failed", "detail": "<first line of bd's output>"}.
# A push that times out or fails is reported, not retried: the next run pushes again. The remote lags
# the local graph by no fixed bound: while a watch runs, a write can wait out the push already in
# flight (up to --secs), the watch's sleep, the next patrol (its own run time) and the next push, and
# longer while a watch has expired and is not yet re-armed. With no watch running there is no bound.
#
# Usage: bd-push.sh [--dir <wheelhouse repo>] [--secs <seconds, default 120>]
# Exit codes: 0 pushed, 1 bad args, 2 not a Wheelhouse (no .beads/), 3 timeout or failed.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh" 2>/dev/null || { echo "bd-push: wheelhouse-lib.sh not found beside $0" >&2; exit 3; }

dir="."; secs=120
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) sed -n '2,/^set -uo/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
    --dir | --secs)
      [ $# -ge 2 ] || { echo "bd-push: $1 needs a value" >&2; exit 1; }
      case "$1" in --dir) dir="$2" ;; --secs) secs="$2" ;; esac
      shift 2 ;;
    *) echo "bd-push: unknown argument: $1" >&2; exit 1 ;;
  esac
done
[[ "$secs" =~ ^[0-9]+$ ]] && [ "$secs" -gt 0 ] || { echo "bd-push: --secs must be a positive number" >&2; exit 1; }
[ -d "$dir/.beads" ] || { echo "bd-push: $dir has no .beads/" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "bd-push: jq is required" >&2; exit 3; }

cd "$dir" || exit 2
if command -v perl >/dev/null 2>&1; then
  wl_capture limited "$secs" bd dolt push
  rc=$?
  detail=$(printf '%s\n%s\n' "$WL_OUT" "$WL_ERR" | awk 'NF {print; exit}')
else
  rc=127
  detail="no perl on PATH; refusing an unbounded push"
fi
case "$rc" in
  0) state=pushed ;;
  124 | 137 | 142) state="timeout" ;;
  *) state=failed ;;
esac
jq -nc --arg s "$state" --arg d "$detail" '{push: $s, detail: $d}'
[ "$state" = pushed ] || exit 3
