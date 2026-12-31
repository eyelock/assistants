#!/usr/bin/env bash
# ready-for-merge.sh: the step after a review's verdict, in one script. The reviewer's step: set the
# pull request's merge label, take it out of draft, and write the verdict as one note on the work bead:
# "review <sha7> ✅ merge:<method>". No merge bead is filed: inbox.sh show lists the open work bead whose
# latest review note is ✅ at the pull request's current head under "Ready to merge", and it leaves that
# list by itself when the work bead closes on the merge.
# The pull request judged is the one the bead's last "PR: <url>" note names. When that is not --url (a
# back-merge's verdict goes on its release bead), the note starts with a "PR: <url>" line of its own.
#
# Usage: ready-for-merge.sh --url <pull request URL> --bead <the bead it closes> \
#                           --method <merge method> [--from <seat>, else $BEADS_ACTOR] [--dir <wheelhouse repo>]
#
# The merge methods, and the label that names each on a pull request, are the keys and values of
# wheelhouse.json's merge_labels (default: "merge commit" -> "merge: merge commit", "squash" ->
# "merge: squash").
# Refuses, changing nothing, when the work bead's latest review note is already ✅ at the pull request's
# current head, when an old-style merge bead (inbox:merge) for that URL is still open, when the pull
# request is merged or closed, when the repository lacks the label (it belongs in its labels.tf; this
# script never creates one), or when an argument is missing. The repository is read from the URL.
# Prints {bead, note}, the note it wrote. Exit: 0 done, 1 refused or bad arguments, 3 a tool failed.
# Never merges. Run it from the Wheelhouse repository's root, or pass --dir.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="ready-for-merge: "

url="" bead="" method="" from="${BEADS_ACTOR:-}" dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --url | --bead | --method | --from | --dir)
      [ $# -ge 2 ] || die 1 "$1 needs a value"
      case "$1" in --url) url="$2" ;; --bead) bead="$2" ;; --method) method="$2" ;; --from) from="$2" ;; --dir) dir="$2" ;; esac
      shift 2 ;;
    -h | --help) sed -n 2,21p "$0"; exit 0 ;;
    *) die 1 "unknown argument: $1" ;;
  esac
done
[ -n "$url" ] || die 1 "--url is required"
[ -n "$bead" ] || die 1 "--bead is required (the bead the pull request closes)"
[ -n "$method" ] || die 1 "--method is required"
[ -n "$from" ] || die 1 "say which seat is filing the verdict: --from <seat>, or set BEADS_ACTOR"
[[ "$url" =~ ^https://github\.com/([^/]+)/([^/]+)/pull/([0-9]+)$ ]] || die 1 "--url must be a pull request URL, https://github.com/<owner>/<repo>/pull/<n>"
owner="${BASH_REMATCH[1]}" repo="${BASH_REMATCH[2]}"
for t in gh bd jq; do need "$t"; done
[ -d "$dir" ] || die 1 "no such directory: $dir"

labels_conf=$(wl_conf merge_labels "$dir") || die 3 "$dir/wheelhouse.json could not be read (wl_conf merge_labels failed)"
label=$(jq -r --arg m "$method" '.[$m] // empty' <<<"$labels_conf")
[ -n "$label" ] || die 1 "--method must be one of: $(jq -r 'keys | map("'\''" + . + "'\''") | join(", ")' <<<"$labels_conf") (merge_labels in wheelhouse.json)"

# 1. Refuse a second ✅ at the same head, and (while old beads are still around) a second merge bead
# for the same pull request. A closed merge bead is either merged (the state check below refuses) or
# withdrawn, and doesn't block a later verdict.
existing=$(cd "$dir" && limited "$WL_BD_SECS" bd list --external-ref "$url" --label inbox:merge --json 2>/dev/null) || die 3 "bd list failed"
n=$(bd_data <<<"$existing" | jq -r 'length' 2>/dev/null) || die 3 "couldn't read bd's answer"
[ "$n" = 0 ] || die 1 "a merge bead for $url is already open ($(bd_data <<<"$existing" | jq -r 'map(.id) | join(", ")')): not writing a ✅ note"

# 2. The pull request must be open.
state=$(limited "$WL_GH_SECS" gh pr view "$url" --json state,isDraft,headRefOid --jq '"\(.state) \(.isDraft) \(.headRefOid[0:7])"' 2>/dev/null) || die 3 "gh couldn't read $url"
head7="${state##* }"
case "${state% *}" in
  "OPEN true") draft=1 ;;
  "OPEN false") draft=0 ;;
  *) die 1 "$url is not open (${state% *}): no ✅ note" ;;
esac
[[ "$head7" =~ ^[0-9a-f]{7}$ ]] || die 3 "gh gave no head commit for $url"
workbead=$(cd "$dir" && wl_read_bead "$bead") || exit $?
latest=$(wl_latest_review_note <<<"$workbead")
case "$latest" in
  "review $head7 ✅"*) die 1 "$bead already has '$latest': a ✅ at the same head ($head7) is not written twice" ;;
esac

# 3. The label must already exist (labels are declared in the repository's labels.tf, never created
# here), then label, out of draft, and the bead.
labels=$(limited "$WL_GH_SECS" gh label list -R "$owner/$repo" --limit 200 --json name --jq '.[].name' 2>/dev/null) || die 3 "gh couldn't list the labels of $owner/$repo"
grep -Fxq "$label" <<<"$labels" || die 1 "$owner/$repo has no label '$label': it belongs in that repository's labels.tf (never created by hand). Nothing was changed"
limited "$WL_GH_SECS" gh pr edit "$url" --add-label "$label" >/dev/null || die 3 "couldn't set the label '$label' on $url"
if [ "$draft" = 1 ]; then
  limited "$WL_GH_SECS" gh pr ready "$url" >/dev/null || die 3 "couldn't take $url out of draft"
fi
note="review $head7 ✅ merge:$method"
# inbox.sh reads the pull request from the bead's last "PR: <url>" note: name this one if it isn't that.
noted=$(jq -r '[(.notes // "") | scan("PR: ([^ \\n]+/pull/[0-9]+)") | .[0]] | last // ""' <<<"$workbead") || die 3 "couldn't read the notes of $bead"
[ "$noted" = "$url" ] || note="PR: $url"$'\n'"$note"
(cd "$dir" && limited "$WL_BD_SECS" bd note "$bead" "$note" --actor "$from" >/dev/null 2>&1) ||
  die 3 "the pull request is out of draft and labelled, but the verdict note was not written: run bd note $bead \"$note\" --actor $from"
jq -nc --arg bead "$bead" --arg note "$note" '{bead: $bead, note: $note}'
