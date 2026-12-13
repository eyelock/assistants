#!/usr/bin/env bash
# Opens a draft pull request for a bead with its tracker item and release: the only way a worker opens
# one (see references/tracker.md; --help for the options). It REFUSES (exit 1, nothing opened) a bead
# with no external_ref (unless housekeeping or in an exempt_repos repository), a ref not matching
# item.pattern, an item with no release, a title or body holding a local machine path (even on a dry
# run), a review fix (external_ref is a PR URL: push to that PR) and, unless a dry run, no signing seat.
# Exit codes: 0 done, 1 bad args or refused, 2 not a Wheelhouse or no bead, 3 a tool or adapter failed.
set -uo pipefail

usage() {
  cat <<'EOF2'
Usage: open-pr.sh --bead <id> [--actor <seat>] [--title <title>] [--body-file <file>] [--base <branch>]
                  [--head <branch>] [--repo <owner/name>] [--dir <wheelhouse repo>] [--dry-run]

Opens a draft pull request for the bead from the current directory's repository, with its tracker item
linked and its release set, and prints JSON: {"url", "item", "release", "closing", "relation"} ("closes"
for the last open bead on the item, "part-of" otherwise). A dry run prints what it would do, adds
"signer", "base" and "body", and needs no --title (default: the bead's title).
--dir is the Wheelhouse (default: here). --base defaults to the default branch; a bead labelled hotfix
targets main, and one whose release has a branch hotfix/<release> targets that. --head defaults to the
upstream branch when its name differs from the local one.
--actor signs the body (first line: **Name** · <wheelhouse> <role> seat); else BEADS_ACTOR, else the
delegate in YNH_DELEGATION_RECORD, the first being a seat in the roster. With none, or an --actor that
is no seat, it refuses (a dry run signs nothing and reports "signer": "none"). A --body-file is signed
unless it already opens with that byline. "PR: <url>" is then noted on the bead (retried; exit 3 if not).
EOF2
}

refuse() { echo "open-pr: refused: $1" >&2; jq -n --arg r "$1" '{refused: $r}'; exit 1; }

# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="open-pr: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
bead=""; actor=""; title=""; body_file=""; base=""; head=""; repo=""; dir="."; dry=false
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --dry-run) dry=true; shift ;;
    --bead | --actor | --title | --body-file | --base | --head | --repo | --dir)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      case "$1" in
        --bead) bead="$2" ;; --actor) actor="$2" ;; --title) title="$2" ;; --body-file) body_file="$2" ;;
        --base) base="$2" ;; --head) head="$2" ;; --repo) repo="$2" ;; --dir) dir="$2" ;;
      esac
      shift 2 ;;
    *) usage >&2; exit 1 ;;
  esac
done
[ -n "$bead" ] || { usage >&2; exit 1; }
[ -z "$body_file" ] || [ -f "$body_file" ] || die 2 "no such body file: $body_file"
need jq
need bd
need gh
[ -d "$dir/.beads" ] || die 2 "$dir is not a Wheelhouse (no .beads)"

# The bead.
shown=$(cd "$dir" && limited "$WL_BD_SECS" bd show "$bead" --json 2>/dev/null) || die 2 "no bead $bead"
shown=$(bd_first <<<"$shown")
ref=$(jq -r '.external_ref // ""' <<<"$shown")
housekeeping=$(jq -r '[(.labels // [])[] | select(. == "housekeeping")] | length' <<<"$shown")

# A review fix: its external_ref is its pull request, which it pushes to; it opens none.
if grep -Eq '^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/pull/[0-9]+$' <<< "$ref"; then
  if $dry; then
    jq -n --arg pr "$ref" '{dry_run: true, review_fix: true, pr: $pr, exempt: true, item: "", release: "", closing: "", relation: "", gh: []}'
    exit 0
  fi
  refuse "bead $bead is a review fix: its external_ref is the pull request $ref, which it pushes to; open no new one"
fi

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

item=""; release=""; closing=""; flags=(); name=""; rname=""; relation=""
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

  # Is this the last open bead on the item? (open-pr-siblings.sh counts the others, by canonical id.)
  mine=$(bash "$adapter" canon "$item") || die 3 "the $kind adapter failed to canonicalise $item"
  others=$(bash "$here/open-pr-siblings.sh" "$dir" "$bead" "$adapter" "$kind" "$mine") || exit 3
  last="more"; [ "$others" -eq 0 ] && last=last

  [ -z "$repo" ] && repo=$(limited "$WL_GH_SECS" gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)
  relation="part-of"
  [ "$last" = last ] && relation=closes
  closing=$(bash "$adapter" closing "$item" "$last" "$repo") || die 3 "the $kind adapter failed to write the closing link"
  while IFS= read -r f; do [ -n "$f" ] && flags+=("$f"); done < <(bash "$adapter" pr-flags "$release")
fi

if [ -z "$title" ]; then
  title=$(jq -r '.title // ""' <<<"$shown")
  $dry || [ -n "$title" ] || { usage >&2; exit 1; }
fi
# The head: a local branch whose upstream has another name is named by its upstream.
if [ -z "$head" ]; then
  up=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) || up=""
  cur=$(git symbolic-ref --quiet --short HEAD 2>/dev/null) || cur=""
  if [ -n "$up" ] && [ -n "$cur" ]; then
    remote_branch="${up#*/}"
    [ "$remote_branch" = "$cur" ] || head="$remote_branch"
  fi
