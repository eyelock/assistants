#!/usr/bin/env bash
# One live session per seat: a session bead per seat, labelled session:<command>, held by that seat from
# its wake until its handoff releases it (assistants #179; design ynw-zr1y, decisions 9 to 13).
#
#   session.sh take    --seat <command> [--dir <wheelhouse>] [--force]
#   session.sh release --seat <command> [--dir <wheelhouse>]
#   session.sh ended   --seat <command> [--dir <wheelhouse>]
#
# The hold is the bead's claim (status in_progress, assignee the seat), not bd's lease expiry: nothing here
# uses bd's --claim, so no lease lapses and nothing reclaims it. A crashed session therefore stays held
# until a start is forced, unless its ynh session is known to be gone (see "Dead holds" below). The bead's
# notes say who holds it: {token, label, started, n} and, when the holder's own ynh session is known, ynh.
#
# take prints one JSON object on stdout and exits 0 whatever the state:
#   {state: held, bead}                          the seat took the hold (a new bead is made on first use)
#   {state: held, bead, resumed: true}          only when a hold with this session's own token and an owed-release
#                                                note was taken back (see below); the wake shows **Hold taken back**.
#                                                Absent on an ordinary take, never false.
#   {state: marked|no-token}                     ended: this session's end was marked (no bd call)
#   {state: refused, bead, holder: {label, started}}   another session holds it: the wake must stop
#   {state: held, bead, recovered: {label, started}}  a dead hold (its ynh session is gone) was taken back, no --force
#   {state: held, bead, tookEnded: true, replaced: {label, started}}  an ended session's hold (its end marked it) was taken, no --force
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
# Dead holds (assistants #440): the hold's notes also carry the holder's own ynh session id, in `ynh`. A run
# that ends with no handoff (the session closed, a crash, a usage limit) never runs its session-end hook, or
# runs it with no token, so nothing releases the hold. A later take that finds a hold whose ynh session is
# absent from `ynh ps` (which lists live sessions only) takes it back by itself: state held, recovered
# {label, started}, and a comment on the session bead. If the holder cannot be told (no ynh, ynh ps failing,
# no ynh id in the hold, as for a hold taken before this) the hold is refused as before and --force remains.
# A session whose process is alive is always listed, so a live holder is never taken.
#
# Which id is recorded. The run's own session in `ynh ps`: the one whose vendor_pid or wrapper_pid is the nearest
# ancestor of this script. YNH_SESSION_ID is not read, because every run that ynh did not wire an id for (a delegate,
# a nested run, an OpenCode or Cursor seat, a manual-approval harness) inherits the id of an outer session that can
# end while the holder lives (ynh #1222: every run should get its own id; this does not wait for it). Every run ynh
# started has its own entry in `ynh ps`, a delegate included, so each records its own id and a delegate's hold dies
# with the delegate, not with its parent. A run with no listed ancestor (not started by ynh, ynh missing or failing)
# records no id, and its hold is "cannot tell". That needs one `ynh ps` (bounded by ps_secs, below) on every take,
# shared with the recovery's own liveness check.
#
# Two starts that find the same dead hold race, and only one may take it. The recovery is two writes, each
# guarded by the assignee (bd's --if-assignee, which writes nothing and exits 13 when the guard fails):
# first <seat> becomes <seat>.recovering (only one start can make that change at a time), then the winner
# writes its own notes and <seat>. A start that read the dead hold but writes after the other has finished
# passes that guard too, so after its first write it reads the notes again: if they are no longer the dead
# holder's, another start took the hold, and it puts <seat> back and is refused, naming that holder. A
# winner that dies between its two writes leaves the hold at <seat>.recovering, which is refused and needs
# --force.
#
# ended makes no bd call: it appends this session's token to .wheelhouse/sessions/<seat>.ended in the Wheelhouse
# (ignored by git: the folder holds its own .gitignore), and prints {state: marked|no-token}. wake.sh --end runs
# it first, before any bd call, so it is on disk even when the release then waits out bd's gate and gives up. A
# later take that finds the hold's token in that file takes the hold without --force, comments on the bead which
# session it replaced, and prints {state: held, bead, tookEnded: true, replaced: {label, started}}. The session
# that holds a hold again removes its own token from the file, so a session resumed after its end (same token)
# is never mistaken for an ended one. A vendor with no session token writes no marker and is refused as before,
# and a live holder, whose token is not in the file, is refused. The take is for a start of a different
# session: a start with the hold's own token and an ended mark but no owed release is refused, since a
# sibling run sharing that token may be live (the mark is then removed only by that token holding again). --force stays for when liveness cannot be told.
#
# Only a human, answering the refused seat's question, or the desk, after checking that the seat's
# named session (<wheelhouse>-<command>) is absent from ListAgents, may pass --force. A seat never forces
# on its own. A take's bd calls (7 on its longest path, plus the loser's wait-loop reads, whose number depends on the time left: see call_secs below) each get half of WAKE_BD_SECS (default 20, so
# 10), 60 seconds at most in all (the first-use path that finds another hold: read, create, re-find, take,
# re-find, then the stand-down's update and close), plus at most one `ynh ps` of ps_secs (5) when this run
# has ynh to ask, so 65 in all; the recovery path is the read, `ynh ps`, a guarded update, a re-read,
# a second guarded update and a comment (the forced path is the read, one update and a comment), kill grace not counted (WL_KILL_GRACE, 2, comes on top of a call that
# reaches its limit); a release shares WAKE_BD_SECS between its read and its update. The read of the session
# bead and the take are tried again when bd is busy (wl_retry), never on a stale guard (exit 13).
# Exit codes: 0 done (see state), 1 bad args, 2 not a Wheelhouse, 3 a tool it needs is missing.
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: session.sh take --seat <command> [--dir <wheelhouse repo>] [--force]
       session.sh release --seat <command> [--dir <wheelhouse repo>]
       session.sh ended   --seat <command> [--dir <wheelhouse repo>]

