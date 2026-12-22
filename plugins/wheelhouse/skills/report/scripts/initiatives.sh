#!/usr/bin/env bash
# The initiative map: every bead under an initiative, with how far along it is.
# An initiative is an epic. the programme manager keeps the map; this script only reads it.
#
#   initiatives.sh [map]        one block per open initiative: its goal, stage,
#                               beads done of total, what is next and what
#                               waits on a human; then the orphans (open beads
#                               under no initiative)
#   initiatives.sh resolve ID.. each bead id as "ID — initiative (stage, n/m)"
#                               or "ID — no initiative"
#   initiatives.sh orphans      the open beads under no initiative, one per line
#
# Where it lives on an epic: the goal is the epic's title (one line, written as
# the goal); the stage is a label stage:<designing|building|releasing|
# verifying|done> (bd label add <epic> stage:building); a closed epic is done.
# Progress is counted: tasks done of tasks in the epic and every epic below it
# (epics themselves are not counted). Nested epics roll up to the nearest epic
# above them that has no epic parent.
#
# Options: --dir <wheelhouse repo> (default: the current directory),
#          --json (the whole map as JSON), --closed (map: include done
#          initiatives), --orphans-shown N (map: list only the first N orphans,
#          most urgent first, and count the rest). Read-only. Inbox beads (label inbox) are asks of a
#          human, not work, so they are never orphans; one that blocks a bead
#          of an initiative is what "waits on a human" lists. Session beads
#          (any label starting session:, an old one-live-session hold or the marker a different-machine start comments on)
#          are never orphans either.
# Exit codes: 0 printed, 1 bad args, 2 not a Wheelhouse, 3 jq or bd missing or failed. The bd read
# is bounded by INITIATIVES_BD_SECS (default WL_BD_SECS).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="initiatives.sh: "

dir=.; mode=map; json=0; closed=0; lim=1000; ids=()
while [ $# -gt 0 ]; do
  case "$1" in
    map|resolve|orphans) mode=$1 ;;
    --dir) dir=${2:-}; shift ;;
    --json) json=1 ;;
    --closed) closed=1 ;;
    --orphans-shown) lim=${2:-}; shift ;;
    -h|--help) sed -n '2,/^set -u/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
    -*) die 1 "unknown option $1" ;;
    *) ids+=("$1") ;;
  esac
  shift
