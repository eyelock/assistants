#!/usr/bin/env bash
# Builds a pull request's body, for open-pr.sh. Usage: open-pr-body.sh <byline> <body file or ""> <bead> <closing link>
# with the bead's JSON on stdin. The body is the file, else the bead's id, title and description; the
# byline comes first unless the file already opens with one, and the closing link last. Exit 1 if the file is empty.
set -uo pipefail
byline="${1:-}"; file="${2:-}"; bead="${3:-}"; closing="${4:-}"
shown=$(cat)
if [ -n "$file" ]; then
  body=$(cat "$file")
  [ -n "$(printf '%s' "$body" | tr -d '[:space:]')" ] || { echo "the body file $file is empty" >&2; exit 1; }
  first=$(printf '%s\n' "$body" | sed -n '/[^[:space:]]/{p;q;}')
  case "$first" in "${byline%% ·*}"*) ;; *) [ -z "$byline" ] || body="$byline"$'\n\n'"$body" ;; esac
else
  desc=$(jq -r '.description // ""' <<<"$shown")
  body="Bead: $bead"$'\n\n'"$(jq -r '.title // ""' <<<"$shown")"
  [ -z "$desc" ] || body="$body"$'\n\n'"$desc"
  [ -z "$byline" ] || body="$byline"$'\n\n'"$body"
fi
[ -z "$closing" ] || body="$body"$'\n\n'"$closing"
printf '%s' "$body"