fi

# The body: the body file, else built from the bead (id, title, description); a byline first unless
# the file opens with one. The signer is the first roster seat of --actor, BEADS_ACTOR, the delegation record.
IFS='|' read -r who byline rec_seat < <(bash "$here/open-pr-signer.sh" "$actor" "$dir/$WL_ROSTER_REL" "$dir")
# A typo'd --actor is refused, not quietly replaced by BEADS_ACTOR or the record. A dry run with no
# seat goes on unsigned and reports signer: none; a real run refuses.
if [ -n "$actor" ] && [ "$who" != "$actor" ]; then
  refuse "--actor '$actor' is not a seat in the roster"
elif [ -z "$who" ] && ! $dry; then
  refuse "no roster seat to sign the PR with: pass --actor <seat>, or set BEADS_ACTOR (tried --actor '${actor}', BEADS_ACTOR '${BEADS_ACTOR:-}', delegation record '${rec_seat}')"
fi
if [ -n "$body_file" ]; then
  body=$(cat "$body_file")
  [ -n "$(printf '%s' "$body" | tr -d '[:space:]')" ] || refuse "the body file $body_file is empty"
  first=$(printf '%s\n' "$body" | sed -n '/[^[:space:]]/{p;q;}')
  case "$first" in "${byline%% ·*}"*) ;; *) [ -z "$byline" ] || body="$byline"$'\n\n'"$body" ;; esac
else
  bead_title=$(jq -r '.title // ""' <<<"$shown")
  bead_desc=$(jq -r '.description // ""' <<<"$shown")
  body="Bead: $bead"$'\n\n'"$bead_title"
  [ -z "$bead_desc" ] || body="$body"$'\n\n'"$bead_desc"
  [ -z "$byline" ] || body="$byline"$'\n\n'"$body"
fi
[ -z "$closing" ] || body="$body"$'\n\n'"$closing"

# Never post a local machine path: the title and body are checked whatever their source.
for part in title body; do
  # Line numbers count the title or body as sent (the byline is line 1), not the worker's own file.
  out=$(printf '%s\n' "${!part}" | bash "$here/no-local-paths.sh" "PR $part as sent (byline first)" 2>&1) ||
    refuse "$(printf '%s' "$out" | tr '\n' ' ')"
done

# The base: --base, else the hotfix branch, the hotfix label (main) or the default branch.
if [ -z "$base" ]; then
  hot=false; [ "$(jq -r '[(.labels // [])[] | select(. == "hotfix")] | length' <<<"$shown")" -gt 0 ] && hot=true
  base=$(bash "$here/open-pr-base.sh" "$repo" "$release" "$hot")
fi

args=(pr create --draft --title "$title" --body "$body")
[ -z "$base" ] || args+=(--base "$base")
[ -z "$head" ] || args+=(--head "$head")
[ -z "$repo" ] || args+=(--repo "$repo")
[ ${#flags[@]} -eq 0 ] || args+=("${flags[@]}")

if $dry; then
  ghjson='[]'
  for a in "${args[@]}"; do ghjson=$(jq -c --arg a "$a" '. + [$a]' <<<"$ghjson"); done
  jq -n --arg item "$item" --arg release "$release" --arg closing "$closing" --argjson gh "$ghjson" --arg base "$base" --arg body "$body" \
    --arg signer "${who:-none}" --arg iname "$name" --arg rname "$rname" --arg relation "$relation" --argjson exempt "$exempt" \
    '{dry_run: true, signer: $signer, exempt: $exempt, base: $base, body: $body, item: $item, item_name: $iname, release: $release, release_name: $rname, relation: $relation, closing: $closing, gh: $gh}'
  exit 0
fi
{ echo "open-pr: opening a draft PR${base:+ into $base}; body (${#body} characters)${body_file:+ from $body_file}:"; printf '%s\n' "$body" | sed 's/^/  | /'; } >&2
url=$(limited "$WL_GH_SECS" gh "${args[@]}") || die 3 "gh pr create failed"
grep -Eq '^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/pull/[0-9]+$' <<<"$url" ||
  die 3 "gh pr create printed no pull request URL (got: $url); check the repository for a PR it may have opened, then run: bd note $bead \"PR: <url>\""
# Note "PR: <url>" on the bead (retried: bd can be locked); a failure exits 3 after the result.
noted=false
for _try in 1 2 3; do
  if (cd "$dir" && limited "$WL_BD_SECS" bd note "$bead" "PR: $url" >/dev/null 2>&1); then noted=true; break; fi
  sleep "${OPEN_PR_NOTE_RETRY_SECS:-2}"
done
jq -n --arg url "$url" --arg item "$item" --arg release "$release" --arg closing "$closing" \
  --arg iname "$name" --arg rname "$rname" --arg relation "$relation" --argjson exempt "$exempt" \
  '{url: $url, exempt: $exempt, item: $item, item_name: $iname, release: $release, release_name: $rname, relation: $relation, closing: $closing}'
$noted || die 3 "opened $url but could not note it on $bead; run: bd note $bead \"PR: $url\""
