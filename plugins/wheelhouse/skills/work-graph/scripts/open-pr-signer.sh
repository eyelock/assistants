#!/usr/bin/env bash
# Names the seat that signs a pull request, for open-pr.sh. Usage: open-pr-signer.sh <actor> <roster.json> <wheelhouse dir>
# Prints one line, separated by |: the seat (empty if none), its byline (**Name** · <wheelhouse> <role> seat), the seat in the delegation
# record. The seat is the first of <actor>, BEADS_ACTOR and the delegate in YNH_DELEGATION_RECORD
# ("<source>/<seat>") that is a seat in the roster; a worker's role is "worker".
set -uo pipefail
actor="${1:-}"; roster="${2:-}"; dir="${3:-.}"
rec_seat=""
if [ -n "${YNH_DELEGATION_RECORD:-}" ] && [ -f "$YNH_DELEGATION_RECORD" ]; then
  rec_seat=$(jq -r '.delegate // "" | split("/") | last' "$YNH_DELEGATION_RECORD" 2>/dev/null) || rec_seat=""
fi
who=""; role=""
for cand in "$actor" "${BEADS_ACTOR:-}" "$rec_seat"; do
  [ -n "$cand" ] || continue
  if r=$(jq -er --arg w "$cand" '
      [.seats[]? | select(.command == $w)] | first // empty
      | (.role // "") | if . == "specialist-worker" then "worker" else . end' "$roster" 2>/dev/null); then
    who="$cand"; role="$r"; break
  fi
done
byline=""
if [ -n "$who" ]; then
  cap="$(printf '%s' "$who" | cut -c1 | tr '[:lower:]' '[:upper:]')$(printf '%s' "$who" | cut -c2-)"
  wname=$(jq -r '.wheelhouse // empty' "$roster" 2>/dev/null) || wname=""
  [ -n "$wname" ] || wname=$(basename "$(cd "$dir" && pwd)")
  if [ -n "$role" ]; then byline="**$cap** · $wname $role seat"; else byline="**$cap**"; fi
fi
printf '%s|%s|%s\n' "$who" "$byline" "$rec_seat"