take claims the seat's session bead, or reports who holds it; release lets go of it.
ended marks this session's end (no bd call), so a start by a different session takes the hold without --force;
a start with the hold's own token is never an ended take (a sibling run sharing the token may be live).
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
case "$cmd" in take | release | ended) shift ;; --help | -h) usage; exit 0 ;; *) usage >&2; exit 1 ;; esac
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
# A take's path makes up to 7 bd calls (the loser's wait for a winner's notes adds find_bead reads on top, each started only while the time since the take began leaves room, so the time bound below is what holds, not a count): the read and the take, then the re-read after a lost race (3); or the
# read, the create, the take and the re-read on first use (4), then, when it has the hold, one more re-find
# (assistants #408, only while 2 x WAKE_BD_SECS is not yet spent) and, if that finds another hold, the
# stand-down's update back to open and close (7 in all; a surplus-bead close before the take, then a re-find
# after a lost take, is also within 7); or the read, the forced update and its comment (3).
# Each gets half of WAKE_BD_SECS, but the gate on the second re-find (elapsed + call_secs <= 2 x WAKE_BD_SECS)
# lets it start with at most 30 seconds spent, so the worst case is 3 x WAKE_BD_SECS, the 60 seconds the
# wake's worst case counts for the session bead. A release makes the read and an update loop that share
# WAKE_BD_SECS.
call_secs=$bd_secs
if [ "$cmd" = take ]; then call_secs=$(( bd_secs / 2 )); [ "$call_secs" -ge 1 ] || call_secs=1; fi
began=$SECONDS
label="session:$seat"

