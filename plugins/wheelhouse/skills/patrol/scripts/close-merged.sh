#!/usr/bin/env bash
# Closes the beads whose pull request has merged: the work is done, and the patrol, not a relay of
# seats, records it. One job: for each open or in-progress bead whose notes end in 'PR: <url>' for a
# merged pull request, or that is a pull request's CI bead (label source:ci, external_ref that pull
# request) for a merged one, close it with the reason "pull request merged at <sha> (<url>, <time>)".
#
# A merge releases the author's claim (the human's decision of 2026-11-21): a bead held by anyone is
# released in the holder's name, then closed, and the reason says who held it. Never --force.
#
# Left alone, and said so (never closed, never an error):
#   - a review fix bead (its external_ref is a pull request URL, without source:ci): closed once the reviewer is
#     satisfied, by the reviewer or its author (seat-conduct's references/review-fixes.md);
#   - an open bead assigned to someone but not claimed (bd refuses the close to anyone but the assignee, and
#     the assignee has not started it, so a merge may not finish it: an acceptance bead, say): it is
#     named, and its assignee closes it;
#   - a bead blocked by an open bead (bd refuses that close, and nothing is released first);
#   - a human's inbox bead, an ask, a retro and a session bead: not work a merge finishes;
#   - a bead whose pull request is open or closed unmerged.
# A pull request gh cannot read, or a close bd refuses, is an error: the bead is left as it was
# (a release done before a refused close is put back), and the exit is 3.
#
# Prints a JSON list, one object per bead it acted on or declined:
#   {bead, pr, result: closed|would-close|skipped, why?, sha?, holder?}   or   {bead, pr, result: error, detail}
# [] when nothing has merged. Run in the Wheelhouse's root, or pass --dir. Plain bash and jq, bd and gh.
#
# Exit codes: 0 done, 1 bad args, 2 not a Wheelhouse folder, 3 a tool is missing or a call failed.
set -uo pipefail

usage() {
  cat <<'EOF2'
Usage: close-merged.sh [--dir <wheelhouse repo>] [--actor <name>] [--dry-run]

Closes each open bead whose 'PR: <url>' note names a merged pull request, and each source:ci bead
whose external_ref does, with the merge commit in its reason. --actor is who the close is recorded as (default $WHEELHOUSE_CLOSE_ACTOR, else patrol).
--dry-run reports what it would close and changes nothing.
EOF2
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
# shellcheck disable=SC2034  # read by the library
WL_PREFIX="close-merged: "

dir="."; actor="${WHEELHOUSE_CLOSE_ACTOR:-patrol}"; dry=false
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --dry-run) dry=true; shift ;;
    --dir | --actor)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      case "$1" in --dir) dir="$2" ;; --actor) actor="$2" ;; esac
      shift 2 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
wl_valid_command "$actor" || die 1 "--actor must be a lowercase name, not '$actor'"
for t in jq bd gh; do need "$t"; done
[ -d "$dir" ] || die 2 "no folder $dir"
cd "$dir" || exit 2
[ -d .beads ] || die 2 "not a Wheelhouse (no .beads here)"

results='[]'; status=0
add() { results=$(jq -c --argjson r "$1" '. + [$r]' <<<"$results"); }

# Ids bd calls blocked by an open bead: bd refuses their close.
blocked=$(limited "$WL_BD_SECS" bd blocked --json 2>/dev/null) || die 3 "bd could not list the blocked beads"
blocked=$(bd_data <<<"$blocked" | jq -c 'if type == "array" then map(.id) else [] end') || die 3 "bd's answer was not JSON"

