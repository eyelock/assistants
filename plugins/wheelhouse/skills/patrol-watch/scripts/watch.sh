#!/usr/bin/env bash
# Runs patrol.sh every INTERVAL seconds and prints only news, one line per change. Each tick it also runs
# the work-graph skill's bd-push.sh (`bd dolt push` bounded to 120s; in proxied-server mode `dolt_push`, then, every BD_PUSH_GC_EVERY minutes (default 1440, set by the Wheelhouse in the watch's environment) at most, a GC bounded to 300s, the push right after it bounded to 900s) and prints a line only when the push timed out or
# failed; a push that succeeds prints nothing, and a run of failed pushes prints one line per watch, when it starts
# (not each tick). The memory lives in the watch process, so a re-armed watch (every 30 minutes) or a --once run
# prints a continuing failure again. So the work graph's Dolt remote lags the local graph by no fixed bound while a watch
# runs: a write can wait out the push and GC already in flight (up to 120s and 300s, or 900s for the push right after a
# GC), the sleep (300s), the next patrol (its own run time) and the next push (up to 120s, or 900s right after a GC), and
# longer while a watch has expired (every 30 minutes) and is not yet re-armed.
# Each tick it also runs ready-for-review.sh (beside this script; READY_SH overrides it), the record sensor whose
# lines (a finished worker's pull request, a review fix's moved head) are printed as they come, and one line when
# it fails (once for a run of failures).
# Each tick it also runs delegate-runs.sh (beside this script; DELEGATE_SH overrides it) for this session's own
# delegate runs (--owner, else YNH_SESSION_ID): a line for each run that stopped and each open question, and one
# line when it fails (once for a run of failures). --delegates-only runs that check and nothing else (no patrol,
# sensor or push), for a session that does not hold the patrol.
# Usage: watch.sh [--dir <wheelhouse>] [--interval <seconds>] [--once] [--owner <session>] [--delegates-only]
#   (PATROL_SH overrides patrol.sh, BD_PUSH_SH bd-push.sh, READY_SH ready-for-review.sh and DELEGATE_SH
#   delegate-runs.sh, for tests)
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/../../work-graph/scripts/wheelhouse-lib.sh" "$here/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found in the work-graph skill's scripts folder or beside $0" >&2; exit 3; }

dir=""; interval=300; once=0; owner=""; delegates_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir=${2:?--dir needs a path}; shift 2 ;;
    --interval) interval=${2:?--interval needs seconds}; shift 2 ;;
    --once) once=1; shift ;;
    --owner) owner=${2:?--owner needs a session}; shift 2 ;;
    --delegates-only) delegates_only=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 3; }

# The Wheelhouse root: --dir, else the nearest folder above the cwd with a .beads/.
if [ -z "$dir" ]; then
  dir=$PWD
  while [ "$dir" != "/" ] && [ ! -d "$dir/.beads" ]; do dir=$(dirname "$dir"); done
  [ -d "$dir/.beads" ] || { echo "no Wheelhouse (.beads/) above $PWD: pass --dir" >&2; exit 2; }
fi

# patrol.sh: the patrol skill installed beside this one.
patrol=${PATROL_SH:-$here/../../patrol/scripts/patrol.sh}
[ "$delegates_only" = 1 ] || [ -f "$patrol" ] || { echo "patrol.sh not found at $patrol: the patrol skill must be installed beside patrol-watch" >&2; exit 3; }

# bd-push.sh: the work-graph skill's. Without it the watch still patrols, and says so once.
push=${BD_PUSH_SH:-$here/../../work-graph/scripts/bd-push.sh}

last_push=""   # the state line last printed; a repeat of it stays silent until a push succeeds
push_graph() {
  if [ ! -f "$push" ]; then
    [ "push failed" = "$last_push" ] || echo "push failed: $push not found"
    last_push="push failed"; return
  fi
  local pout state
  pout=$(bash "$push" --dir "$dir" 2>&1)
  state=$(printf '%s' "$pout" | head -n1 | jq -r '.push // empty' 2>/dev/null)
  [ "$state" = pushed ] && { last_push=""; return; }
  [ "push ${state:-failed}" = "$last_push" ] && return
  last_push="push ${state:-failed}"
  echo "push ${state:-failed}: $(printf '%s' "$pout" | head -n1)"
}

