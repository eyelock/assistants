#!/usr/bin/env bash
# One live session per seat: a session bead per seat, labelled session:<command>, held by that seat from
# its wake until its handoff releases it (assistants #179; design ynw-zr1y, decisions 9 to 13).
#
#   session.sh take    --seat <command> [--dir <wheelhouse>] [--force]
#   session.sh release --seat <command> [--dir <wheelhouse>]
#
# The hold is the bead's claim (status in_progress, assignee the seat), not bd's lease expiry: nothing here
# uses bd's --claim, so no lease lapses and nothing reclaims it. A crashed session therefore stays held
# until a start is forced. The bead's notes say who holds it: {token, label, started}.
#
# take prints one JSON object on stdout and exits 0 whatever the state:
#   {state: held, bead}                          the seat took the hold (a new bead is made on first use)
#   {state: held, bead, resumed: true}          only when a hold with this session's own token and an owed-release
#                                                note was taken back (see below); the wake shows **Hold taken back**.
#                                                Absent on an ordinary take, never false.
#   {state: refused, bead, holder: {label, started}}   another session holds it: the wake must stop
#   {state: forced, bead, replaced: {label, started}}  --force took it over and commented which it replaced
#   {state: unknown, why}                        bd could not be read or written; the wake carries on
# release prints {state: released|not-held|not-yours|unknown, bead}. A session releases only the hold
# it took: the token is a short hash of the vendor's session id (CLAUDE_CODE_SESSION_ID, which Claude
# Code sets), so a refused second session, whose session-end hook also runs release, leaves the live
# session's hold alone. A vendor that gives no session id (Codex, Copilot, OpenCode, Cursor today) has no
# token, so each refused take adds one line to a count for the seat (in TMPDIR) and each tokenless release
# spends one line and releases nothing; a release that finds the count empty releases the hold. So with the
# live session and N refused ones, the first N ends release nothing and only the last frees the hold, and
# no number of refused sessions can free a live one's hold. Chosen over releasing whatever the seat holds,
# and over one flag, which the second refused session's end would find spent. If the live session ends
# among the first N, the hold stays until forced (the safe side).
#
# A release that cannot reach bd (busy, locked, failing) is tried again until its budget is spent, and
# when it still fails it leaves a note in TMPDIR that this token owes the seat a release. Seats the
# desk runs as subagents all share the desk's session id, so they share its token, and a later start
# of the same seat by the same session that finds a hold with its own token AND that note takes the
# hold back (state held, resumed true) instead of being refused by its own earlier run. Without the
# note a hold with the same token is still refused: another subagent of that seat may be live.
#
# Dead holds (assistants #440): the hold's notes also carry the holder's ynh session id (YNH_SESSION_ID). A run
# that ends with no handoff (the session closed, a crash, a usage limit) never runs its session-end hook, or
# runs it with no token, so nothing releases the hold. A later take that finds a hold whose ynh session is
# absent from `ynh ps` (which lists live sessions only) takes it back by itself: state held, recovered
# {label, started}, and a comment on the session bead. If the holder cannot be told (no ynh, ynh ps failing,
# no ynh id in the hold, as for a hold taken before this) the hold is refused as before and --force remains.
# A session whose process is alive is always listed, so a live holder is never taken.
#
# Only a human, answering the refused seat's question, or the desk, after checking that the seat's
# named session (<wheelhouse>-<command>) is absent from ListAgents, may pass --force. A seat never forces
# on its own. A take's bd calls (up to 4, see call_secs below) each get half of WAKE_BD_SECS (default 20, so
# 10), 40 seconds at most in all, kill grace not counted (WL_KILL_GRACE, 2, comes on top of a call that
# reaches its limit); a release shares WAKE_BD_SECS between its read and its update. The read of the session
# bead and the take are tried again when bd is busy (wl_retry), never on a stale guard (exit 13).
# Exit codes: 0 done (see state), 1 bad args, 2 not a Wheelhouse, 3 a tool it needs is missing.
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: session.sh take --seat <command> [--dir <wheelhouse repo>] [--force]
       session.sh release --seat <command> [--dir <wheelhouse repo>]

take claims the seat's session bead, or reports who holds it; release lets go of it.
--force (take only) takes over a hold: for a human, or the desk after checking, never the seat itself.
EOF
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }

cmd="${1:-}"
case "$cmd" in take | release) shift ;; --help | -h) usage; exit 0 ;; *) usage >&2; exit 1 ;; esac
seat=""
dir="."
force=0
while [ $# -gt 0 ]; do
  case "$1" in
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --force) force=1; shift ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
[ -n "$seat" ] || { echo "no seat: pass --seat <command>" >&2; usage >&2; exit 1; }
[ "$force" = 0 ] || [ "$cmd" = take ] || { echo "--force is for take" >&2; exit 1; }
wl_valid_command "$seat" || { echo "not a seat command: $seat" >&2; exit 1; }
for tool in jq bd; do need "$tool"; done
[ -f "$dir/$WL_ROSTER_REL" ] || { echo "not a Wheelhouse (no $dir/$WL_ROSTER_REL)" >&2; exit 2; }
cd "$dir" || exit 2

