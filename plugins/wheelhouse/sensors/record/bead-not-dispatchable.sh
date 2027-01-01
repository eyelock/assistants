#!/usr/bin/env bash
# Record sensor bead-not-dispatchable: a ready build bead that open-pr.sh would refuse (no tracker item, or an item with no release): the programme manager's to file.
#
# Run in the Wheelhouse's root. Prints one line per item and exits 1 if there is any; exit 3 when it could not read
# what it counts. Plain bash and jq (and bd or gh where it reads them): runs without ynh.
set -uo pipefail
# A build bead is ready work for a worker: unassigned or a worker's, not an epic, decision, ask, retro, hold, session
# or inbox bead, not a review fix (it pushes to its pull request) and with no "PR:" note. The refusal is open-pr.sh's
# own (open-pr-item.sh); what depends on the pull request's text or signer is not judged here.
[ "${1:-}" != "--help" ] || { sed -n 2,3p "$0"; exit 0; }
# shellcheck source=../record-lib.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../record-lib.sh"
need jq
[ -f tracker.json ] || exit 0
need bd
# shellcheck disable=SC2154  # here: set by record-lib.sh, the sensors folder
item_sh="$here/../skills/work-graph/scripts/open-pr-item.sh"
[ -f "$item_sh" ] || die 3 "open-pr-item.sh not found in the work-graph skill's scripts folder"
workers='[]'
if [ -f "$WL_ROSTER_REL" ]; then
  workers=$(jq -c '[.seats[] | select(.group == "workers" or .group == "worker") | .command]' "$WL_ROSTER_REL" 2>/dev/null) || die 3 "the roster could not be read"
fi
ready=$(limited "$WL_BD_SECS" bd ready --limit 0 --json 2>/dev/null) || die 3 "bd could not list the ready beads"
beads=$(bd_data <<<"$ready" | jq -c --argjson w "$workers" '.[]
  | (.labels // []) as $l
  | select(.issue_type != "epic" and .issue_type != "decision")
  | select($l | any(. == "inbox" or . == "ask" or . == "retro" or . == "hold" or . == "review-fix"
      or startswith("inbox:") or startswith("ask:") or startswith("session:") or startswith("retro:")) | not)
  | select((.assignee // "") as $a | $a == "" or ($w | index($a) != null))
  | select((.external_ref // "") | test("^https://github\\.com/[^/]+/[^/]+/pull/[0-9]+$") | not)
  | select((.notes // "") | test("PR: https?://") | not)') || die 3 "bd's answer was not JSON"
while IFS= read -r bead; do
  [ -n "$bead" ] || continue
  id=$(jq -r '.id' <<<"$bead")
  why=$(bash "$item_sh" . "$id" <<<"$bead"); rc=$?
  case "$rc" in
    0) ;;
    1) rs_out "$id: $(jq -r '.title // ""' <<<"$bead") ($why)" ;;
    *) die 3 "open-pr-item.sh could not judge $id" ;;
  esac
done <<<"$beads"
rs_done
