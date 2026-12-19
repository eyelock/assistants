#!/usr/bin/env bash
# Pushes the work graph to its Dolt remote: the optional scheduled push, for a Wheelhouse that turned
# bd's auto-push off (dolt.auto-push: false in .beads/config.yaml) because a push after every write
# can hold bd's single-writer gate. The patrol watch (the patrol-watch skill) runs it on every tick,
# and a seat may run it when it wakes. It is bounded, so a busy bd costs one wait and never hangs the
# patrol, and it never loops. It refuses to run without perl on PATH (reported as "failed"), because
# `limited` would then run bd with no time limit.
#
# Prints one JSON line: {"push": "pushed"|"timeout"|"failed", "detail": "<first line of bd's output>"}.
# In proxied-server mode (`dolt_mode` in .beads/metadata.json) it pushes with
# `bd sql "call dolt_push('origin','main')"`, since bd refuses `bd dolt push` there, and adds
# "gc": "ran"|"skipped"|"timeout"|"failed"|"off": an hourly `bd gc --skip-decay --force` after a push that
# succeeded (--gc-every minutes, 0 is off; --gc-secs bounds it). A failed GC never fails the push.
# A push that times out or fails is reported, not retried: the next run pushes again. The remote lags
# the local graph by no fixed bound: while a watch runs, a write can wait out the push and any GC
# already in flight (up to --secs and --gc-secs), the watch's sleep, the next patrol (its own run time) and the next push, and
# longer while a watch has expired and is not yet re-armed. With no watch running there is no bound.
#
# Usage: bd-push.sh [--dir <wheelhouse repo>] [--secs <seconds, default 120>]
#                   [--gc-every <minutes, default 60; 0 turns GC off>] [--gc-secs <seconds, default 300>]
# Exit codes: 0 pushed, 1 bad args, 2 not a Wheelhouse (no .beads/), 3 timeout or failed.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh" 2>/dev/null || { echo "bd-push: wheelhouse-lib.sh not found beside $0" >&2; exit 3; }

dir="."; secs=120; gc_every=60; gc_secs=300
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) sed -n '2,/^set -uo/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
    --dir | --secs | --gc-every | --gc-secs)
      [ $# -ge 2 ] || { echo "bd-push: $1 needs a value" >&2; exit 1; }
      case "$1" in
        --dir) dir="$2" ;; --secs) secs="$2" ;;
        --gc-every) gc_every="$2" ;; --gc-secs) gc_secs="$2" ;;
      esac
      shift 2 ;;
    *) echo "bd-push: unknown argument: $1" >&2; exit 1 ;;
  esac
done
[[ "$secs" =~ ^[0-9]+$ ]] && [ "$secs" -gt 0 ] || { echo "bd-push: --secs must be a positive number" >&2; exit 1; }
[[ "$gc_every" =~ ^[0-9]+$ ]] || { echo "bd-push: --gc-every must be a whole number of minutes" >&2; exit 1; }
[[ "$gc_secs" =~ ^[0-9]+$ ]] && [ "$gc_secs" -gt 0 ] || { echo "bd-push: --gc-secs must be a positive number" >&2; exit 1; }
[ -d "$dir/.beads" ] || { echo "bd-push: $dir has no .beads/" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "bd-push: jq is required" >&2; exit 3; }

cd "$dir" || exit 2
# In proxied-server mode (one long-lived Dolt server) bd refuses `bd dolt push`, so the push goes
# through the server's own procedure instead; any other Wheelhouse keeps `bd dolt push`.
proxied=0; push_cmd=(bd dolt push)
if wl_proxied .; then proxied=1; push_cmd=(bd sql "call dolt_push('origin','main')"); fi
if command -v perl >/dev/null 2>&1; then
  wl_capture limited "$secs" "${push_cmd[@]}"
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

# Garbage collection, proxied-server mode only: every bd write is a Dolt commit and the store's journal
# grows until bd calls slow down. After a push that succeeded, and at most once every --gc-every minutes
# (0 turns it off), run `bd gc --skip-decay --force`: Dolt's GC only, deleting no bead and rewriting no
# history. A failed or timed-out GC never fails the push and is tried again next run; its last run is
# kept in .wheelhouse/bd-gc.json.
if [ "$proxied" = 1 ]; then
  gc=off
  if [ "$gc_every" -gt 0 ]; then
    gc=skipped
    stamp=.wheelhouse/bd-gc.json
    last=$(jq -r '.last // 0' "$stamp" 2>/dev/null); [[ "$last" =~ ^[0-9]+$ ]] || last=0
    now=0; [ "$state" = pushed ] && now=$(date +%s)
    if [ "$state" = pushed ] && [ $((now - last)) -ge $((gc_every * 60)) ]; then
      wl_capture limited "$gc_secs" bd gc --skip-decay --force
      grc=$?
      case "$grc" in 0) gc="ran" ;; 124 | 137 | 142) gc="timeout" ;; *) gc="failed" ;; esac
      mkdir -p .wheelhouse
      # A failed or timed-out GC keeps the old time, so the next run tries again.
      [ "$gc" = ran ] && keep=$now || keep=$last
      jq -nc --argjson t "$keep" --arg r "$gc" --arg d "$(grep -m1 'Dolt GC:' <<<"$WL_OUT" | sed 's/^ *//')" \
        '{last: $t, result: $r, detail: $d}' >"$stamp.tmp" && mv "$stamp.tmp" "$stamp"
    fi
  fi
  jq -nc --arg s "$state" --arg d "$detail" --arg g "$gc" '{push: $s, detail: $d, gc: $g}'
else
  jq -nc --arg s "$state" --arg d "$detail" '{push: $s, detail: $d}'
fi
[ "$state" = pushed ] || exit 3