bd_secs="${WAKE_BD_SECS:-20}"
# A take can make up to 4 bd calls (the read and the take, then the re-read after a lost race; or the
# read, the create, the take and the re-read on first use; or the read, the forced update and its comment),
# so each gets half of WAKE_BD_SECS: the four together stay within 2 x WAKE_BD_SECS, the 40 seconds the
# wake's worst case counts for the session bead. A release makes the read and an update loop that share
# WAKE_BD_SECS.
call_secs=$bd_secs
if [ "$cmd" = take ]; then call_secs=$(( bd_secs / 2 )); [ "$call_secs" -ge 1 ] || call_secs=1; fi
began=$SECONDS
label="session:$seat"

# This session: a token (a hash of the vendor's session id, never the id itself, or WAKE_SESSION_TOKEN),
# a label to show a human (no host name or user: the bead is shared), and the time it started.
token="${WAKE_SESSION_TOKEN:-}"
if [ -z "$token" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  token=$(printf '%s' "$CLAUDE_CODE_SESSION_ID" | shasum -a 256 2>/dev/null | cut -c1-8)
fi
# With no token, each refused take adds a line to this count, and each release spends one line.
marker="${TMPDIR:-/tmp}/wheelhouse-session-refused.$(printf '%s' "$PWD" | shasum -a 256 2>/dev/null | cut -c1-8).$seat"
mylabel="${WAKE_SESSION_LABEL:-${seat} session ${token:-(pid $PPID)}}"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# The ynh session this run is (ynh sets YNH_SESSION_ID), kept in the hold so a later start can ask `ynh ps`
# whether the holder is still alive (assistants #440).
ynhsid="${WAKE_YNH_SESSION_ID:-${YNH_SESSION_ID:-}}"
mynotes=$(jq -nc --arg t "$token" --arg l "$mylabel" --arg s "$now" --arg y "$ynhsid" '{token: $t, label: $l, started: $s} + (if $y != "" then {ynh: $y} else {} end)')

# A release that fails records that this token owes the seat a release (see the header).
owed="${TMPDIR:-/tmp}/wheelhouse-session-release-owed.$(printf '%s' "$PWD" | shasum -a 256 2>/dev/null | cut -c1-8).$seat"
owe() { [ "$cmd" = release ] && [ -n "$token" ] && printf '%s\n' "$token" >"$owed" 2>/dev/null; return 0; }

unknown() { owe; jq -nc --arg why "$1" '{state: "unknown", why: $why}'; exit 0; }

# The seat's session bead: its id, status, assignee and notes, or nothing when it has none yet.
bead=""
find_bead() {
  local out
  out=$(wl_retry "$call_secs" bd list --label "$label" --all --json 2>/dev/null) || return 1
  out=$(bd_data <<<"$out" 2>/dev/null) || return 1
  bead=$(jq -c '[.[]?] | sort_by(.created_at) | .[0] // {}' <<<"$out" 2>/dev/null) || return 1
}
find_bead || unknown "bd could not be read (busy or failing)"
id=$(jq -r '.id // empty' <<<"$bead")
status=$(jq -r '.status // empty' <<<"$bead")
holder=$(jq -c '(.notes // "") | (try fromjson catch {label: "an earlier session", started: null}) | {label: (.label // "an earlier session"), started: (.started // null), token: (.token // ""), ynh: (.ynh // "")}' <<<"$bead" 2>/dev/null || echo '{"label":"an earlier session","started":null,"token":"","ynh":""}')

if [ "$cmd" = release ]; then
  rel() { jq -nc --arg s "$1" --arg b "$id" '{state: $s, bead: $b}'; exit 0; }
  if [ -z "$token" ] && [ -s "$marker" ]; then
    rest=$(tail -n +2 "$marker"); if [ -n "$rest" ]; then printf '%s\n' "$rest" >"$marker"; else rm -f "$marker"; fi
    rel not-yours
  fi
  [ -n "$id" ] || rel not-held
  [ "$status" = in_progress ] || rel not-held
  holdtoken=$(jq -r .token <<<"$holder")
  # A session that has a token lets go only of the hold it took; a hold with no token is anyone's.
  if [ -n "$token" ] && [ -n "$holdtoken" ] && [ "$token" != "$holdtoken" ]; then rel not-yours; fi
  # Retry within the budget: a bd busy with another seat's write often frees within a second or two.
  deadline=$(( began + bd_secs ))
  while :; do
    left=$(( deadline - SECONDS )); [ "$left" -ge 1 ] || left=1
    if limited "$left" bd update "$id" --status open --assignee "" --notes "" --if-assignee "$seat" --actor "$seat" >/dev/null 2>&1; then
      rm -f "$owed" 2>/dev/null; rel released
    fi
    [ "$SECONDS" -lt $(( deadline - 1 )) ] || break
    sleep 1
  done
  owe; rel unknown
fi

# take
if [ -z "$id" ]; then
  new=$(limited "$call_secs" bd create "Session: $seat" --labels "$label" --type task --priority 4 \
    --description "The live session of $seat. Held (in progress, assigned to $seat) from its wake to its handoff, so a second start finds it and stops. Not work: nothing here is ever picked up, closed or reclaimed. wake.sh --force takes it over (see the wake skill)." \
    --silent --actor "$seat" 2>/dev/null) || unknown "bd could not create the session bead"
  id=$(printf '%s' "$new" | tail -n1)
  [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || unknown "bd did not return a bead id for the session bead"
  status=open
fi
held() { rm -f "$owed" 2>/dev/null; jq -nc --arg b "$id" '{state: "held", bead: $b}'; exit 0; }
refused() { [ -n "$token" ] || echo refused >>"$marker" 2>/dev/null; jq -nc --arg b "$id" --argjson h "$holder" '{state: "refused", bead: $b, holder: {label: $h.label, started: $h.started}}'; exit 0; }

# True only when the holder's ynh session is known and `ynh ps` (live sessions only) read fine and does not
# list it. Anything uncertain (no ynh, no id in the hold, ps failing, the holder being this very session)
# is "cannot tell", so the hold stays and --force remains the way past it.
holder_dead() {
  local hy ps
  hy=$(jq -r '.ynh // ""' <<<"$holder")
  [ -n "$hy" ] && [ "$hy" != "$ynhsid" ] || return 1
  command -v ynh >/dev/null 2>&1 || return 1
  ps=$(limited "$call_secs" ynh ps --json 2>/dev/null) || return 1
  jq -e '.sessions | type == "array"' >/dev/null 2>&1 <<<"$ps" || return 1
  ! jq -e --arg y "$hy" '.sessions | any(.session_id == $y)' >/dev/null 2>&1 <<<"$ps"
}

if [ "$status" = in_progress ]; then
  # This token's own earlier run said it could not release (see the header): the hold is its own.
  if [ "$force" = 0 ] && [ -n "$token" ] && [ "$(jq -r .token <<<"$holder")" = "$token" ] && [ "$(cat "$owed" 2>/dev/null)" = "$token" ]; then
    if limited "$call_secs" bd update "$id" --assignee "$seat" --notes "$mynotes" --if-assignee "$seat" --actor "$seat" >/dev/null 2>&1; then
      rm -f "$owed" 2>/dev/null
      jq -nc --arg b "$id" '{state: "held", bead: $b, resumed: true}'; exit 0
    fi
    unknown "bd would not let the hold be taken back"
  fi
  # A hold whose ynh session is gone (a run that ended or died with no handoff, a usage limit) is dead:
  # take it back, as a forced start would, with no one forcing it (assistants #440).
  recovered=0
  if [ "$force" = 0 ] && holder_dead; then recovered=1; else [ "$force" = 1 ] || refused; fi
  # A forced start: reassign the bead over the old hold and say which session it replaced.
  limited "$call_secs" bd update "$id" --assignee "$seat" --notes "$mynotes" --force --actor "$seat" >/dev/null 2>&1 || unknown "bd would not let the hold be taken over"
  old=$(jq -r '"\(.label)" + (if .started then ", started \(.started)" else "" end)' <<<"$holder")
  if [ "$recovered" = 1 ]; then
    limited "$call_secs" bd comments add "$id" "Dead hold taken back at $now: $mylabel took over from $old, whose ynh session $(jq -r .ynh <<<"$holder") is no longer live." --actor "$seat" >/dev/null 2>&1 || true
    jq -nc --arg b "$id" --argjson h "$holder" '{state: "held", bead: $b, recovered: {label: $h.label, started: $h.started}}'
    exit 0
  fi
  limited "$call_secs" bd comments add "$id" "Forced start at $now: $mylabel took over this hold from $old." --actor "$seat" >/dev/null 2>&1 || true
  jq -nc --arg b "$id" --argjson h "$holder" '{state: "forced", bead: $b, replaced: {label: $h.label, started: $h.started}}'
  exit 0
fi

# Free (open): take it in one step that fails if another session took it first.
if wl_retry "$call_secs" bd update "$id" --status in_progress --assignee "$seat" --notes "$mynotes" --if-status "$status" --actor "$seat" >/dev/null 2>&1; then
  held
fi
# It changed under us: read it again, and refuse if a session holds it now.
find_bead || unknown "bd could not be read (busy or failing)"
if [ "$(jq -r '.status // empty' <<<"$bead")" = in_progress ]; then
  holder=$(jq -c '(.notes // "") | (try fromjson catch {label: "an earlier session", started: null}) | {label: (.label // "an earlier session"), started: (.started // null), token: (.token // ""), ynh: (.ynh // "")}' <<<"$bead" 2>/dev/null)
  refused
fi
unknown "bd would not let the session bead be claimed"
