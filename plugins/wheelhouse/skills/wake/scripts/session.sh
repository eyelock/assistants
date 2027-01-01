#!/usr/bin/env bash
# One live session per seat: a hold held by that seat from its wake until its handoff releases it. The hold is
# a local file, .wheelhouse/sessions/<command>.json, holding {token, label, started, n, machine} and, when the
# holder's own ynh session is known, ynh (assistants #458; design ynw-jfndd.10, change C1, option B; the bead
# held it before, assistants #179). Taking and releasing it write nothing to bd, so a seat's start and end no
# longer wait behind bd's single gate.
#
#   session.sh take    --seat <command> [--dir <wheelhouse>] [--force]
#   session.sh release --seat <command> [--dir <wheelhouse>] [--stopped]
#   session.sh ended   --seat <command> [--dir <wheelhouse>]
#
# take prints one JSON object on stdout and exits 0 whatever the state:
#   {state: held, hold}                          the seat took the hold
#   {state: held, hold, resumed: true}           only when a hold with this session's own token and an owed-release
#                                                note was taken back (see below); the wake shows **Hold taken back**.
#                                                Absent on an ordinary take, never false.
#   {state: marked|no-token}                     ended: this session's end was marked
#   {state: refused, hold, holder: {label, started}}   another session holds it: the wake must stop
#   {state: held, hold, recovered: {label, started}}  a dead hold (its ynh session is gone) was taken back, no --force
#   {state: held, hold, tookEnded: true, replaced: {label, started}}  an ended session's hold (its end marked it) was taken, no --force
#   {state: forced, hold, replaced: {label, started}}  --force took it over and recorded which it replaced
#   {state: unknown, why}                        the hold could not be read or written; the wake carries on
# A held, recovered, tookEnded or forced take may also carry machineChanged: {from, to, bd: written|failed}
# (see "One machine").
# release prints {state: released|not-held|not-yours|unknown, hold}. A session releases only the hold it took:
# the token is a short hash of the vendor's session id (CLAUDE_CODE_SESSION_ID, which Claude Code sets), so a
# refused second session, whose session-end hook also runs release, leaves the live session's hold alone. A
# vendor that gives no session id (Codex, Copilot, OpenCode, Cursor today) has no token, so each refused take
# adds one line to a count for the seat (in TMPDIR) and each tokenless release spends one line and releases
# nothing; a release that finds the count empty releases the hold. So with the live session and N refused
# ones, the first N ends release nothing and only the last frees the hold, and no number of refused sessions
# can free a live one's hold. Chosen over releasing whatever the seat holds, and over one flag, which the
# second refused session's end would find spent. If the live session ends among the first N, the hold stays
# until forced (the safe side).
#
# The file and who takes it. The folder .wheelhouse/sessions writes its own .gitignore (*), so git never sees a
# hold. A hold is taken atomically: the new hold is written to a temp file in the same folder and linked to
# <command>.json with ln, which fails when the file exists, so of two starts at once one holds and the other is
# refused, naming it. A dead, ended or forced hold is taken by first moving the old file aside (a rename, which
# only one start can win), checking it is still the hold that was judged, and then linking the new one.
#
# --stopped (release only) is for a waker whose seat stopped on a vendor usage limit (usage-limit.sh), so it
# releases another run's hold and is stricter: the hold must carry this session's own token (a native subagent
# shares its waker's), or its ynh session must be gone from `ynh ps`. A hold with no token, or held by a live
# session with another token, is left (not-yours). So is a hold that replaced the judged one while `ynh ps` ran.
#
# A release that cannot delete the file is owed: it leaves a note in TMPDIR that this token owes the seat a
# release. Seats the desk runs as subagents all share the desk's session id, so they share its token, and a
# later start of the same seat by the same session that finds a hold with its own token AND that note takes the
# hold back (state held, resumed true) instead of being refused by its own earlier run. Without the note a
# hold with the same token is still refused: another subagent of that seat may be live.
#
# Dead holds (assistants #440): the hold also carries the holder's own ynh session id, in `ynh`. A run that
# ends with no handoff (the session closed, a crash, a usage limit) never runs its session-end hook, or runs it
# with no token, so nothing releases the hold. A later take that finds a hold whose ynh session is absent from
# `ynh ps` (which lists live sessions only) takes it back by itself: state held, recovered {label, started}. If
# the holder cannot be told (no ynh, ynh ps failing, no ynh id in the hold) the hold is refused and --force
# remains. A session whose process is alive is always listed, so a live holder is never taken.
#
# Which id is recorded. The run's own session in `ynh ps`: the one whose vendor_pid or wrapper_pid is the nearest
# ancestor of this script. YNH_SESSION_ID is not read, because every run that ynh did not wire an id for (a
# delegate, a nested run, an OpenCode or Cursor seat, a manual-approval harness) inherits the id of an outer
# session that can end while the holder lives (ynh #1222). A run with no listed ancestor records no id, and its
# hold is "cannot tell". That needs one `ynh ps` (bounded by ps_secs, below) on every take.
#
# ended makes no bd call: it appends this session's token to .wheelhouse/sessions/<seat>.ended and prints
# {state: marked|no-token}. wake.sh --end runs it first, so it is on disk even when the release then fails. A
# later take that finds the hold's token in that file takes the hold without --force and prints {state: held,
# hold, tookEnded: true, replaced}. A session that holds again removes its own token from the file, so a
# session resumed after its end (same token) is never mistaken for an ended one. A vendor with no session token
# writes no marker and is refused as before, and a live holder, whose token is not in the file, is refused. The
# take is for a start of a different session: a start with the hold's own token and an ended mark but no owed
# release is refused, since a sibling run sharing that token may be live. With the hold in a file the mark
# matters only when a release failed: a release that succeeds leaves no file to take.
#
# One machine (option B, decided 2026-12-15). The file guards one machine. So a start on a machine other than
# the one of this seat's last start here (the name is `hostname -s`, or WAKE_MACHINE; the last is kept in
# <seat>.machine in the same folder) makes exactly one bd write, so a second machine can see it: a comment on
# the seat's long-lived session:<seat> bead, or that bead's creation when the seat has none. A start on the same
# machine makes no bd call at all. The machine is noted whether or not the write succeeded, so a bd that is failing is not
# asked again at every start; the result says bd: written|failed.
#
# --force appends one line to .wheelhouse/sessions/forced.log and, with ynm, writes a report note to the desk
# (the desk's namespace, wheelhouse/<wheelhouse>/seat/<desk>, tag report), so a takeover stays on the record. Only a human, answering the refused
# seat's question, or the desk, after checking that the seat's named session (<wheelhouse>-<command>) is absent
# from ListAgents, may pass --force. A seat never forces on its own.
#
# The only bd calls are the machine-change write's, each bounded by half of WAKE_BD_SECS (default 20, so 10),
# so at most 20 seconds for the read and the write, plus at most one `ynh ps` of ps_secs (5) when this run has
# ynh to ask; kill grace is not counted (WL_KILL_GRACE, 2, comes on top of a call that reaches its limit).
# Exit codes: 0 done (see state), 1 bad args, 2 not a Wheelhouse, 3 a tool it needs is missing.
# shellcheck disable=SC2016 # the filters passed to done_with are jq programs
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: session.sh take --seat <command> [--dir <wheelhouse repo>] [--force]
       session.sh release --seat <command> [--dir <wheelhouse repo>] [--stopped]
       session.sh ended   --seat <command> [--dir <wheelhouse repo>]

