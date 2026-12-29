#!/usr/bin/env bash
# Finds who wakes a seat, by role and never by name, and writes its delegates_to entry.
#
# The roster says who wakes whom: the desk wakes every seat whose group is not workers; the seat whose role
# is dispatcher wakes every seat whose group is workers (the desk does, when there is no dispatcher). A
# renamed dispatcher is found by its role. Read the roster's seat, never a name.
#
# Usage:
#   waker.sh find  --seat <command> [--group <group>] [--dir <wheelhouse repo>]
#       print {seat, waker, harness} (waker and harness null when nothing wakes it); a seat not yet in the
#       roster (a trial) is given with --group
#   waker.sh write --seat <command> --harness <path> [--group <group>] [--dir <wheelhouse repo>]
#       add the seat's entry to its waker's delegates_to, with the roster model and, for a
#       worker, the full-permission setting "all"; once (a second run changes nothing). Run for a trial seat only when the trial ends.
#       Also sets the waker's delegate_questions to "model" when it has none (a value already set is kept).
# Exit codes: 0 done (including "no waker"), 1 bad args, 2 no roster or manifest, 3 jq or library missing,
# 4 the seat is unknown and no --group was given.
set -uo pipefail

usage() {
  echo "Usage: waker.sh find|write --seat <command> [--harness <path>] [--group <group>] [--dir <wheelhouse repo>]"
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
mode="${1:-}"; [ $# -eq 0 ] || shift
dir="." seat="" group="" harness=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --group) [ $# -ge 2 ] || { usage >&2; exit 1; }; group="$2"; shift 2 ;;
    --harness) [ $# -ge 2 ] || { usage >&2; exit 1; }; harness="$2"; shift 2 ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
case "$mode" in find | write) ;; *) usage >&2; exit 1 ;; esac
[ -n "$seat" ] || { usage >&2; exit 1; }
[ "$mode" = find ] || [ -n "$harness" ] || { usage >&2; exit 1; }
need jq
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || { echo "no roster at $roster" >&2; exit 2; }

# A seat on trial is not in the roster yet: stand it in with its group.
in_roster=$(jq --arg c "$seat" '[.seats[]? | select(.command == $c)] | length' "$roster")
if [ "$in_roster" -eq 0 ] && [ -z "$group" ]; then
  echo "seat '$seat' is not in the roster: pass --group (a trial seat is not in it yet)" >&2
  exit 4
fi
res=$(jq -c --arg c "$seat" --arg g "$group" "$WL_JQ_WAKERS"'
  (if $g != "" and ([.seats[]? | select(.command == $c)] | length) == 0
   then .seats += [{command: $c, group: $g}] else . end)
  | wl_waker($c) as $w | {seat: $c, waker: ($w.command // null), harness: ($w.harness // null)}' "$roster") || exit 3

if [ "$mode" = find ]; then
  printf '%s\n' "$res"
  exit 0
fi

wcmd=$(jq -r '.waker // empty' <<<"$res")
wharness=$(jq -r '.harness // empty' <<<"$res")
if [ -z "$wcmd" ]; then
  echo "nothing wakes '$seat' (no desk in the roster): no entry written"
  exit 0
fi
manifest="$dir/$wharness/.agents/harness/plugin.json"
[ -f "$manifest" ] || { echo "no manifest at $manifest" >&2; exit 2; }
model=$(bash "$here/model.sh" --seat "$seat" --dir "$dir" 2>/dev/null || true)
isworker=$(jq -r --arg c "$seat" --arg g "$group" '
  ([.seats[]? | select(.command == $c)][0].group // $g) | (. == "worker" or . == "workers")' "$roster")
# The waker's own folder is "." for the desk, "../.." for a harness under harnesses/<command>.
if [ "$wharness" = "." ]; then git_ref="."; else git_ref="../.."; fi
out=$(jq --arg path "$harness" --arg git "$git_ref" --arg model "$model" --argjson worker "$isworker" '
  .delegate_questions //= "model"
  | (.delegates_to // []) as $d
  | if ($d | any(.path == $path)) then .
    else .delegates_to = $d + [{git: $git, path: $path}
        + (if $model != "" then {model: $model} else {} end)
        + (if $worker then {auto_approve: "all"} else {} end)] end' "$manifest") || exit 3
printf '%s\n' "$out" >"$manifest"
echo "$wcmd wakes $seat: entry for $harness in $wharness/.agents/harness/plugin.json"
