#!/usr/bin/env bash
# Names the seat that signs a pull request, for open-pr.sh. Usage: open-pr-signer.sh <actor> <roster.json>
# Prints one line, tab-separated: the seat (empty if none), its byline role, the seat in the delegation
# record. The seat is the first of <actor>, BEADS_ACTOR and the delegate in YNH_DELEGATION_RECORD
# ("<source>/<seat>") that is a seat in the roster; a worker's role is "worker".
set -uo pipefail
actor="${1:-}"; roster="${2:-}"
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
printf '%s\t%s\t%s\n' "$who" "$role" "$rec_seat"
