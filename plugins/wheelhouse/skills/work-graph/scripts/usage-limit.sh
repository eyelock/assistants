#!/usr/bin/env bash
# The waker's policy for a seat that stopped on a vendor usage limit (assistants #444). ynh marks the
# delegation failed with reason usage_limit, and resets_at (RFC 3339, UTC) when the vendor said when the
# limit lifts. There is no retry, no model tier change and never another vendor: the bead waits.
#
#   usage-limit.sh record --bead <id> --seat <command> --from <you> --reason usage_limit [--resets-at <time>]
#   usage-limit.sh check  --bead <id>
#   usage-limit.sh clear  --bead <id> --from <you> --why <text>
#
# record releases the seat's session hold (session.sh release --stopped: only one this session took, or one
# whose ynh session is gone), notes `usage_limit: seat=<seat> resets_at=<time|none> at=<now>` on the bead and,
# unless you are the desk, reports it to the desk, which tells the human. It takes reason and resets_at as
# the delegation's status, result or list gives them; give no --resets-at when it has none. Never guess one.
# check says whether the bead may be woken: the last usage_limit note on the bead decides. With a reset time
# it waits until that time has passed; with none it waits until someone clears it.
# clear notes that the bead may be woken again (a human says the limit has lifted).
#
# Options: --dir <wheelhouse repo> (default .). USAGE_LIMIT_NOW=<RFC 3339> sets the time for tests.
# Output: one JSON object.
#   record  {bead, seat, resets_at, hold, report}   hold: released|not-held|not-yours|unknown; report:
#           sent|desk|failed (on failed, tell the desk or the human yourself)
#   check   {bead, wake, resets_at}                 resets_at is null when there is no limit or no time
#   clear   {bead, wake: true}
# Exit codes: 0 done (check: may be woken), 1 bad args, 2 not a Wheelhouse, 3 a tool is missing or bd failed,
# 4 the reason is not usage_limit (record: nothing was done), 10 check: do not wake it.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: usage-limit.sh record --bead <id> --seat <command> --from <you> --reason usage_limit [--resets-at <RFC 3339>]
       usage-limit.sh check  --bead <id>
       usage-limit.sh clear  --bead <id> --from <you> --why <text>
       (all take [--dir <wheelhouse repo>])
USAGE
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh" || { echo "wheelhouse-lib.sh not found beside $0" >&2; exit 3; }

cmd="${1:-}"
case "$cmd" in record | check | clear) shift ;; --help | -h) usage; exit 0 ;; *) usage >&2; exit 1 ;; esac
dir="." bead="" seat="" from="" reason="" resets="" why=""
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --dir | --bead | --seat | --from | --reason | --resets-at | --why)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      case "$1" in
        --dir) dir="$2" ;; --bead) bead="$2" ;; --seat) seat="$2" ;; --from) from="$2" ;;
        --reason) reason="$2" ;; --resets-at) resets="$2" ;; --why) why="$2" ;;
      esac
      shift 2 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
[ -n "$bead" ] || { usage >&2; exit 1; }
if [ "$cmd" != check ]; then
  wl_valid_command "$from" || { echo "--from <your command> is needed" >&2; exit 1; }
fi
if [ "$cmd" = record ]; then
  wl_valid_command "$seat" || { echo "--seat <command> is needed" >&2; exit 1; }
  [ -n "$reason" ] || { echo "--reason is needed: the delegation's reason code" >&2; exit 1; }
  [ "$reason" = usage_limit ] || { echo "reason '$reason' is not usage_limit: nothing done" >&2; exit 4; }
fi
[ "$cmd" != clear ] || [ -n "$why" ] || { echo "--why is needed" >&2; exit 1; }
need jq
need bd
[ -f "$dir/$WL_ROSTER_REL" ] || { echo "not a Wheelhouse (no $dir/$WL_ROSTER_REL)" >&2; exit 2; }
cd "$dir" || exit 2

# An RFC 3339 UTC time as epoch seconds; fails on anything else.
epoch() { jq -rn --arg t "$1" '$t | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601' 2>/dev/null; }
now="${USAGE_LIMIT_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
bd_secs="${WL_BD_SECS:-20}"
note() { limited "$bd_secs" bd update "$bead" --append-notes "$1" --actor "$from" >/dev/null 2>&1 || die 3 "could not note on $bead"; }

case "$cmd" in
  record)
    if [ -n "$resets" ]; then
      epoch "$resets" >/dev/null || { echo "--resets-at is not an RFC 3339 UTC time: $resets (leave it out when the vendor gave none)" >&2; exit 1; }
    fi
    session="$here/../../wake/scripts/session.sh"
    hold=unknown
    if [ -f "$session" ]; then
      hold=$(bash "$session" release --seat "$seat" --stopped 2>/dev/null | jq -r '.state // "unknown"' 2>/dev/null) || hold=unknown
      [ -n "$hold" ] || hold=unknown
    fi
    note "usage_limit: seat=$seat resets_at=${resets:-none} at=$now"
    desk=$(jq -r '(([.seats[]? | select(.group == "desk")][0]) // ([.seats[]? | select(.harness == ".")][0])).command // empty' "$WL_ROSTER_REL" 2>/dev/null)
    report=desk
    if [ "$from" != "$desk" ]; then
      if [ -n "$resets" ]; then until="until $resets"; else until="until cleared: the vendor gave no reset time"; fi
      if bash "$here/ask.sh" open --kind report --to desk --from "$from" --bead "$bead" \
        --title "$bead: $seat stopped on a usage limit" \
        --description "Tell the human. Nothing is woken for $bead $until. No retry and no model change. Seat hold: $hold." >/dev/null 2>&1; then
        report=sent
      else
        report=failed
      fi
    fi
    jq -nc --arg b "$bead" --arg s "$seat" --arg r "$resets" --arg h "$hold" --arg p "$report" \
      '{bead: $b, seat: $s, resets_at: (if $r == "" then null else $r end), hold: $h, report: $p}' ;;
  clear)
    note "usage_limit cleared: $why at=$now"
    jq -nc --arg b "$bead" '{bead: $b, wake: true}' ;;
  check)
    out=$(limited "$bd_secs" bd show "$bead" --json 2>/dev/null) || die 3 "could not read $bead"
    last=$(bd_first <<<"$out" | jq -r '[(.notes // "") | split("\n")[] | select(test("^usage_limit( cleared)?: "))] | last // ""') || die 3 "could not read $bead"
    wake=true at=""
    case "$last" in
      "usage_limit: "*)
        at=$(sed -n 's/.* resets_at=\([^ ]*\).*/\1/p' <<<"$last")
        [ "$at" != none ] || at=""
        wake=false
        if [ -n "$at" ]; then
          until_s=$(epoch "$at") && now_s=$(epoch "$now") && [ "$now_s" -ge "$until_s" ] && wake=true
        fi ;;
    esac
    jq -nc --arg b "$bead" --argjson w "$wake" --arg r "$at" '{bead: $b, wake: $w, resets_at: (if $r == "" then null else $r end)}'
    [ "$wake" = true ] || exit 10 ;;
esac
