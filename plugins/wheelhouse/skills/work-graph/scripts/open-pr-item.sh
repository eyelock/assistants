#!/usr/bin/env bash
# The tracker item and release of a bead's pull request, or why open-pr.sh refuses the bead. open-pr.sh and the
# bead-not-dispatchable record sensor both call it, so what one refuses the other counts. Usage:
#   open-pr-item.sh <wheelhouse> <bead id>      with the bead's JSON on stdin
# Exit 0 prints {kind, exempt, item, release, item_name, release_name} (item and release are empty when the bead
# needs none); exit 1 prints the reason for the refusal; exit 3 when tracker.json or the adapter can't say.
# A review fix or a PR's CI bead (external_ref is a pull request) is its caller's to handle, before this.
set -uo pipefail
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="open-pr: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh"
refuse() { printf '%s\n' "$1"; exit 1; }
[ "${1:-}" != "--help" ] || { sed -n 2,7p "$0"; exit 0; }
[ $# -eq 2 ] || { echo "usage: open-pr-item.sh <wheelhouse> <bead id>" >&2; exit 3; }
dir="$1"; bead="$2"
shown=$(cat)
ref=$(jq -r '.external_ref // ""' <<<"$shown") || die 3 "bead $bead's JSON could not be read"
housekeeping=$(jq -r '[(.labels // [])[] | select(. == "housekeeping")] | length' <<<"$shown")

# The tracker config.
kind=none
if [ -f "$dir/tracker.json" ]; then
  kind=$(jq -er '.kind' "$dir/tracker.json" 2>/dev/null) || die 3 "$dir/tracker.json is not valid, or has no kind"
  # kind names an adapter file, so it must be a plain word, never a path.
  grep -Eq '^[a-z0-9_-]+$' <<< "$kind" || die 3 "tracker.json kind must be lower-case letters, digits, - or _"
fi

# Exempt by repository: the bead's repo: label is in the config's exempt_repos. A list that is not
# an array of strings is a fault, never "nothing exempt".
exempt=false
if [ "$kind" != none ]; then
  jq -e '(.exempt_repos // []) | type == "array" and all(type == "string")' "$dir/tracker.json" >/dev/null 2>&1 ||
    die 3 "tracker.json exempt_repos must be a list of repository names"
  hit=$(jq -r --argjson b "$shown" '
    (.exempt_repos // []) as $ex
    | ($b | [(.labels // [])[] | select(startswith("repo:")) | ltrimstr("repo:")]) as $repos
    | [$repos[] | select(. as $r | $ex | index($r))] | length' "$dir/tracker.json") ||
    die 3 "could not read exempt_repos"
  [ "$hit" -gt 0 ] && exempt=true
fi

item=""; release=""; name=""; rname=""
if [ "$kind" != none ] && ! $exempt && { [ -n "$ref" ] || [ "$housekeeping" -eq 0 ]; }; then
  name=$(jq -r '.item.name // "item"' "$dir/tracker.json")
  rname=$(jq -r '.release.name // "release"' "$dir/tracker.json")
  [ -n "$ref" ] || refuse "bead $bead has no external_ref: a build bead links its tracker $name (file the $name, then set the bead's external_ref), or carries the housekeeping label if it has none"
  # The pattern is required, and checked before the adapter is called. The adapter checks the
  # reference again against its own strict form, and passes it to the tracker's CLI as one argument.
  pattern=$(jq -r '.item.pattern // empty' "$dir/tracker.json")
  [ -n "$pattern" ] || die 3 "tracker.json has no item.pattern; refusing to run its commands"
  grep -Eq -- "$pattern" <<< "$ref" ||
    refuse "bead $bead's external_ref does not look like a tracker $name (expected to match $pattern)"
  case "$ref" in *$'\n'*) refuse "bead $bead's external_ref spans several lines" ;; esac
  item="$ref"
  adapter="$here/tracker-$kind.sh"; [ -f "$adapter" ] || adapter="$here/tracker-generic.sh"
  release=$(bash "$adapter" release "$item") || die 3 "the $kind adapter could not read the release of $item"
  [ -n "$release" ] || refuse "the tracker $name $item has no $rname: set it in the tracker, then open the PR"
fi
jq -nc --arg kind "$kind" --argjson exempt "$exempt" --arg item "$item" --arg release "$release" --arg iname "$name" --arg rname "$rname" \
  '{kind: $kind, exempt: $exempt, item: $item, release: $release, item_name: $iname, release_name: $rname}'
