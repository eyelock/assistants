#!/usr/bin/env bash
# The record sensor for finished work: prints, as one JSON line each, a work bead whose pull request has
# opened (a "PR: <url>" note, which open-pr.sh writes) or a review fix whose pull request head has moved,
# so a worker's finished work reaches the desk within one patrol tick, whoever dispatched it and however
# its run ended.
#
# A line, one for each pull request and head:
#   {"kind":"ready-for-review","bead","beads","title","repo","url","head","review_fix"}
# "beads" names every bead on that pull request at that head, "bead" and "title" are the first (a work bead
# before a review fix), and "review_fix" is true only when every one is a review fix. It is news when a
# work bead's pull request opens (a "PR: <url>" note, which open-pr.sh writes) or when the head of a pull
# request a bead was already on moves (a fix pushed, a worker's later commit). A review fix bead seen for
# the first time is recorded quietly: it was filed at the head that was reviewed, so nothing has been fixed.
# A pull request's CI bead (label source:ci, external_ref that pull request) counts as a review fix here.
# The first run, with no memory yet, saves the heads it sees and prints nothing, so a Wheelhouse is not
# flooded with every pull request already open. The memory is .wheelhouse/ready-for-review.json; it holds
# only the pairs still open, and a pull request gh cannot read keeps its last pair, so nothing is lost
# or printed twice. A pull request that is not open is skipped.
# Usage: ready-for-review.sh [--dir <wheelhouse>] [--no-save]
# Exit: 0 done, 1 unknown argument, 2 not a Wheelhouse, 3 jq or bd missing or bd failed, 4 could not save.
set -uo pipefail
dir=.; save=1
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir=${2:?--dir needs a path}; shift 2 ;;
    --no-save) save=0; shift ;;
    *) echo "ready-for-review: unknown argument: $1" >&2; exit 1 ;;
  esac
done
command -v jq >/dev/null 2>&1 && command -v bd >/dev/null 2>&1 || { echo "ready-for-review: jq and bd are needed" >&2; exit 3; }
[ -d "$dir/.beads" ] || { echo "ready-for-review: $dir is not a Wheelhouse (no .beads/)" >&2; exit 2; }
dir=$(cd "$dir" && pwd)
state="$dir/.wheelhouse/ready-for-review.json"

beads=$(cd "$dir" && bd list --json --limit 0 2>/dev/null) && [ -n "$beads" ] && jq -e 'type == "array"' <<<"$beads" >/dev/null 2>&1 ||
  { echo "ready-for-review: could not read the work graph" >&2; exit 3; }

# Open work beads with a pull request, newest PR note first; not asks, retros, inbox, holds or epics.
cands=$(jq -c '
  def lbl: (.labels // []);
  def prurl: ([(.notes // "") | scan("PR: (https://github.com/[^ \\n]+/pull/[0-9]+)") | .[0]] | last)
    // (if (.external_ref // "") | test("github.com/.+/pull/[0-9]+$") then .external_ref else null end);
  [.[] | select(.status != "closed" and .issue_type != "epic")
   | select((lbl | map(select(. == "inbox" or . == "ask" or . == "retro" or . == "hold" or startswith("session:") or startswith("inbox:") or startswith("ask:"))) | length) == 0)
   | prurl as $u | select($u != null)
   | {bead: .id, title, url: $u, review_fix: ((lbl | index("review-fix")) != null or (lbl | index("source:ci")) != null and .external_ref == $u or (.title | test("^([a-z]+ #[0-9]+ )?review fix"; "i"))),
      repo: ((lbl | map(select(startswith("repo:"))) | first // "") | sub("^repo:"; ""))}]' <<<"$beads")

old='null'; [ -f "$state" ] && old=$(jq -c '.' "$state" 2>/dev/null || echo null)
[ "$old" = null ] || jq -e 'type == "array"' <<<"$old" >/dev/null 2>&1 || old='null'

keys='[]'; news='[]'
while IFS= read -r c; do
  [ -n "$c" ] || continue
  u=$(jq -r .url <<<"$c"); b=$(jq -r .bead <<<"$c")
  repo=${u#https://github.com/}; repo=${repo%/pull/*}; num=${u##*/}
  if ! pr=$(gh pr view "$num" -R "$repo" --json headRefOid,state 2>/dev/null) || ! head=$(jq -er '.headRefOid' <<<"$pr" 2>/dev/null); then
    keys=$(jq -c --arg b "$b" --argjson old "$old" '. + [($old // [])[] | select(startswith($b + "@"))]' <<<"$keys")
    continue
  fi
  [ "$(jq -r .state <<<"$pr")" = OPEN ] || continue
  k="$b@$head"
  keys=$(jq -c --arg k "$k" '. + [$k]' <<<"$keys")
  [ "$old" != null ] || continue
  jq -e --arg k "$k" 'index($k) != null' <<<"$old" >/dev/null && continue
  # Seen before at another head: the head moved. Never seen: a pull request just opened, unless a review
  # fix, which was filed at the reviewed head.
  if ! jq -e --arg b "$b" 'any(.[]; startswith($b + "@"))' <<<"$old" >/dev/null && [ "$(jq -r .review_fix <<<"$c")" = true ]; then continue; fi
  news=$(jq -c --argjson c "$c" --arg h "$head" '. + [$c + {head: $h}]' <<<"$news")
done < <(jq -c '.[]' <<<"$cands")
# One line for each pull request and head, naming the beads on it.
news=$(jq -c 'group_by([.url, .head]) | map(sort_by(.review_fix) | {kind: "ready-for-review", bead: .[0].bead, beads: map(.bead), title: .[0].title,
  repo: .[0].repo, url: .[0].url, head: .[0].head, review_fix: all(.[]; .review_fix)})' <<<"$news")

if [ "$save" = 1 ]; then
  mkdir -p "$dir/.wheelhouse" && { [ -f "$dir/.wheelhouse/.gitignore" ] || printf '*\n' >"$dir/.wheelhouse/.gitignore"; }
  jq -c 'unique' <<<"$keys" >"$state.new" && mv "$state.new" "$state" || { echo "ready-for-review: could not save $state" >&2; exit 4; }
fi
jq -c '.[]' <<<"$news"
