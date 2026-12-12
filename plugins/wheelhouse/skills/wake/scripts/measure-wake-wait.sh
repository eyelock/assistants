#!/usr/bin/env bash
# measure-wake-wait.sh: how long the wake's bd reads wait when seats start together (assistants #387).
#
#   measure-wake-wait.sh [--dir WHEELHOUSE] [--seats "1 6 10 14"] [--queue on|off|both] [--limit SECS]
#
# For each count N in --seats it starts N simulated seats at once. Each seat makes four
# bd reads in turn (closed, in progress, ready for the seat, ready unassigned: the wake's older four
# reads, which the wake no longer makes (it now reads closed, in progress and one ready list for
# everyone), so this is a load benchmark and its numbers measure that older shape, through wl_retry
# with the wake's limit), as the seat "measure-<n>", which owns nothing. The
# reads only list; nothing is written. It prints one markdown table row per count and queue
# setting: reads made, reads that failed, and the longest and the average wait of a read, in
# seconds, from the read's start to its end (its turn in the queue included).
#
#   --dir      the Wheelhouse whose graph is read (default: the current folder); needs .beads
#   --seats    the counts to try (default "1 6 10 14")
#   --queue    on (the lock, the default), off (WL_QUEUE=0, bd's own wait only) or both
#   --limit    each read's limit in seconds (default WAKE_BD_SECS, else 20, the wake's)
#
# Run it on a quiet Wheelhouse: seats that are really working use the same graph and add to the
# wait. The evals/measure-wake-wait.test.mjs test runs it against a stand-in bd that lets one call
# in at a time, to show the script works and that the queue lets every read finish.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }

dir=. seats="1 6 10 14" queue=on limit="${WAKE_BD_SECS:-20}"
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:?--dir needs a folder}"; shift 2 ;;
    --seats) seats="${2:?--seats needs counts}"; shift 2 ;;
    --queue) queue="${2:?--queue needs on, off or both}"; shift 2 ;;
    --limit) limit="${2:?--limit needs seconds}"; shift 2 ;;
    *) die 2 "unknown argument: $1" ;;
  esac
done
case "$queue" in on | off | both) ;; *) die 2 "--queue is on, off or both" ;; esac
case "$limit" in '' | *[!0-9]*) die 2 "--limit is a number of seconds" ;; esac
for n in $seats; do case "$n" in '' | *[!0-9]*) die 2 "--seats is a list of counts" ;; esac; done
[ -d "$dir/.beads" ] || die 2 "$dir has no .beads: give the Wheelhouse with --dir"
need bd; need perl; need awk
cd "$dir" || exit 2

now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }

# One simulated seat: its four reads, each printing "<seconds waited> <exit code>" as one short line.
seat() {
  local who="measure-$1" t0 rc i
  for i in 1 2 3 4; do
    t0=$(now)
    case "$i" in
      1) wl_retry "$limit" bd list --status closed --assignee "$who" --json >/dev/null 2>&1; rc=$? ;;
      2) wl_retry "$limit" bd list --status in_progress --assignee "$who" --json >/dev/null 2>&1; rc=$? ;;
      3) wl_retry "$limit" bd ready --assignee "$who" --json >/dev/null 2>&1; rc=$? ;;
      4) wl_retry "$limit" bd ready --unassigned --json >/dev/null 2>&1; rc=$? ;;
    esac
    printf '%s %s\n' "$(perl -e 'printf "%.3f", $ARGV[1] - $ARGV[0]' "$t0" "$(now)")" "$rc"
  done
}

# The seats write their lines to the one pipe: a short line is written whole, so they do not mix.
one_run() {
  local count="$1" mode="$2" i
  for i in $(seq "$count"); do
    if [ "$mode" = off ]; then (WL_QUEUE=0 seat "$i") & else seat "$i" & fi
  done
  wait
}

echo "| Seats | Queue | Reads | Failed | Max wait (s) | Avg wait (s) |"
echo "|---|---|---|---|---|---|"
for n in $seats; do
  for mode in $([ "$queue" = both ] && echo "off on" || echo "$queue"); do
    one_run "$n" "$mode" | awk -v n="$n" -v mode="$mode" '
      { reads++; sum += $1; if ($1 > max) max = $1; if ($2 != 0) failed++ }
      END { printf "| %d | %s | %d | %d | %.1f | %.1f |\n", n, mode, reads, failed, max, (reads ? sum / reads : 0) }'
  done
done
