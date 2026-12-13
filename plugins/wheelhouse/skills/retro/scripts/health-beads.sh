#!/usr/bin/env bash
# The beads half of the health check-in, called by health.sh: the beads updated since a date that the
# seat was assigned or created, and the seat's review-fix beads grouped by their miss: label. Read-only.
# A failed, timed-out or unparseable read is reported as such (beads or review_fixes null, with an
# error), never as an empty list.
# Usage: health-beads.sh <seat> <since YYYY-MM-DD>   Output: JSON {beads, beads_error?, review_fixes, review_fixes_error?}
set -uo pipefail
seat="${1:?seat}"; beads_since="${2:?since}"
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=/dev/null
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found" >&2; exit 3; }
# --- Beads: updated since the date, assigned to or created by the seat --------
# A failed, timed-out or unparseable read is reported as such (beads null, beads_error set),
# never as an empty list: "None" is printed only when bd answered with one.
beads_error=""
wl_capture limited "$WL_BD_SECS" bd list --all --updated-after "$beads_since" --limit 0 --json
rc=$?
raw=$WL_OUT
if [ "$rc" -ne 0 ]; then
  beads_error="bd list exited $rc: $(head -n1 <<<"$WL_ERR" | tr -d '\r')"
  [ "$rc" -eq 142 ] && beads_error="bd list timed out after $WL_BD_SECS seconds"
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

# --- Review fixes: grouped by miss: label --------------------------------------
fixes_error=""
fraw=$(limited "$WL_BD_SECS" bd list --all --label review-fix --assignee "$seat" --updated-after "$beads_since" --limit 0 --json 2>/dev/null)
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
      mb=$(limited "$WL_BD_SECS" bd comments "$fid" --json 2>/dev/null | jq -r '[(.data? // .)[]? | (.text // "") | split("\n")[] | select(test("^\\s*missed because"; "i"))] | last // ""' 2>/dev/null)
      kind=$(jq -r '[(.labels // [])[] | select(startswith("miss:"))][0] // "(no miss: label)"' <<<"$fb")
      fixes=$(jq -c --arg k "$kind" --arg mb "$mb" --argjson b "$fb" \
        '.[$k] = ((.[$k] // []) + [{id: $b.id, title: $b.title, missed_because: $mb}])' <<<"$fixes")
    done < <(jq -c 'sort_by(.id)[]' <<<"$flist")
  fi
fi


jq -n --argjson beads "$recent" --arg beads_error "$beads_error" --argjson fixes "$fixes" --arg fixes_error "$fixes_error" \
  '{beads: $beads} + (if $beads_error == "" then {} else {beads_error: $beads_error} end) + {review_fixes: $fixes} + (if $fixes_error == "" then {} else {review_fixes_error: $fixes_error} end)'
