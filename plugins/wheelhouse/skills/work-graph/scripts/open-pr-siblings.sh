#!/usr/bin/env bash
# Counts the other open beads on a bead's tracker item, for open-pr.sh. Usage:
#   open-pr-siblings.sh <wheelhouse> <bead> <adapter> <kind> <canonical item>
# Prints the count; exits 3 on any fault, never a quiet 0 that would write "Closes" while others are open.
# Both sides go through the adapter to a canonical item id, so a sibling written in another case or short
# form (owner/repo#N) still counts. A bead in an exempt repository is no sibling: its PR carries no
# closing link, so it never holds the item open.
set -uo pipefail
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="open-pr: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh"
dir="$1"; bead="$2"; adapter="$3"; kind="$4"; mine="$5"
listing=$(cd "$dir" && limited "$WL_BD_SECS" bd list --all --json 2>/dev/null) || die 3 "bd list failed"
exlist=$(jq -c '(.exempt_repos // [])' "$dir/tracker.json") || die 3 "could not read exempt_repos"
refs=$(bd_data <<<"$listing" | jq -r --arg id "$bead" --argjson ex "$exlist" \
  '.[] | select(.id != $id and .status != "closed")
   | select(([(.labels // [])[] | select(startswith("repo:")) | ltrimstr("repo:") | select(. as $r | $ex | index($r))] | length) == 0)
   | .external_ref // empty') ||
  die 3 "could not read bd list's output"
others=0
while IFS= read -r sib; do
  [ -n "$sib" ] || continue
  c=$(bash "$adapter" canon "$sib") || die 3 "the $kind adapter failed to canonicalise $sib"
  if [ "$c" = "$mine" ]; then others=$((others + 1)); fi
done <<<"$refs"
echo "$others"
