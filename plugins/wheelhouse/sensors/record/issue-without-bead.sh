#!/usr/bin/env bash
# Record sensor issue-without-bead: an open issue in a repository's lowest open release milestone that no bead has as its external_ref: work no seat can pick up.
#
# Run in the Wheelhouse's root. Prints one line per item and exits 1 if there is any; exit 3 when it could not read
# what it counts. Plain bash and jq (and bd or gh where it reads them): runs without ynh.
set -uo pipefail
# A release milestone has an N.N.N version in its title. The lowest is by that version, among the open milestones that
# still hold something open and whose description does not start with PARKED; later ones don't count. A bead in any
# status counts. Only a GitHub tracker (tracker.json) has issues: with none, or another, the count is 0.
[ "${1:-}" != "--help" ] || { sed -n 2,3p "$0"; exit 0; }
# shellcheck source=../record-lib.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../record-lib.sh"
need jq
[ -f tracker.json ] || exit 0
kind=$(jq -er '.kind' tracker.json 2>/dev/null) || die 3 "tracker.json is not valid, or has no kind"
[ "$kind" = github ] || exit 0
need bd; need gh
repos=$(wl_repos .) || die 3 "no repositories to read: set WHEELHOUSE_REPOS or name them under What it reaches"
all=$(limited "$WL_BD_SECS" bd list --all --limit 0 --json 2>/dev/null) || die 3 "bd could not list the beads"
# Each ref as owner/repo#N, lower-cased, as the tracker adapter's canon writes it.
refs=$(bd_data <<<"$all" | jq -c '[.[] | .external_ref // empty | ascii_downcase
  | sub("^https://github\\.com/(?<r>[^/]+/[^/]+)/issues/(?<n>[0-9]+)/?$"; "\(.r)#\(.n)")]') || die 3 "bd's answer was not JSON"
for r in $repos; do
  ms=$(limited "$WL_GH_SECS" gh api --paginate "repos/$r/milestones?state=open&per_page=100" 2>/dev/null) || die 3 "gh could not list $r's milestones"
  low=$(jq -rs '[add // [] | .[]
    | select(.open_issues > 0 and ((.description // "") | test("^\\W*parked\\b"; "i") | not))
    | . + {v: ((.title | capture("(?<v>[0-9]+\\.[0-9]+\\.[0-9]+)") | .v | split(".") | map(tonumber)) // null)}
    | select(.v != null)] | sort_by(.v) | first // empty | "\(.number)\t\(.title)"' <<<"$ms") || die 3 "$r's milestones were not JSON"
  [ -n "$low" ] || continue
  num=${low%%$'\t'*}; title=${low#*$'\t'}
  issues=$(limited "$WL_GH_SECS" gh api --paginate "repos/$r/issues?milestone=$num&state=open&per_page=100" 2>/dev/null) || die 3 "gh could not list $r's issues in $title"
  found=$(jq -rs --arg r "$r" --argjson refs "$refs" 'add // [] | .[] | select(.pull_request == null)
    | select(("\($r)#\(.number)" | ascii_downcase) as $id | $refs | index($id) | not)
    | "\($r)#\(.number) \(.title) (\(.html_url))"' <<<"$issues") || die 3 "$r's issues were not JSON"
  while IFS= read -r line; do [ -n "$line" ] && rs_out "$line [$title]"; done <<<"$found"
done
rs_done