endeddir=".wheelhouse/sessions"
endedfile="$endeddir/$seat.ended"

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
# The ynh session this run lives in (its nearest ancestor listed by `ynh ps`: see own_ynh_session),
# kept in the hold so a later start can ask `ynh ps` whether the holder is still alive (assistants #440).
ynhsid=""
# bd's guard needs a value no start of this seat holds the hold under: see the recovery below.
recovering="$seat.recovering"
nonce="$$.$RANDOM.$SECONDS"
ps_secs=$call_secs; [ "$ps_secs" -le 5 ] || ps_secs=5
ps_json=""; ps_read=0
# `ynh ps --json`, read once (empty and failing when ynh is missing or ps fails).
ynh_ps() {
  [ "$ps_read" = 1 ] && { [ -n "$ps_json" ]; return; }
  ps_read=1
  command -v ynh >/dev/null 2>&1 || return 1
  ps_json=$(limited "$ps_secs" ynh ps --json 2>/dev/null) || { ps_json=""; return 1; }
  jq -e '.sessions | type == "array"' >/dev/null 2>&1 <<<"$ps_json" || { ps_json=""; return 1; }
}
# The id of the live ynh session this process runs in: the session `ynh ps` lists whose vendor_pid or wrapper_pid
# is the NEAREST ancestor of this script. The environment's YNH_SESSION_ID is not used: a delegate inherits its
# parent's, so it would name an outer session that can end while this run lives. The nearest listed ancestor is
# the run's own session, for every run ynh started (a delegate has its own entry in `ynh ps`). A run no listed
# process is an ancestor of (not started by ynh, ynh missing or failing) records nothing: cannot tell.
own_ynh_session() {
  local pid=$$ pids=""
  ynh_ps || return 0
  for _ in $(seq 1 40); do
    [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null || break
    pids="$pids $pid"
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
  done
  ynhsid=$(jq -r --arg p "$pids" '($p | split(" ") | map(select(. != "") | tonumber)) as $anc | .sessions as $s | first($anc[] as $a | $s[] | select((.vendor_pid // 0) == $a or (.wrapper_pid // 0) == $a) | .session_id) // empty' <<<"$ps_json" 2>/dev/null) || ynhsid=""
  return 0
}

# ended: no bd call, only a line in a local file (see the header).
if [ "$cmd" = ended ]; then
  [ -n "$token" ] || { jq -nc '{state: "no-token"}'; exit 0; }
  mkdir -p "$endeddir" 2>/dev/null || { jq -nc '{state: "unknown", why: "could not make the sessions folder"}'; exit 0; }
  [ -f "$endeddir/.gitignore" ] || printf '*\n' >"$endeddir/.gitignore" 2>/dev/null
  { [ -f "$endedfile" ] && tail -n 19 "$endedfile"; printf '%s\n' "$token"; } >"$endedfile.new" 2>/dev/null && mv "$endedfile.new" "$endedfile"
  jq -nc '{state: "marked"}'; exit 0
fi

# A release that fails records that this token owes the seat a release (see the header).
owed="${TMPDIR:-/tmp}/wheelhouse-session-release-owed.$(printf '%s' "$PWD" | shasum -a 256 2>/dev/null | cut -c1-8).$seat"
owe() { [ "$cmd" = release ] && [ -n "$token" ] && printf '%s\n' "$token" >"$owed" 2>/dev/null; return 0; }

unknown() { owe; jq -nc --arg why "$1" '{state: "unknown", why: $why}'; exit 0; }

# The seat's session bead: its id, status, assignee and notes, or nothing when it has none yet.
bead=""
beads="[]"
find_bead() {
  local out
  out=$(wl_retry "$call_secs" bd list --label "$label" --all --json 2>/dev/null) || return 1
  out=$(bd_data <<<"$out" 2>/dev/null) || return 1
  # A closed session bead is a surplus a lost race left behind (see "created" below): it is not the seat's bead.
  beads=$(jq -c '[.[]? | select(.status != "closed")] | sort_by([.created_at, .id])' <<<"$out" 2>/dev/null) || return 1
  bead=$(jq -c '.[0] // {}' <<<"$beads") || return 1
}
find_bead || unknown "bd could not be read (busy or failing)"
read_bead() {
  id=$(jq -r '.id // empty' <<<"$bead")
  status=$(jq -r '.status // empty' <<<"$bead")
  holder=$(jq -c '(.notes // "") | (try fromjson catch {label: "an earlier session", started: null}) | {label: (.label // "an earlier session"), started: (.started // null), token: (.token // ""), ynh: (.ynh // "")}' <<<"$bead" 2>/dev/null || echo '{"label":"an earlier session","started":null,"token":"","ynh":""}')
}
read_bead

mynotes=""
if [ "$cmd" = take ]; then
  own_ynh_session
  mynotes=$(jq -nc --arg t "$token" --arg l "$mylabel" --arg s "$now" --arg y "$ynhsid" --arg n "$nonce" '{token: $t, label: $l, started: $s, n: $n} + (if $y != "" then {ynh: $y} else {} end)')
fi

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
created=0
if [ -z "$id" ]; then
  created=1
  new=$(limited "$call_secs" bd create "Session: $seat" --labels "$label" --type task --priority 4 \
    --description "The live session of $seat. Held (in progress, assigned to $seat) from its wake to its handoff, so a second start finds it and stops. Not work: nothing here is ever picked up, closed or reclaimed. wake.sh --force takes it over (see the wake skill)." \
    --silent --actor "$seat" 2>/dev/null) || unknown "bd could not create the session bead"
  id=$(printf '%s' "$new" | tail -n1)
  [[ "$id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || unknown "bd did not return a bead id for the session bead"
  status=open
  # Wakes that all found no session bead each created one: every wake goes on with the oldest (ties by id),
  # so the take below is a single gate on a single bead, not one gate for each created bead.
  find_bead || unknown "bd could not be read (busy or failing)"
  # Not the oldest: another wake's bead is the seat's, and this one is a surplus. Close it (best effort; a
  # surplus left open is held by nobody) and go on with the oldest.
  if [ "$(jq -r '.id // empty' <<<"$bead")" != "$id" ]; then
    limited "$call_secs" bd close "$id" --reason "A surplus session bead: two wakes of $seat made one at once, and the other's is older. Closed by the wake that made this one." --actor "$seat" >/dev/null 2>&1 || true
    created=0
  fi
  read_bead
fi
# This session holds again: its token is no longer an ended one (a resumed session keeps its token).
unmark() {
  [ -n "$token" ] && [ -f "$endedfile" ] || return 0
  grep -vxF -- "$token" "$endedfile" >"$endedfile.new" 2>/dev/null
  mv "$endedfile.new" "$endedfile" 2>/dev/null || true
}
held() {
  rm -f "$owed" 2>/dev/null
  unmark
  jq -nc --arg b "$id" '{state: "held", bead: $b}'
  exit 0
}
refused() { [ -n "$token" ] || echo refused >>"$marker" 2>/dev/null; jq -nc --arg b "$id" --argjson h "$holder" '{state: "refused", bead: $b, holder: {label: $h.label, started: $h.started}}'; exit 0; }

# True only when the holder's ynh session is known and `ynh ps` (live sessions only) read fine and does not
# list it. Anything uncertain (no ynh, no id in the hold, ps failing, the holder being this very session)
# is "cannot tell", so the hold stays and --force remains the way past it.
holder_dead() {
  local hy
  hy=$(jq -r '.ynh // ""' <<<"$holder")
  [ -n "$hy" ] && [ "$hy" != "$ynhsid" ] || return 1
  ynh_ps || return 1
  ! jq -e --arg y "$hy" '.sessions | any(.session_id == $y)' >/dev/null 2>&1 <<<"$ps_json"
}

if [ "$status" = in_progress ]; then
  # This token's own earlier run said it could not release (see the header): the hold is its own.
  if [ "$force" = 0 ] && [ -n "$token" ] && [ "$(jq -r .token <<<"$holder")" = "$token" ] && [ "$(cat "$owed" 2>/dev/null)" = "$token" ]; then
    if limited "$call_secs" bd update "$id" --assignee "$seat" --notes "$mynotes" --if-assignee "$seat" --actor "$seat" >/dev/null 2>&1; then
      rm -f "$owed" 2>/dev/null; unmark
      jq -nc --arg b "$id" '{state: "held", bead: $b, resumed: true}'; exit 0
    fi
    unknown "bd would not let the hold be taken back"
  fi
  # A hold whose ynh session is gone (a run that ended or died with no handoff, a usage limit) is dead, and a
  # hold whose session marked itself ended (its end wrote its token before any bd call) is ended: take either
  # back, as a forced start would, with no one forcing it (assistants #440, #454). Both go through the same
  # two-write take below, so two starts at once cannot both hold the seat.
  recovered=0; tookended=0
  holdtoken=$(jq -r '.token // ""' <<<"$holder")
  if [ "$force" = 0 ] && [ -n "$holdtoken" ] && [ "$holdtoken" != "$token" ] && [ -f "$endedfile" ] && grep -qxF -- "$holdtoken" "$endedfile" 2>/dev/null; then
    tookended=1
  elif [ "$force" = 0 ] && holder_dead; then
    recovered=1
  else
    [ "$force" = 1 ] || refused
  fi
  if [ "$recovered" = 1 ] || [ "$tookended" = 1 ]; then
    # Two starts can read the same hold: the first write below succeeds for one of them only (exit 13
    # for the other, which writes nothing), so one start holds the seat and the other is refused.
    deadnotes=$(jq -r '.notes // ""' <<<"$bead")
    limited "$call_secs" bd update "$id" --assignee "$recovering" --if-assignee "$seat" --actor "$seat" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then
      [ "$rc" -eq 13 ] || unknown "bd would not let the hold be taken back"
      find_bead || unknown "bd could not be read (busy or failing)"
      [ "$(jq -r '.status // empty' <<<"$bead")" = in_progress ] || unknown "the hold changed while it was being taken back"
      # The winner is between its two writes: give it a moment to write its notes, so the refusal names it.
      # Each look is gated on elapsed time, as the stand-down's re-find is, so a slow bd cannot push the take
      # past its bound: a look is made only when it can finish inside twice WAKE_BD_SECS.
      for _ in $(seq 1 "$call_secs"); do
        [ "$(jq -r '.assignee // empty' <<<"$bead")" = "$recovering" ] || break
        [ $(( SECONDS - began + 1 + call_secs )) -le $(( bd_secs * 2 )) ] || break
        sleep 1
        find_bead || break
      done
      read_bead
      refused
    fi
    # Another start may have taken the hold between our read and our first write: then the notes are its.
    find_bead || unknown "bd could not be read (busy or failing)"
    if [ "$(jq -r '.notes // ""' <<<"$bead")" != "$deadnotes" ]; then
      limited "$call_secs" bd update "$id" --assignee "$seat" --if-assignee "$recovering" --actor "$seat" >/dev/null 2>&1
      read_bead
      refused
    fi
    limited "$call_secs" bd update "$id" --assignee "$seat" --notes "$mynotes" --if-assignee "$recovering" --actor "$seat" >/dev/null 2>&1 || unknown "bd would not let the hold be taken back"
    unmark
  else
    # A forced start: reassign the bead over the old hold and say which session it replaced.
    limited "$call_secs" bd update "$id" --assignee "$seat" --notes "$mynotes" --force --actor "$seat" >/dev/null 2>&1 || unknown "bd would not let the hold be taken over"
    unmark
  fi
  old=$(jq -r '"\(.label)" + (if .started then ", started \(.started)" else "" end)' <<<"$holder")
  if [ "$recovered" = 1 ]; then
    limited "$call_secs" bd comments add "$id" "Dead hold taken back at $now: $mylabel took over from $old, whose ynh session $(jq -r .ynh <<<"$holder") is no longer live." --actor "$seat" >/dev/null 2>&1 || true
    jq -nc --arg b "$id" --argjson h "$holder" '{state: "held", bead: $b, recovered: {label: $h.label, started: $h.started}}'
    exit 0
  fi
  if [ "$tookended" = 1 ]; then
    limited "$call_secs" bd comments add "$id" "Start at $now: $mylabel took this hold from $old, which had ended without releasing it (its end marked it ended)." --actor "$seat" >/dev/null 2>&1 || true
    jq -nc --arg b "$id" --argjson h "$holder" '{state: "held", bead: $b, tookEnded: true, replaced: {label: $h.label, started: $h.started}}'
    exit 0
  fi
  limited "$call_secs" bd comments add "$id" "Forced start at $now: $mylabel took over this hold from $old." --actor "$seat" >/dev/null 2>&1 || true
  jq -nc --arg b "$id" --argjson h "$holder" '{state: "forced", bead: $b, replaced: {label: $h.label, started: $h.started}}'
  exit 0
fi

# Free (open): take it in one step that fails if another session took it first.
if wl_retry "$call_secs" bd update "$id" --status in_progress --assignee "$seat" --notes "$mynotes" --if-status "$status" --actor "$seat" >/dev/null 2>&1; then
  if [ "$created" = 1 ] && [ $(( SECONDS - began + call_secs )) -le $(( bd_secs * 2 )) ] && find_bead; then
    # bd's created_at has one-second resolution, so two wakes that each created a bead in the same second
    # can each go on with a different one as the oldest and each take it. A wake that made its bead looks
    # again once it holds it: if another session bead of the seat is held too, it stands down (puts its own
    # bead back and closes it, a surplus) and is refused, naming that holder. When two wakes see each other
    # both stand down, which is the safe side: the next start makes a fresh bead.
    other=$(jq -c --arg me "$id" '[.[] | select(.id != $me and .status == "in_progress")] | .[0] // empty' <<<"$beads")
    if [ -n "$other" ]; then
      # The release and the close are best effort. If the update succeeds and the close fails, the bead is
      # left open, held by nobody, and found as open. If the update fails, the bead stays in progress with
      # this wake's notes and may sort first, so a later wake is refused naming a session that has gone: a
      # human or the desk forces it (--force).
      limited "$call_secs" bd update "$id" --status open --assignee "" --notes "" --if-assignee "$seat" --actor "$seat" >/dev/null 2>&1 &&
        limited "$call_secs" bd close "$id" --reason "A surplus session bead: two wakes of $seat made one at once, and another held its own. Closed by the wake that made this one." --actor "$seat" >/dev/null 2>&1
      id=$(jq -r '.id // empty' <<<"$other")
      bead=$other
      read_bead
      refused
    fi
  fi
  held
fi
# It changed under us: read it again, and refuse if a session holds it now.
find_bead || unknown "bd could not be read (busy or failing)"
if [ "$(jq -r '.status // empty' <<<"$bead")" = in_progress ]; then
  read_bead
  refused
fi
unknown "bd would not let the session bead be claimed"
