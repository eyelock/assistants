#!/usr/bin/env bash
# The doctor's check that every seat has its waker's delegates_to entry, and that every entry names a seat on
# the roster. Who wakes whom comes from the roster's group and role, never a name (WL_JQ_WAKERS in the
# work-graph skill's wheelhouse-lib.sh): the desk wakes every seat whose group is not workers, the seat whose
# role is dispatcher wakes every worker, and the desk wakes them when there is no dispatcher. A seat on trial
# (its harness on the checked-out branch, no roster entry yet) has no entry yet and is not flagged missing.
# It also checks that the desk's constitution (the root AGENTS.md) and the dispatcher's charter carry the
# waker's rule (assistants #444): the model:<tier> and effort:<level> labels and the usage_limit policy.
# Read-only; changes nothing.
#
# Usage: waker-checks.sh [--dir D]
# Output: a JSON array of {name, ok, level, detail, fix}, the shape of check.sh's "checks".
# Exit codes: 0 the checks ran, 1 bad args, 2 no roster, 3 jq or the library is missing.
set -uo pipefail
dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { echo "Usage: waker-checks.sh [--dir D]" >&2; exit 1; }; dir="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
need jq
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || { echo "no roster at $roster" >&2; exit 2; }

norm() { sed -e 's#^\./##' -e 's#/$##'; }
missing="" stray=""
# Every seat but the desk: its waker's manifest must list its harness.
while IFS=$'\t' read -r cmd harness wharness wcmd; do
  [ -n "$wcmd" ] || continue
  manifest="$dir/$wharness/.agents/harness/plugin.json"
  [ -f "$manifest" ] || continue
  want=$(printf '%s' "$harness" | norm)
  if ! jq -e --arg w "$want" '[(.delegates_to // [])[] | (.path // "" | sub("^\\./"; "") | sub("/$"; ""))] | any(. == $w)' "$manifest" >/dev/null 2>&1; then
    missing="$missing $cmd (no entry in $wcmd's delegates_to)"
  fi
done < <(jq -r "$WL_JQ_WAKERS"'. as $r | .seats[]? | select(.group != "desk" and .harness != ".")
  | . as $s | ($r | wl_waker($s.command)) as $w | select($w != null)
  | [$s.command, $s.harness, $w.harness, $w.command] | @tsv' "$roster" 2>/dev/null)
# Every entry of a waker's manifest: its path must be a roster seat's harness that this waker wakes.
while IFS=$'\t' read -r wcmd wharness; do
  manifest="$dir/$wharness/.agents/harness/plugin.json"
  [ -f "$manifest" ] || continue
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    p=$(printf '%s' "$path" | norm)
    owner=$(jq -r --arg p "$p" "$WL_JQ_WAKERS"'. as $r | [.seats[]? | select((.harness | sub("^\\./"; "") | sub("/$"; "")) == $p)][0] as $s
      | if $s == null then "none" else (($r | wl_waker($s.command)) // {command: "none"}).command end' "$roster")
    if [ "$owner" = none ] && ! jq -e --arg p "$p" '[.seats[]? | select((.harness | sub("^\\./"; "") | sub("/$"; "")) == $p)] | length > 0' "$roster" >/dev/null; then
      stray="$stray $p (in $wcmd's delegates_to, on no roster seat)"
    elif [ "$owner" != "$wcmd" ] && [ "$owner" != none ]; then
      stray="$stray $p (in $wcmd's delegates_to, but $owner wakes it)"
    fi
  done < <(jq -r '(.delegates_to // [])[] | .path // empty' "$manifest" 2>/dev/null)
done < <(jq -r "$WL_JQ_WAKERS"'([wl_desk, wl_dispatcher] | map(select(. != null)) | unique_by(.command))[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)

checks="[]"
if [ -n "$missing" ]; then
  checks=$(jq -c --arg d "seats their waker cannot wake, for want of a delegates_to entry:$missing" \
    '. + [{name: "seat wakers", ok: false, level: "warn", detail: $d,
      fix: "add each seat to its waker'"'"'s delegates_to (the desk wakes every seat that is not a worker; the dispatcher, found by its role, wakes every worker, else the desk does): run the add-seat skill'"'"'s scripts/waker.sh write --seat <command> --harness <path>, then ynh update"}]' <<<"$checks")
else
  checks=$(jq -c '. + [{name: "seat wakers", ok: true, level: "info", detail: "every seat has an entry in the delegates_to of the seat that wakes it", fix: ""}]' <<<"$checks")
fi
if [ -n "$stray" ]; then
  checks=$(jq -c --arg d "delegates_to entries that name no seat the owner wakes:$stray" \
    '. + [{name: "delegates_to entries", ok: false, level: "warn", detail: $d,
      fix: "remove each entry (or seat the seat in the roster, or move the entry to the seat that wakes it), then ynh update"}]' <<<"$checks")
else
  checks=$(jq -c '. + [{name: "delegates_to entries", ok: true, level: "info", detail: "every delegates_to entry of the desk and dispatcher names a seat on the roster that its owner wakes", fix: ""}]' <<<"$checks")
fi
# Every waker's charter carries the labels rule and the usage_limit policy.
norule=""
while IFS=$'\t' read -r wcmd wharness; do
  f="$dir/$wharness/AGENTS.md"
  [ -f "$f" ] || continue
  grep -q 'model:<tier>' "$f" && grep -q 'effort:<level>' "$f" && grep -q 'usage_limit' "$f" || norule="$norule $wcmd"
done < <(jq -r "$WL_JQ_WAKERS"'([wl_desk, wl_dispatcher] | map(select(. != null)) | unique_by(.command))[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
if [ -n "$norule" ]; then
  checks=$(jq -c --arg d "wakers whose charter lacks the model and effort labels rule or the usage_limit policy:$norule" \
    '. + [{name: "waker rules", ok: false, level: "warn", detail: $d,
      fix: "add to each charter the rule about the model:<tier> and effort:<level> labels and the usage_limit policy, as the create-wheelhouse skill'"'"'s desk section and the add-seat skill'"'"'s dispatcher template word them"}]' <<<"$checks")
else
  checks=$(jq -c '. + [{name: "waker rules", ok: true, level: "info", detail: "the desk and dispatcher charters carry the labels rule and the usage_limit policy", fix: ""}]' <<<"$checks")
fi
printf '%s\n' "$checks"