take takes the seat's hold (a file in .wheelhouse/sessions), or reports who holds it; release lets go of it.
ended marks this session's end, so a start by a different session takes the hold without --force;
a start with the hold's own token is never an ended take (a sibling run sharing the token may be live).
--stopped (release only) releases the hold of a seat that stopped on a usage limit: only one this session
took, or one whose ynh session is gone.
--force (take only) takes over a hold: for a human, or the desk after checking, never the seat itself.
USAGE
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
stopped=0
while [ $# -gt 0 ]; do
  case "$1" in
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --force) force=1; shift ;;
    --stopped) stopped=1; shift ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
[ -n "$seat" ] || { echo "no seat: pass --seat <command>" >&2; usage >&2; exit 1; }
[ "$force" = 0 ] || [ "$cmd" = take ] || { echo "--force is for take" >&2; exit 1; }
[ "$stopped" = 0 ] || [ "$cmd" = release ] || { echo "--stopped is for release" >&2; exit 1; }
wl_valid_command "$seat" || { echo "not a seat command: $seat" >&2; exit 1; }
need jq
[ -f "$dir/$WL_ROSTER_REL" ] || { echo "not a Wheelhouse (no $dir/$WL_ROSTER_REL)" >&2; exit 2; }
cd "$dir" || exit 2

bd_secs="${WAKE_BD_SECS:-20}"
call_secs=$(( bd_secs / 2 )); [ "$call_secs" -ge 1 ] || call_secs=1
label="session:$seat"

sessdir=".wheelhouse/sessions"
holdfile="$sessdir/$seat.json"
endedfile="$sessdir/$seat.ended"
machinefile="$sessdir/$seat.machine"
forcedlog="$sessdir/forced.log"