for s in open in_progress; do
  list=$(limited "$WL_BD_SECS" bd list --status "$s" --limit 0 --json 2>/dev/null) || die 3 "bd could not list the $s beads"
  list=$(bd_data <<<"$list" | jq -c 'if type == "array" then . else [] end') || die 3 "bd's answer was not JSON"
  while IFS=$'\t' read -r id url holder kind; do
    [ -n "$id" ] && [ "$url" != - ] || continue
    [ "$holder" != - ] || holder=""
    skip() { add "$(jq -nc --arg b "$id" --arg p "$url" --arg w "$1" '{bead: $b, pr: $p, result: "skipped", why: $w}')"; }
    state=$(limited "$WL_GH_SECS" gh pr view "$url" --json state,mergedAt,mergeCommit 2>/dev/null) &&
      [ "$(jq -r .state <<<"$state" 2>/dev/null)" ] || {
      add "$(jq -nc --arg b "$id" --arg p "$url" '{bead: $b, pr: $p, result: "error", detail: "gh could not read the pull request"}')"
      status=3; continue
    }
    [ "$(jq -r .state <<<"$state")" = MERGED ] || continue
    sha=$(jq -r '.mergeCommit.oid // empty' <<<"$state"); at=$(jq -r '.mergedAt // empty' <<<"$state")
    # Skips come after the merge is known, so a report names only what a merge would have closed.
    case "$kind" in
      review-fix) skip "a review fix: closed once its reviewer is satisfied, not by the merge"; continue ;;
      assigned) skip "assigned to $holder but not claimed: its assignee closes it"; continue ;;
      not-work) skip "not work a merge finishes (inbox, ask, retro or session bead)"; continue ;;
    esac
    if jq -e --arg i "$id" 'index($i)' <<<"$blocked" >/dev/null; then skip "blocked by an open bead: bd refuses the close"; continue; fi
    [ -n "$sha" ] || { add "$(jq -nc --arg b "$id" --arg p "$url" '{bead: $b, pr: $p, result: "error", detail: "merged, but gh gave no merge commit"}')"; status=3; continue; }
    reason="pull request merged at $sha ($url, ${at:-time unknown})"
    [ -z "$holder" ] || reason="$reason; the claim of $holder released by the merge"
    if [ "$dry" = true ]; then
      add "$(jq -nc --arg b "$id" --arg p "$url" --arg s "$sha" --arg h "$holder" '{bead: $b, pr: $p, result: "would-close", sha: $s} + (if $h == "" then {} else {holder: $h} end)')"; continue
    fi
    if [ -n "$holder" ] && ! limited "$WL_BD_SECS" bd unclaim "$id" --if-assignee "$holder" --actor "$holder" >/dev/null 2>&1; then
      add "$(jq -nc --arg b "$id" --arg p "$url" --arg h "$holder" '{bead: $b, pr: $p, result: "error", detail: ("could not release the claim of " + $h)}')"
      status=3; continue
    fi
    if out=$(limited "$WL_BD_SECS" bd close "$id" --reason "$reason" --actor "$actor" 2>&1); then
      add "$(jq -nc --arg b "$id" --arg p "$url" --arg s "$sha" --arg h "$holder" '{bead: $b, pr: $p, result: "closed", sha: $s} + (if $h == "" then {} else {holder: $h} end)')"
    else
      # Put the claim back, so a refused close leaves the bead as it was found.
      [ -z "$holder" ] || limited "$WL_BD_SECS" bd update "$id" --claim --actor "$holder" >/dev/null 2>&1
      add "$(jq -nc --arg b "$id" --arg p "$url" --arg d "$(head -1 <<<"$out")" '{bead: $b, pr: $p, result: "error", detail: ("bd refused the close: " + $d)}')"
      status=3
    fi
  done < <(jq -r '.[] | (.labels // []) as $l | select($l | any(startswith("session:")) | not)
    | (.external_ref // "") as $ref
    | ($ref | test("/pull/[0-9]+")) as $isref
    | ($isref and ($l | index("source:ci") != null)) as $ci
    | [.id,
       (if $ci then $ref else ((.notes // "") | [scan("PR: (https?://[^ \n]+)") | .[0]] | last // "-") end),
       (if ((.assignee // "") != "") then .assignee else "-" end),
       (if ($isref and ($ci | not)) then "review-fix"
        elif ($l | any(. == "inbox" or . == "ask" or . == "retro" or startswith("retro:"))) then "not-work"
        elif .status == "open" and ((.assignee // "") != "") then "assigned"
        else "work" end)] | @tsv' <<<"$list")
done

printf '%s\n' "$results"
exit "$status"