done
[ "$mode" = resolve ] && [ ${#ids[@]} -eq 0 ] && die 1 "resolve needs a bead id"
need jq; need bd
[ -d "$dir/.beads" ] || die 2 "$dir is not a Wheelhouse (no .beads/)"

all=$(cd "$dir" && limited "${INITIATIVES_BD_SECS:-$WL_BD_SECS}" bd list --all --json -n 0 2>/dev/null) || die 3 "bd list failed"
jq -e 'type == "array"' >/dev/null 2>&1 <<<"$all" || die 3 "bd list failed"

idlist=$(printf '%s\n' "${ids[@]+"${ids[@]}"}" | jq -R . | jq -sc .)

out=$(jq --argjson want "$idlist" --arg mode "$mode" --argjson closed "$closed" '
  def lbl: (.labels // []);
  def stage($e): ((lbl | map(select(startswith("stage:")) | .[6:]) | first) // null);
  (map({key: .id, value: .}) | from_entries) as $by
  # the epic that owns a bead: climb parents to the topmost epic
  | def climb($id): ($by[$id] // null) as $b
      | if $b == null then null
        else (if $b.parent then climb($b.parent) else null end) as $up
          | if $up != null then $up elif $b.issue_type == "epic" then $b.id else null end
        end;
  map(. + {initiative: (if .parent then climb(.parent) else null end)}
        + {isinit: (.issue_type == "epic" and (.parent == null or (climb(.parent) == null)))})
  | map(if .isinit then .initiative = .id else . end) as $beads
  | ($beads | map(select(.status != "closed" and .issue_type != "epic" and (.labels // [] | index("inbox") | not) and ((.labels // []) | map(startswith("session:")) | any | not) and .initiative == null))) as $orph
  | ($beads | map(select(.status != "closed")) | map({key: .id, value: true}) | from_entries) as $open
  | ($beads | map(select(.isinit))) as $inits
  | ($inits | map(. as $e
      | ($beads | map(select(.initiative == $e.id and .issue_type != "epic"))) as $kids
      | ($kids | map(select(.status == "closed"))) as $done
      | ($kids | map(select(.status != "closed"))) as $rest
      | ($rest | map(select(.status != "in_progress" and .assignee == null
            and ((.dependencies // []) | map(select(.type == "blocks" and $open[.depends_on_id])) | length) == 0))
          | sort_by(.priority)) as $ready
      | ($kids | map(select(.status != "closed")) | map(.id)) as $restids
      | ($beads | map(select(.status != "closed" and (.labels // [] | index("inbox"))
            and (.id as $h | $kids | any(.dependencies // [] | any(.type == "blocks" and .depends_on_id == $h)))))) as $human
      | {id, goal: .title, status,
         stage: (if .status == "closed" then "done" else (stage(.) // "unstaged") end),
         done: ($done | length), total: ($kids | length),
         inProgress: ($rest | map(select(.status == "in_progress")) | length),
         next: ($ready | map({id, title, priority})),
         waitingOnHuman: ($human | map({id, title, assignee}))})) as $map
  | ($map | map({key: .id, value: .}) | from_entries) as $mapby
  | if $mode == "resolve" then
      $want[] as $w | ($by[$w]) as $b
      | if $b == null then "\($w) — not a bead"
        else ($beads | map(select(.id == $w)) | first) as $x
          | if $x.initiative == null then "\($w) — no initiative"
            else $mapby[$x.initiative] as $m
            | "\($w) — \($m.goal) (\($m.stage), \($m.done)/\($m.total))" end
        end
    elif $mode == "orphans" then $orph | sort_by(.priority)[] | "\(.id) P\(.priority) \(.title)"
    else {initiatives: ($map | map(select($closed == 1 or .status != "closed"))), orphans: ($orph | sort_by(.priority) | map({id, title, priority}))}
    end
' <<<"$all" 2>&1) || { echo "$out" >&2; exit 3; }

if [ "$mode" != map ]; then
  # resolve and orphans emit jq strings; print them plain
  jq -r . <<<"$out" 2>/dev/null || echo "$out"
  exit 0
fi
if [ "$json" = 1 ]; then echo "$out"; exit 0; fi

jq -r --argjson lim "$lim" '
  def pr: "P\(.priority)";
  "## Initiatives\n",
  (if (.initiatives | length) == 0 then "No initiatives. File an epic for each (the programme manager keeps the map).\n" else
    (.initiatives | sort_by(.stage == "unstaged" | not) | .[] |
      "- \(.id) [\(.stage), \(.done)/\(.total) done\(if .inProgress > 0 then ", \(.inProgress) in progress" else "" end)] \(.goal)",
      (if (.next | length) > 0 then "    next: \(.next[0].id) \(.next[0].title)\(if (.next | length) > 1 then " (+\(.next | length - 1) more ready)" else "" end)" else "    next: nothing ready" end),
      (if (.waitingOnHuman | length) > 0 then "    waits on a human: " + (.waitingOnHuman | map("\(.id) \(.title)") | join("; ")) else empty end))
  end),
  "",
  (if (.orphans | length) == 0 then "No orphans: every open bead sits under an initiative."
   else "**Orphans: \(.orphans | length) open beads under no initiative** (the programme manager files or re-parents them):\n" + (.orphans[:$lim] | map("- \(.id) \(pr) \(.title)") | join("\n")) + (if (.orphans | length) > $lim then "\n- and \(.orphans | length - $lim) more: initiatives.sh orphans" else "" end) end),
  (if any(.initiatives[]; .stage == "unstaged") then "\n**Initiatives with no stage label:** \(.initiatives | map(select(.stage == "unstaged") | .id) | join(", ")) (the programme manager adds stage:<designing|building|releasing|verifying|done>)." else empty end)
' <<<"$out"