# This session: a token (a hash of the vendor's session id, never the id itself, or WAKE_SESSION_TOKEN),
# a label to show a human (no host name or user), and the time it started.
token="${WAKE_SESSION_TOKEN:-}"
if [ -z "$token" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  token=$(printf '%s' "$CLAUDE_CODE_SESSION_ID" | shasum -a 256 2>/dev/null | cut -c1-8)
fi
# With no token, each refused take adds a line to this count, and each release spends one line.
marker="${TMPDIR:-/tmp}/wheelhouse-session-refused.$(printf '%s' "$PWD" | shasum -a 256 2>/dev/null | cut -c1-8).$seat"
mylabel="${WAKE_SESSION_LABEL:-${seat} session ${token:-(pid $PPID)}}"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
ynhsid=""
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
# is the NEAREST ancestor of this script (see the header). A run no listed process is an ancestor of records nothing.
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

# The sessions folder, with the .gitignore that keeps every file in it out of git.
ensure_dir() {
  mkdir -p "$sessdir" 2>/dev/null || return 1
  [ -f "$sessdir/.gitignore" ] || printf '*\n' >"$sessdir/.gitignore" 2>/dev/null
  return 0
}

# ended: no bd call, only a line in a local file (see the header).
if [ "$cmd" = ended ]; then
  [ -n "$token" ] || { jq -nc '{state: "no-token"}'; exit 0; }
  ensure_dir || { jq -nc '{state: "unknown", why: "could not make the sessions folder"}'; exit 0; }
  { [ -f "$endedfile" ] && tail -n 19 "$endedfile"; printf '%s\n' "$token"; } >"$endedfile.new" 2>/dev/null && mv "$endedfile.new" "$endedfile"
  jq -nc '{state: "marked"}'; exit 0
fi

# A release that fails records that this token owes the seat a release (see the header).
owed="${TMPDIR:-/tmp}/wheelhouse-session-release-owed.$(printf '%s' "$PWD" | shasum -a 256 2>/dev/null | cut -c1-8).$seat"
owe() { [ "$cmd" = release ] && [ -n "$token" ] && printf '%s\n' "$token" >"$owed" 2>/dev/null; return 0; }
unknown() { owe; jq -nc --arg why "$1" '{state: "unknown", why: $why}'; exit 0; }

# The hold as the file has it: its raw text, and the holder's fields (an unreadable file is "an earlier session").
read_hold() {
  holdraw=""; present=0
  [ -f "$holdfile" ] || { holder='{"label":"an earlier session","started":null,"token":"","ynh":""}'; return 0; }
  present=1
  holdraw=$(cat "$holdfile" 2>/dev/null)
  holder=$(jq -c '{label: (.label // "an earlier session"), started: (.started // null), token: (.token // ""), ynh: (.ynh // "")}' <<<"$holdraw" 2>/dev/null || true)
  [ -n "$holder" ] || holder='{"label":"an earlier session","started":null,"token":"","ynh":""}'
}
read_hold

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

if [ "$cmd" = release ]; then
  rel() { jq -nc --arg s "$1" --arg h "$holdfile" '{state: $s, hold: $h}'; exit 0; }
  if [ "$stopped" = 0 ] && [ -z "$token" ] && [ -s "$marker" ]; then
    rest=$(tail -n +2 "$marker"); if [ -n "$rest" ]; then printf '%s\n' "$rest" >"$marker"; else rm -f "$marker"; fi
    rel not-yours
  fi
  [ "$present" = 1 ] || rel not-held
  holdtoken=$(jq -r .token <<<"$holder")
  # A session that has a token lets go only of the hold it took; a hold with no token is anyone's.
  if [ "$stopped" = 1 ]; then
    if [ -z "$token" ] || [ "$token" != "$holdtoken" ]; then holder_dead || rel not-yours; fi
  elif [ -n "$token" ] && [ -n "$holdtoken" ] && [ "$token" != "$holdtoken" ]; then rel not-yours; fi
  if [ "$stopped" = 1 ]; then
    # holder_dead can wait on `ynh ps`, and a start may take the hold meanwhile: delete only the hold that was
    # judged, as take does (move it aside, check it, put a different one back).
    [ -f "$holdfile" ] || rel not-held
    [ "$(cat "$holdfile" 2>/dev/null)" = "$holdraw" ] || rel not-yours
    aside="$sessdir/$seat.taken.$nonce"
    if ! mv "$holdfile" "$aside" 2>/dev/null; then
      [ -f "$holdfile" ] || rel not-held
      owe; rel unknown
    fi
    if [ "$(cat "$aside" 2>/dev/null)" != "$holdraw" ]; then
      ln "$aside" "$holdfile" 2>/dev/null
      rm -f "$aside" 2>/dev/null
      rel not-yours
    fi
    rm -f "$aside" "$owed" 2>/dev/null
    rel released
  fi
  if rm -f "$holdfile" 2>/dev/null && [ ! -e "$holdfile" ]; then
    rm -f "$owed" 2>/dev/null; rel released
  fi
  owe; rel unknown
fi

# take
ensure_dir || unknown "the sessions folder (.wheelhouse/sessions) could not be made"
own_ynh_session
machine="${WAKE_MACHINE:-$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo unknown)}"
mynotes=$(jq -nc --arg t "$token" --arg l "$mylabel" --arg s "$now" --arg y "$ynhsid" --arg n "$nonce" --arg m "$machine" '{token: $t, label: $l, started: $s, n: $n, machine: $m} + (if $y != "" then {ynh: $y} else {} end)')

# This session holds again: its token is no longer an ended one (a resumed session keeps its token).
unmark() {
  [ -n "$token" ] && [ -f "$endedfile" ] || return 0
  grep -vxF -- "$token" "$endedfile" >"$endedfile.new" 2>/dev/null
  mv "$endedfile.new" "$endedfile" 2>/dev/null || true
}
# Link a new hold into place: fails when a hold exists, so of two starts at once only one gets it.
link_new() {
  local tmp rc
  tmp=$(mktemp "$sessdir/.new.XXXXXX" 2>/dev/null) || return 2
  printf '%s\n' "$mynotes" >"$tmp" 2>/dev/null && ln "$tmp" "$holdfile" 2>/dev/null
  rc=$?
  rm -f "$tmp" 2>/dev/null
  return "$rc"
}
refused() { [ -n "$token" ] || echo refused >>"$marker" 2>/dev/null; jq -nc --arg h "$holdfile" --argjson o "$holder" '{state: "refused", hold: $h, holder: {label: $o.label, started: $o.started}}'; exit 0; }
refuse_current() { read_hold; refused; }

# The one bd write of a start on a different machine (see the header). Sets machinejson to {from, to, bd}, or "".
machinejson=""
note_machine() {
  local last="" out id="" listed=0 wrote=0 text
  [ -f "$machinefile" ] && last=$(cat "$machinefile" 2>/dev/null)
  [ "$last" != "$machine" ] || return 0
  if command -v bd >/dev/null 2>&1; then
    if out=$(limited "$call_secs" bd list --label "$label" --all --json 2>/dev/null) && out=$(bd_data <<<"$out" 2>/dev/null); then
      listed=1
      id=$(jq -r '[.[]? | select(.status != "closed")] | sort_by([.created_at, .id]) | .[0].id // empty' <<<"$out" 2>/dev/null)
    fi
    if [ "$listed" = 1 ] && [ -n "$id" ]; then
      text="Start at $now on $machine: $mylabel holds the seat there."
      [ -z "$last" ] || text="$text The last start recorded on that machine was on $last."
      limited "$call_secs" bd comments add "$id" "$text" --actor "$seat" >/dev/null 2>&1 && wrote=1
    elif [ "$listed" = 1 ]; then
      limited "$call_secs" bd create "Session: $seat" --labels "$label" --type task --priority 4 \
        --description "The long-lived session marker of seat $seat. Its hold is a local file (.wheelhouse/sessions/$seat.json), so this bead is written only when a start comes from a machine other than that of the last start: at $now on $machine by $mylabel. Not work: nothing here is ever picked up, claimed or closed as work." \
        --silent --actor "$seat" >/dev/null 2>&1 && wrote=1
    fi
  fi
  # Noted either way: a bd that is failing is not asked again at every start of this machine.
  printf '%s\n' "$machine" >"$machinefile" 2>/dev/null
  if [ "$wrote" = 1 ]; then
    machinejson=$(jq -nc --arg f "$last" --arg t "$machine" '{from: (if $f == "" then null else $f end), to: $t, bd: "written"}')
  else
    machinejson=$(jq -nc --arg f "$last" --arg t "$machine" '{from: (if $f == "" then null else $f end), to: $t, bd: "failed"}')
  fi
}

# Print the take's result with the machine note, and stop.
done_with() { # done_with <jq filter over {state,hold,...}> (args as $x)
  note_machine
  unmark
  rm -f "$owed" 2>/dev/null
  jq -nc --arg h "$holdfile" --argjson m "${machinejson:-null}" --argjson o "$holder" "$1" | jq -c 'if .machineChanged == null then del(.machineChanged) else . end'
  exit 0
}

if [ "$present" = 0 ]; then
  if link_new; then done_with '{state: "held", hold: $h, machineChanged: $m}'; fi
  # Another start linked its hold first.
  [ -f "$holdfile" ] || unknown "the hold could not be written"
  refuse_current
fi

# A hold exists.
# This token's own earlier run said it could not release (see the header): the hold is its own.
if [ "$force" = 0 ] && [ -n "$token" ] && [ "$(jq -r .token <<<"$holder")" = "$token" ] && [ "$(cat "$owed" 2>/dev/null)" = "$token" ]; then
  tmp=$(mktemp "$sessdir/.new.XXXXXX" 2>/dev/null) || unknown "the hold could not be taken back"
  if printf '%s\n' "$mynotes" >"$tmp" 2>/dev/null && mv "$tmp" "$holdfile" 2>/dev/null; then
    done_with '{state: "held", hold: $h, resumed: true, machineChanged: $m}'
  fi
  rm -f "$tmp" 2>/dev/null
  unknown "the hold could not be taken back"
fi
# A hold whose ynh session is gone (a run that ended or died with no handoff, a usage limit) is dead, and a
# hold whose session marked itself ended is ended: take either back, as a forced start would, with no one
# forcing it (assistants #440, #454).
recovered=0; tookended=0
holdtoken=$(jq -r '.token // ""' <<<"$holder")
if [ "$force" = 0 ] && [ -n "$holdtoken" ] && [ "$holdtoken" != "$token" ] && [ -f "$endedfile" ] && grep -qxF -- "$holdtoken" "$endedfile" 2>/dev/null; then
  tookended=1
elif [ "$force" = 0 ] && holder_dead; then
  recovered=1
else
  [ "$force" = 1 ] || refused
fi
# Move the old hold aside: a rename, which only one of several starts can win. Then check it is still the hold
# that was judged, and link the new one. A start that loses either step is refused, naming the hold in place.
aside="$sessdir/$seat.taken.$nonce"
if ! mv "$holdfile" "$aside" 2>/dev/null; then
  # The start that won the rename has not yet linked its hold: give it a moment before calling the hold changed.
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [ -f "$holdfile" ] && break
    sleep 0.1
  done
  [ -f "$holdfile" ] || unknown "the hold changed while it was being taken"
  refuse_current
fi
if [ "$(cat "$aside" 2>/dev/null)" != "$holdraw" ]; then
  # Another start replaced the hold between the read and the move: put it back and refuse, naming it.
  ln "$aside" "$holdfile" 2>/dev/null
  holdraw=$(cat "$aside" 2>/dev/null)
  rm -f "$aside" 2>/dev/null
  refuse_current
fi
rm -f "$aside" 2>/dev/null
if ! link_new; then
  [ -f "$holdfile" ] || unknown "the hold could not be written"
  refuse_current
fi
old=$(jq -r '"\(.label)" + (if .started then ", started \(.started)" else "" end)' <<<"$holder")
if [ "$recovered" = 1 ]; then
  done_with '{state: "held", hold: $h, recovered: {label: $o.label, started: $o.started}, machineChanged: $m}'
fi
if [ "$tookended" = 1 ]; then
  done_with '{state: "held", hold: $h, tookEnded: true, replaced: {label: $o.label, started: $o.started}, machineChanged: $m}'
fi
# Forced: one line in forced.log, and a report note to the desk when ynm can take it. Best effort: the take stands.
printf '%s\t%s\tforced by %s\ttook over from %s\n' "$now" "$seat" "$mylabel" "$old" >>"$forcedlog" 2>/dev/null
desk=$(jq -r '(([.seats[]? | select(.group == "desk")][0]) // ([.seats[]? | select(.harness == ".")][0])).command // empty' "$WL_ROSTER_REL" 2>/dev/null)
wname=$(wl_wheelhouse . 2>/dev/null) || wname=""
if [ -n "$desk" ] && [ -n "$wname" ] && command -v ynm >/dev/null 2>&1; then
  limited "${WL_YNM_SECS:-10}" ynm remember --type episodic --level distributed --namespace "$(wl_namespace "$wname" seat "$desk")" --subject "session:$seat" --tags report \
    --data "$(jq -nc --arg by "$seat" '{kind: "report", by: $by}')" --json \
    --content "Forced start at $now: $mylabel took the hold of seat $seat from $old. The line is in .wheelhouse/sessions/forced.log." >/dev/null 2>&1 || true
fi
done_with '{state: "forced", hold: $h, replaced: {label: $o.label, started: $o.started}, machineChanged: $m}'