# ready-for-review.sh: the record sensor, shipped beside this script. Each tick it prints a line for a work bead
# whose pull request opened or a pull request whose head moved ("kind":"ready-for-review"); one line when it
# fails, once for a run of failures. Without the script the watch still patrols.
ready=${READY_SH:-$here/ready-for-review.sh}
last_ready=""
ready_for_review() {
  [ -f "$ready" ] || return 0
  local rout rc
  rout=$(bash "$ready" --dir "$dir" 2>&1); rc=$?
  if [ $rc -ne 0 ]; then
    [ "$last_ready" = failed ] || echo "ready-for-review failed (exit $rc): $(printf '%s' "$rout" | head -n1)"
    last_ready=failed; return 0
  fi
  last_ready=""
  [ -z "$rout" ] || printf '%s\n' "$rout"
}

# delegate-runs.sh: this session's own delegate runs. Its lines are printed even when it fails (it prints them
# before saving); the failure line once for a run of failures. A missing script is a failure, not silence.
delegates=${DELEGATE_SH:-$here/delegate-runs.sh}
last_delegates=""
delegate_runs() {
  local rc why
  if [ ! -f "$delegates" ]; then
    rc=127; WL_OUT=""; WL_ERR="$delegates not found"
  else
    wl_capture bash "$delegates" --dir "$dir" ${owner:+--owner "$owner"}; rc=$?
  fi
  [ -z "$WL_OUT" ] || printf '%s\n' "$WL_OUT"
  [ $rc -ne 0 ] || { last_delegates=""; return 0; }
  why=$(printf '%s' "$WL_ERR" | head -n1)
  [ "$last_delegates" = failed ] || echo "delegate-runs failed (exit $rc): ${why#delegate-runs: }"
  last_delegates=failed
}

# Why a patrol failed, short. Its stderr's first line when it wrote one; else the detail of the error
# items in its JSON list (repository and pin read errors add one and set the status without a word on
# stderr), and a list with none says the changes are above; else the first line of whatever it printed.
failure_reason() { # <stdout> <first line of stderr>
  local out="$1" err="$2" reason
  [ -z "$err" ] || { printf '%s' "$err"; return; }
  if printf '%s' "$out" | jq -e 'type == "array"' >/dev/null 2>&1; then
    reason=$(printf '%s' "$out" | jq -r -f "$here/watch-errors.jq")
    printf '%s' "${reason:-no error given, see the lines above}" | cut -c1-200
  else
    printf '%s' "$out" | head -n1 | cut -c1-200
  fi
}

ticks=0
# One patrol: the changes, the finished-work sensor and the work-graph push.
patrol_tick() {
  local rc out err
  # stdout (the JSON list of changes) and stderr (the reason) stay apart so the JSON parses. patrol.sh
  # prints its changes and saves its snapshot even when it exits non-zero, so they are printed either way.
  wl_capture bash "$patrol" --dir "$dir"; rc=$?
  out=$WL_OUT; err=$(printf '%s' "$WL_ERR" | head -n1)
  if [ "$(printf '%s' "$out" | jq -c 'length' 2>/dev/null)" = "0" ]; then :
  elif ! printf '%s' "$out" | jq -c '.[]' 2>/dev/null; then
    echo "patrol output unreadable: $(printf '%s' "$out" | head -n1)"
  fi
  [ $rc -eq 0 ] || echo "patrol failed (exit $rc): $(failure_reason "$out" "$err")"
  ready_for_review
  push_graph
}

while :; do
  delegate_runs
  [ "$delegates_only" = 1 ] || patrol_tick
  ticks=$((ticks+1))
  [ "$once" = 1 ] && exit 0
  [ -n "${WATCH_MAX_TICKS:-}" ] && [ "$ticks" -ge "$WATCH_MAX_TICKS" ] && exit 0   # for tests
  sleep "$interval"
done
