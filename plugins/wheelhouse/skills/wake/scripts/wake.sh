#!/usr/bin/env bash
# Wakes a Wheelhouse seat with purpose, not amnesia: who it is (its own
# identity, pinned in its ynm namespace), what it is for (its charter's
# mandate), where it left off (its handoff notes), what it has been thanked for
# (its Kudos), its record (what it closed lately), its latest close notes (the
# two lines it wrote on closing a bead) and what is waiting for it. With wheelhouse.json's "wake": "brief"
# (or a seat's "seat_wake") and ynm memory, it prints work only: ynm's session-start hook prints the memory.
#
# Memory is read and synced through memory.sh (in the work-graph skill, beside
# the wake skill, where ynh installed it), which follows
# wheelhouse.json's "memory" key: ynm (the default) or Beads.
#
# First it syncs, through sync.sh (beside this script): memory with a git remote and the work
# graph with a Dolt remote (not in a worker's wake: see --sync) (with Beads, one bd sync for both), each skipped without a remote, given
# up after WAKE_SYNC_SECS (default 45), never stopping the wake; one that fails is named in the
# block. --no-sync skips both. Then it gathers what the seat should know as JSON, and, with
# --format text, limit-wake.jq shortens that JSON and render-wake.jq (both beside this script) lays it out
# as the Markdown block. It
# changes nothing else. All four scripts travel together, in the wake skill's scripts/ folder, with
# wheelhouse-lib.sh from the work-graph skill.
#
# Every bd, memory.sh, inbox.sh and gh call is bounded, so a wake never hangs when other seats
# hold bd's lock. The bounds are per call; there is no total, because the number of calls changes
# with the path (a gh pr view runs once per in-progress bead with a PR, and the inbox can run
# twice). Every bd call also waits its turn in a per-Wheelhouse queue first (wl_retry, in the
# work-graph skill's wheelhouse-lib.sh): up to WL_QUEUE_SECS (default 60) per call, outside the
# call's own limit and not counted in it, because bd lets one process in at a time and seats
# starting together wait on one another. A call that waits its turn and then succeeds has not
# given up, so a busy Wheelhouse can cost a queue wait per call, not one wait for the wake; a
# call whose wait runs out goes without the queue. The bounds:
#   - ynm sync: WAKE_SYNC_SECS (default 45); bd sync, and the Dolt-remote check that comes before
#     it: WAKE_SYNC_SECS each, and each of those two first waits its turn (up to 60);
#   - the three bd reads (the seat's closed beads, its in-progress beads; what is ready, for the seat and for
#     everyone, split in the script): WAKE_BD_SECS
#     (default 20) each after its turn (up to 60), and the first one that gives up at its limit
#     ends the rest (a busy bd costs that one limit, not two), and none at all when the remote
#     check already found it busy. A read that fails fast (bd busy with another seat's write) is
#     tried again, up to 3 times inside its WAKE_BD_SECS (wl_retry), before it counts as failed;
#   - the session hold: a local file (session.sh), so no bd call on a start from the machine of the seat's
#     last start; a start from another machine makes one read and one write, each half of WAKE_BD_SECS (10),
#     and at most one `ynh ps` of 5: 25 seconds in all;
#   - the memory.sh recalls (the seat's own, one for each kind, run side by side, then the shared
#     facts) and each gh pr view: WAKE_YNM_SECS (default 10) each;
#   - the desk's inbox.sh show: WAKE_INBOX_SECS (default 30), twice when the first run fails for
#     a reason other than the bound, to read its error;
#   - the desk's ask.sh show --all: WAKE_ASK_SECS (default WL_ASK_SECS, 90, enough for the turns
#     of its reads: one for the list and one for each ask), twice when the first run fails for
#     a reason other than the bound (ask.sh bounds its own bd calls too).
# The worst case, with every turn waited out: the queue waits of the whole wake add up to at most
# WAKE_QUEUE_BUDGET_SECS (default 45, WL_QUEUE_UNTIL for the calls), and each call's own limit comes on
# top: the remote check (45), bd sync (45), the session hold (25) and the three reads (3 x 20), 175
# seconds of bd, plus the recalls (20: the seat's own run side by side) and the ynm sync (45), and for the desk the inbox (30, or 60)
# and the asks (90, or 180), and the standing orders (12): 537 seconds of limits for the desk. A call that reaches its limit is given
# WL_KILL_GRACE (2) more before SIGKILL; at most 12 can (the remote check, bd sync, the 3 session calls (two of bd, one `ynh ps`),
# the first read to give up, the 2 rounds of recalls, the ynm sync, the inbox, the asks and the orders), 24 seconds: 561
# seconds for the desk with the grace counted, under the 600 the session-start hook is given
# (Claude Code's default; a hook killed at its timeout has its output discarded, so the block would
# vanish). A call that finds the budget spent goes without the queue, as one whose own wait ran out does.
# That is the ceiling, not the usual wait: the lock is passed on from one call to the next, so a call
# waits for the holders ahead of it, about a second each (measured at 14 seats started together: the
# longest turn was 25 seconds), and a wake with no other seat starting costs no turn at all. The
# session-end sync (sync.sh --end) does not queue: its budget is a hard deadline.
# When bd is busy the block says plainly that the work graph couldn't be read (bd busy), and what
# to run by hand, instead of hanging or passing off nothing as "nothing waiting".
#
# The desk (the seat in the desk group) also wakes to the humans' inbox, first:
# what the seats have asked of the human at the desk and of the default human,
# and the notes left for them, from inbox.sh show (in the work-graph skill, beside
# the wake skill). Other seats' wakes have no inbox.
# It also wakes to every open ask, with its kind, asker, answering seat and age, from
# ask.sh show --all (in the work-graph skill, beside the wake skill), so a request left unanswered is seen, and the reports seats left
# the desk (ynm memories of kind report, in the same JSON as reports); a seat's own asks already show
# under "Waiting for you".
#
# A seat's session-start hook runs it with --format text, and the seat starts
# with the block it prints. Run it from the Wheelhouse repository's root, or
# pass --dir <wheelhouse repo> from anywhere. The seat is --seat <name> or the
# name given bare, as in wake.sh gahan.
#
# Its session-end hook runs it with --end, which hands over to sync.sh --end: it syncs what the
# session wrote and prints {seat, push {memory, work: pushed|skipped|failed|timeout}} and, when a
# sync did not push, errors {memory, work}; see sync.sh for its budget. It first releases the seat's
# session hold (session.sh), and the JSON gains session: released|not-held|not-yours|unknown|headless|none. With --no-sync it syncs
# neither and reports both as skipped.
#
# --set small|medium|large prints, as JSON, what the seat would receive at a wake of that size, and is
# read-only: it takes no hold (as a headless run), syncs nothing and changes no memory or bead (nor takes the
# bd queue's lock).
# {seat, size, backend, wake, memories [{id, source: wake|ynm, reason, kind, tag}], ynm, work, block, blockCut}.
# block is the text the session-start hook would print, built by the same code; memories from "wake" are
# those the block shows (after limit-wake.jq), by section. ynm is null for a seat whose harness has no
# `ynm hook session-start`; otherwise {namespaces, markdown, leftOut, truncated, tokens} (or {error}) from
# `ynm context --memory <size>` with the hook's --namespace flags (or its YNM_CONTEXT_NAMESPACES), which ynm says is the hook's block,
# recording nothing. work is the work fields of the JSON below. Only ynm's block varies with the size.
#
# Output: JSON on stdout by default, {seat, group, backend, wake (full or brief; brief: identity, handoff, facts,
# kudos and closeNotes are empty), firstWake, identity, mandate,
# handoff, handoffId, facts (the Wheelhouse's shared facts, at most 10), legacyShared (the old shared name when any of those facts is still under it), namespace, nameError, legacyNotes, totals {facts, closeNotes, handoffs, kudos, closed, ownCapped} (how many there are of each), kudos, closeNotes [{bead, note}], record, inProgress, assigned,
# retro (the seat's own beads labelled retro, in progress and ready, kept apart from the two before it),
# unassignedReady (titles, most urgent first, retro beads skipped), workRead (false when bd was too slow to read), memoryRead (false when the seat's own memory could not be read; firstWake is then false too), sync {memory, work: synced|skipped|failed}, session {state: held|forced|unknown|unchecked, hold, ...; held may carry resumed, recovered or tookEnded; see session.sh}, scratchHome (the seat's scratch folder, <worktrees.json scratch_root>/<seat>; null without a scratch_root), inbox (the desk's
# only: inbox.sh show's JSON, with errors when bd or ynm failed, or {error};
# null for other seats), asks (the desk's only: ask.sh show --all's JSON, with errors when a bd
# read failed, or {error}; null for other seats), standingOrders (the desk's and the releaser's: orders.sh's {orders, problems, error}; null for other seats), retroDue (the desk's only: [{id, title, dueSince, waitingDays}], each open "Go-ahead for retro cycle" bead from the first Tuesday after it was filed, WAKE_TODAY=YYYY-MM-DD overriding today; null for other seats), wakeFirst (the desk's only: the roster's ci-watcher and releaser seats as [{name, command, role, for}],
# [] when it has neither; null for other seats)}, or a Markdown
# block with --format text; with --end, the push above. Diagnostics on stderr.
# Exit codes: 0 printed, 1 bad args or no seat named, 2 not a Wheelhouse,
# 3 a tool it needs (jq, ynm, bd) is missing, 4 another session of the seat is live (the block
# says whose, and nothing else is read or written; --force takes the hold over).
# shellcheck disable=SC2154  # fetch() assigns closedbeads, wipbeads and allready by name (printf -v)
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: wake.sh [--seat <name>] [--dir <wheelhouse repo>] [--format json|text]
               [--no-sync] [--sync] [--force]
       wake.sh <name> [--dir <wheelhouse repo>] [--format json|text]
               [--no-sync] [--sync] [--force]
       wake.sh --set small|medium|large [--seat <name> | <name>] [--dir <wheelhouse repo>]
       wake.sh --end [--seat <name> | <name>] [--dir <wheelhouse repo>]
               [--no-sync]

Syncs memory and work, then prints what a seat should know as it wakes.
The seat is --seat <name>, or the seat's name given bare; it defaults to
$BEADS_ACTOR, and without any of them the script stops and lists the roster's
seats. Run it as bash <wheelhouse>/scripts/wake.sh, and pass --dir <wheelhouse>
when the current directory is not the Wheelhouse's root. --dir defaults to the
current directory; --format to json. --no-sync skips the sync. A worker's wake leaves the work
graph's sync (bd sync) out, as the patrol pushes it; --sync puts it back. --end, for the
session-end hook, only syncs memory and work (memory only when wheelhouse.json sets
patrol_pushes_work, as the patrol pushes the work graph), and prints the result as JSON;
--end --no-sync syncs neither and reports both as skipped.

--set prints as JSON what the seat would receive at a wake of that size, with each memory's id and
reason. It only reads: no hold, no sync, no memory or bead changed.

A seat holds one live session: the wake takes the seat's hold (a file in .wheelhouse/sessions) and stops (exit 4) when another
session holds it, naming the holder. --end lets go of it, and marks the session ended first, so a start by a different session takes the
hold without --force if the release failed (the same session's start is still refused; a vendor with no session token writes no mark). --force takes a hold over: only for a human
answering the refused seat's question, or the desk after checking the seat's session is not live; a seat
never forces on its own. A headless delegate run (ynh sets YNH_DELEGATION_RECORD, or set
WAKE_HEADLESS=1) neither takes the hold nor is refused by it, and its --end releases nothing.
EOF
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# A headless delegate run (ynh's launch mode delegate) holds no seat: several of one seat run at once
# (the desk's parallel reviews, the dispatcher's parallel workers). ynh marks one with YNH_DELEGATION_RECORD.
headless=0
{ [ -n "${YNH_DELEGATION_RECORD:-}" ] || [ "${WAKE_HEADLESS:-}" = 1 ]; } && headless=1
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
# One budget for every turn this wake waits in the bd queue (see the worst case above); each call's own
# WL_QUEUE_SECS still applies. The calls run in subshells, so the end is a clock time, not a counter.
case "${WAKE_QUEUE_BUDGET_SECS:-45}" in
  '' | *[!0-9]*) ;;
  *) [ -n "${WL_QUEUE_UNTIL:-}" ] || export WL_QUEUE_UNTIL=$(( $(date +%s) + ${WAKE_QUEUE_BUDGET_SECS:-45} )) ;;
esac
seat="${BEADS_ACTOR:-}"
positional=""
seat_flag=0
dir="."
format="json"
nosync=""
end=0
force=0
forcesync=0
setsize=""
formatflag=0
while [ $# -gt 0 ]; do
  case "$1" in
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; seat_flag=1; shift 2 ;;
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --format) [ $# -ge 2 ] || { usage >&2; exit 1; }; format="$2"; formatflag=1; shift 2 ;;
    --set) [ $# -ge 2 ] || { usage >&2; exit 1; }; setsize="$2"
      case "$setsize" in small | medium | large) ;; *) echo "--set must be small, medium or large" >&2; exit 1 ;; esac
      shift 2 ;;
    --no-sync) nosync=1; shift ;;
    --end) end=1; shift ;;
    --force) force=1; shift ;;
    --sync) forcesync=1; shift ;;
    --help | -h) usage; exit 0 ;;
    -*) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
    *)
      # A bare seat name, such as wake.sh hynde: the same as --seat hynde, once.
      [ -z "$positional" ] || { echo "more than one seat named: $positional and $1" >&2; usage >&2; exit 1; }
      positional="$1"; shift ;;
  esac
done
if [ -n "$positional" ]; then
  [ "$seat_flag" != 1 ] || [ "$seat" = "$positional" ] || { echo "two different seats named: --seat $seat and $positional" >&2; usage >&2; exit 1; }
  seat="$positional"
fi
case "$format" in json | text) ;; *) echo "--format must be json or text" >&2; exit 1 ;; esac
if [ -n "$setsize" ]; then
  [ "$end$force$forcesync$formatflag" = 0000 ] || { echo "--set only reads and prints JSON: it takes no --end, --force, --sync or --format" >&2; exit 1; }
  headless=1; nosync=1
  export WL_QUEUE=0
fi
for tool in jq bd; do need "$tool"; done
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || { echo "not a Wheelhouse (no $roster)" >&2; exit 2; }
if [ -z "$seat" ]; then
  echo "no seat: pass --seat <name> (or the name bare), or set BEADS_ACTOR. The seats here: $(jq -r '[.seats[].command] | join(", ")' "$roster")" >&2
  usage >&2
  exit 1
fi
cd "$dir" || exit 2

# Where memory lives: wheelhouse.json's "memory", ynm when there is no file or no key.
backend=$(wl_backend .) || { echo "wheelhouse.json: memory must be \"ynm\" or \"beads\"" >&2; exit 2; }
if [ "$backend" = ynm ]; then need ynm; fi

bd_secs="${WAKE_BD_SECS:-20}"
inbox_secs="${WAKE_INBOX_SECS:-30}"; ask_secs="${WAKE_ASK_SECS:-$WL_ASK_SECS}"; ynm_secs="${WAKE_YNM_SECS:-10}"

# At the end of a session sync.sh syncs what it wrote and prints the result (--no-sync skips both).
if [ "$end" = 1 ]; then
  [ -f "$here/sync.sh" ] || { echo "no sync.sh beside wake.sh in the wake skill: reinstall the seat (ynh update)" >&2; exit 3; }
  # First let go of the seat's session hold (session.sh): the hold is a local file and the release
  # deletes it, with no bd call and nothing to push. It takes at most a third of the sync budget, and
  # what it takes comes off the budget sync.sh is given.
  sessionstate=none
  budget="${WHEELHOUSE_END_SYNC_SECS:-25}"
  case "$budget" in '' | *[!0-9]*) budget=25 ;; esac
  [ "$budget" -gt 28 ] && budget=28
  if [ "$headless" = 1 ]; then
    sessionstate=headless
  elif [ -f "$here/session.sh" ]; then
    # Mark this session ended first (session.sh ended, a local file), so a release that fails (the hold
    # file cannot be deleted) still leaves the next start able to take the hold without --force.
    bash "$here/session.sh" ended --seat "$seat" --dir . >/dev/null 2>&1 || true
    relsecs=$(( budget / 3 )); [ "$relsecs" -ge 1 ] || relsecs=1
    relbegan=$SECONDS
    sessionstate=$(WAKE_BD_SECS="$relsecs" bash "$here/session.sh" release --seat "$seat" --dir . 2>/dev/null | jq -r '.state // "unknown"' 2>/dev/null)
    [ -n "$sessionstate" ] || sessionstate=unknown
    budget=$(( budget - (SECONDS - relbegan) )); [ "$budget" -ge 2 ] || budget=2
  fi
  WHEELHOUSE_END_SYNC_SECS="$budget" bash "$here/sync.sh" --end --seat "$seat" --dir . ${nosync:+--no-sync} | jq -c --arg ss "$sessionstate" '. + {session: $ss}'
  exit "${PIPESTATUS[0]}"
fi

# Which seat this is.
entry=$(jq -c --arg s "$seat" '[.seats[] | select(.command == $s)][0] // empty' "$roster")
if [ -z "$entry" ]; then
  # A seat on trial is not in the roster until the trial ends, but its harness is on its
  # trial branch, checked out here: read it from there.
  if wl_is_trial_seat "$dir" "$seat"; then
    entry=$(jq -nc --arg s "$seat" '{command: $s, group: "trial", harness: ("harnesses/" + $s), mandate: ""}')
  else
    echo "$seat is not a seat in the roster, and there is no harnesses/$seat/AGENTS.md here (a seat on trial has one on its branch)" >&2
    exit 1
  fi
fi
group=$(jq -r .group <<<"$entry")
charter="$dir/$(jq -r .harness <<<"$entry")/AGENTS.md"
# The Mandate is a paragraph: from its "**Mandate:**" line to the next blank line, joined on one line.
mandate=$(awk '
  found && /^[[:space:]]*$/ { exit }
  found { sub(/^[[:space:]]+/, ""); printf " %s", $0; next }
  /^\*\*Mandate:\*\*/ { found = 1; sub(/^\*\*Mandate:\*\* */, ""); printf "%s", $0 }
' "$charter" 2>/dev/null)
[ -n "$mandate" ] || mandate=$(jq -r .mandate <<<"$entry")

# Sync first, so what follows is current: sync.sh prints {memory, work, remote}.
[ -f "$here/sync.sh" ] || { echo "no sync.sh beside wake.sh in the wake skill: reinstall the seat (ynh update)" >&2; exit 3; }
# A worker's wake leaves the work graph's sync out (--no-work-sync): the patrol's push and every
# session's end sync keep the remote current, and bd sync was the slowest wait under load (ynw-8p27d).
# --sync, or WAKE_WORKER_SYNC=1, puts it back. Memory (ynm) still syncs.
workflag=""
[ "$group" != workers ] || [ "$forcesync" = 1 ] || [ "${WAKE_WORKER_SYNC:-}" = 1 ] || workflag=--no-work-sync
syncjson=$(bash "$here/sync.sh" --seat "$seat" --dir . ${nosync:+--no-sync} $workflag) || exit $?
memsync=$(jq -r .memory <<<"$syncjson")
worksync=$(jq -r .work <<<"$syncjson")
syncwhy=$(jq -r '.why // ""' <<<"$syncjson")

# One live session per seat: take the seat's hold (a local file), or stop when another session holds it. A
# hold that cannot be read or written never stops a wake: the block says it was not checked.
sessionjson='{"state":"unchecked"}'
if [ "$headless" = 1 ]; then
  sessionjson='{"state":"headless"}'
elif [ -f "$here/session.sh" ]; then
  forceflag=""; [ "$force" = 1 ] && forceflag=--force
  sessionjson=$(bash "$here/session.sh" take --seat "$seat" --dir . $forceflag 2>/dev/null | jq -c . 2>/dev/null) || sessionjson=""
  [ -n "$sessionjson" ] || sessionjson='{"state":"unknown","why":"session.sh gave no answer"}'
fi
if [ "$(jq -r .state <<<"$sessionjson")" = refused ]; then
  holder=$(jq -r '"\(.holder.label)" + (if .holder.started then ", started \(.holder.started)" else "" end)' <<<"$sessionjson")
  if [ "$format" = json ]; then
    jq -nc --arg seat "$seat" --argjson s "$sessionjson" '{seat: $seat, refused: true, session: $s}'
  else
    printf '# Not waking: %s is already live\n\n' "$seat"
    printf 'Another session of %s holds the seat (hold %s): %s.\n\n' "$seat" "$(jq -r .hold <<<"$sessionjson")" "$holder"
    printf 'Stop here: do not work as %s, and do not run wake.sh --force yourself. If you were started by a human, ask them with the question tool whether to take the seat over; on yes, run wake.sh --force. If the desk woke you as a subagent, report this to the desk, which opens an ask on the live session instead.\n' "$seat"
  fi
  exit 4
fi
remote=$(jq -r .remote <<<"$syncjson")

# The seat's own memory, read through memory.sh: ynm namespace wheelhouse/<w>/seat/<name>, or Beads keys seat/<name>/....
memorysh=""
for f in "$here/memory.sh" "$here/../../work-graph/scripts/memory.sh"; do
  [ -f "$f" ] && { memorysh="$f"; break; }
done
[ -n "$memorysh" ] || { echo "no memory.sh in the work-graph skill beside the wake skill: the seat needs skills/work-graph in its pick" >&2; exit 3; }
# A recall that fails reads as nothing, and exits 1 so the caller can tell it from an empty store;
# memory.sh says why on stderr, which the wake does not show. Bounded: a recall that gives up reads the same.
recall() {
  local out
  out=$(limited "$ynm_secs" bash "$memorysh" recall --dir . "$@" 2>/dev/null) && out=$(jq -c . <<<"$out" 2>/dev/null) && [ -n "$out" ] && echo "$out" || { echo '[]'; return 1; }
}
# One recall for each kind, side by side so the wake waits for the slowest, not for the sum. One recall
# for the whole seat is not enough: a recall returns at most 200 memories, and a namespace full of other
# ones (the desk's reports) then leaves the identity out, which reads as a first session.
# memoryread is false when any of them failed: the seat's identity, notes and Kudos are missing, not empty.
seatkind() { # seatkind <kind> <limit>: that kind's memories; prints nothing when the recall failed
  local out
  out=$(recall --seat "$seat" --kind "$1" --limit "$2") && jq -c --arg k "$1" '[.[] | select(.kind == $k)]' <<<"$out"
}
memoryread=true
# wheelhouse.json's "wake" (a seat's "seat_wake" overrides it): with "brief" and ynm memory, ynm's own
# session-start hook prints the memory, so the wake reads none but whether the seat has an identity (a
# seat without one still has to be told of its birth).
wakemode=$(wl_wake_mode "$seat" .)
born=false
if [ "$wakemode" = brief ]; then
  mine='[]'
  who=$(recall --seat "$seat" --kind identity --limit 1) || memoryread=false
  [ "$(jq length <<<"$who")" = 0 ] || born=true
else
  mine=$(jq -cs 'if length == 4 then add else error("a recall failed") end' \
    <(seatkind identity 200) <(seatkind handoff 200) <(seatkind kudos 200) <(seatkind close-note 200) 2>/dev/null) ||
    { mine='[]' memoryread=false; }
fi
# The seat's namespace, and whether any of what was read is still under its name from before 0.6.0.
# A Wheelhouse with no name has neither: the recall above failed, and the block says why.
namespace="" nameerror="" legacy=false
if [ "$backend" = ynm ]; then
  if ! namespace=$(bash "$memorysh" namespace --dir . --seat "$seat" 2>/dev/null); then
    nameerror=$(bash "$memorysh" namespace --dir . --seat "$seat" 2>&1 >/dev/null | head -1)
    nameerror=${nameerror#memory.sh: }
  fi
  legacy=$(jq -c 'any(.[]; .legacy == true)' <<<"${who:-$mine}")
fi
of() { jq -c --arg k "$1" '[.[] | select(.kind == $k)]' <<<"$mine"; }
identity=$(of identity | jq -c '[.[] | .text][0] // null')
notes=$(of handoff | jq -c '.[:1]')
handoff=$(jq -c '[.[] | .text][0] // null' <<<"$notes")
handoffid=$(jq -c '[.[] | .id][0] // null' <<<"$notes")
kudos=$(of kudos | jq -c '.[:5] | [.[] | .text]')
# Close notes are about a bead, not the seat: the latest three, newest first.
closenotes=$(of close-note | jq -c '.[:3] | map({bead: .bead, note: .text})')
# What the whole Wheelhouse knows (shared facts), capped.
shared='[]'
[ "$wakemode" = brief ] || shared=$(recall --shared --limit 200)
allfacts=$(jq -c '[.[] | .text]' <<<"$shared")
facts=$(jq -c '.[:10]' <<<"$allfacts")
# sharedlegacy is the old shared name when any of them is still under it, else empty.
sharedlegacy=""
if [ "$backend" = ynm ] && jq -e 'any(.[]; .legacy == true)' >/dev/null 2>&1 <<<"$shared"; then
  sharedlegacy=$(wl_old_namespace "$(wl_wheelhouse . 2>/dev/null)" shared)
fi
# How many there are of what the block only shows some of, for its "How much you are seeing".
totals=$(jq -nc --argjson f "$(jq length <<<"$allfacts")" --argjson c "$(of close-note | jq length)" --argjson h "$(of handoff | jq length)" --argjson k "$(of kudos | jq length)" --argjson o "$(jq 'any(group_by(.kind)[]; length >= 200)' <<<"$mine")" '{facts: $f, closeNotes: $c, handoffs: $h, kudos: $k, ownCapped: $o}')

# Its record and its work, from the graph.
# fetch <var> <bd args>: reads into <var>, bounded. The first read that fails or gives up sets
# workfail and skips the rest, so a read that gives up at its limit costs that one limit, not one per
# read (each read still waits its turn in the bd queue first: a wait per call, see the header).
workfail=0
# A bd already known busy is not asked again.
[ "$worksync" != failed ] || [ "$remote" != busy ] || workfail=1
fetch() {
  local name="$1" out; shift
  if [ "$workfail" = 0 ] && out=$(wl_retry "$bd_secs" bd "$@" --json 2>/dev/null) &&
    out=$(bd_data <<<"$out" 2>/dev/null) && [ -n "$out" ]; then
    printf -v "$name" '%s' "$out"
  else
    workfail=1; printf -v "$name" '[]'
  fi
}
# Three bd reads, not four: the seat's closed beads (the 50 updated most recently, for its record), its
# in-progress beads in a call of their own, and one ready list for everyone, split here by assignee.
# The in-progress read is never shared with the closed one and has no limit: a claimed bead's updated_at
# does not move while it is held, so in a list sorted by update and cut at 50 it drops out once newer
# closings push it past the cut (ynw-nlmo5).
fetch closedbeads list --status closed --assignee "$seat" --sort updated --limit 0
fetch wipbeads list --status in_progress --assignee "$seat" --limit 0
totals=$(jq -c --argjson closed "$(jq length <<<"$closedbeads" 2>/dev/null || echo 0)" '. + {closed: $closed}' <<<"$totals")
record=$(jq -c 'sort_by(.updated_at) | reverse | .[:5] | map(.title)' <<<"$closedbeads" 2>/dev/null || echo '[]')
# A bead whose notes carry "PR: <url>" (open-pr.sh writes it) and whose pull request is open is
# waiting on a review or a merge, not work to carry on with: its title is marked "(waiting on PR
# <url>)". If gh cannot say, the mark says the state is unknown rather than guessing.
inprogress='[]'
while IFS=$'\t' read -r title prurl; do
  [ -n "$title" ] || continue
  if [ -n "$prurl" ]; then
    state=$(limited "$ynm_secs" gh pr view "$prurl" --json state --jq .state 2>/dev/null || true)
    case "$state" in
      OPEN) title="$title (waiting on PR $prurl)" ;;
      MERGED|CLOSED) ;;
      *) title="$title (PR noted: $prurl, state unknown)" ;;
    esac
  fi
  inprogress=$(jq -c --arg t "$title" '. + [$t]' <<<"$inprogress")
done < <(jq -r --arg own "retro:$seat" '.[] | select(((.labels // []) | index($own)) | not) | select(((.labels // []) | any(startswith("session:"))) | not) | [.title, ((.notes // "") | [scan("PR: (https?://[^ \n]+)")[0]] | last // "")] | @tsv' <<<"$wipbeads" 2>/dev/null)
# The seat's own retro bead (labelled retro:<seat>) is its retro cycle, not its work: it is shown
# apart, and never comes before the bead the seat was woken or asked for. Other beads labelled retro
# (a review bead, a bead handed to the coach between rounds) are ordinary work for whoever holds
# them. Nobody picks up an unassigned retro bead.
own="retro:$seat"
notown='select(((.labels // []) | index($own)) | not) | select(((.labels // []) | any(startswith("session:"))) | not)'
isown='select(((.labels // []) | index($own)))'
notretro='select(((.labels // []) | index("retro")) | not) | select(((.labels // []) | any(startswith("session:"))) | not)'
fetch allready ready --limit 0
readybeads=$(jq -c --arg s "$seat" 'map(select(.assignee == $s))' <<<"$allready" 2>/dev/null || echo '[]')
assigned=$(jq -c --arg own "$own" "map(select(.issue_type != \"epic\") | $notown | .title)" <<<"$readybeads" 2>/dev/null || echo '[]')
openbeads=$(jq -c 'map(select((.assignee // "") == ""))' <<<"$allready" 2>/dev/null || echo '[]')
unassigned=$(jq -c "map(select(.issue_type != \"epic\") | $notretro) | sort_by(.priority) | map(.title)" <<<"$openbeads" 2>/dev/null || echo '[]')
# When bd was busy these reads are empty, not absent: workRead says so, and the block names it.
retro=$( { echo "$wipbeads"; echo "$readybeads"; } |
  jq -sc --arg own "$own" "[.[][] | $isown | {id, title}] | unique_by(.id) | map(.title)" 2>/dev/null)
[ -n "$retro" ] || retro='[]'
workread=true; [ "$workfail" = 0 ] || workread=false

# The desk's wake opens with the humans' inbox. inbox.sh is in the work-graph skill, beside the wake skill.
inbox='null'
if [ "$group" = desk ]; then
  inboxsh=""
  for f in "$here/inbox.sh" "$here/../../work-graph/scripts/inbox.sh"; do
    [ -f "$f" ] && { inboxsh="$f"; break; }
  done
  if [ -z "$inboxsh" ]; then
    inbox='{"error": "no inbox.sh in the work-graph skill beside the wake skill: the desk needs skills/work-graph in its include"}'
  else
    # No temp file for its errors: a sandboxed seat may not write outside the
    # repository. On failure, run it again for the first line of its stderr.
    # When bd or ynm fails, show exits 3 but still prints JSON: what it could
    # read, with what failed in errors, which the block below names.
    shown=$(limited "$inbox_secs" bash "$inboxsh" show --dir . 2>/dev/null); inrc=$?
    if [ "$inrc" = 142 ]; then
      inbox=$(jq -nc --arg e "inbox.sh show gave up after ${inbox_secs}s (bd busy); run it yourself: bash $inboxsh show" '{error: $e}')
    elif [ -n "$shown" ] && jq -e . >/dev/null 2>&1 <<<"$shown"; then
      inbox=$(jq -c . <<<"$shown")
    else
      err=$(limited "$inbox_secs" bash "$inboxsh" show --dir . 2>&1 >/dev/null | head -1)
      inbox=$(jq -nc --arg e "${err:-inbox.sh show failed}" '{error: $e}')
    fi
  fi
fi

# The desk also wakes to a "Wake first" section after the inbox: the roster's CI-watcher and
# releaser seats (role ci-watcher, releaser), so the desk asks them for the open PRs and CI and
# the release in hand instead of checking GitHub itself. A Wheelhouse with neither prints none.
wakefirst='null'
if [ "$group" = desk ]; then
  wakefirst=$(jq -c '[.seats[] | select(.role == "ci-watcher" or .role == "releaser")
      | {name, command, role, for: (if .role == "ci-watcher" then "open PRs and CI" else "release in hand: next on the route" end)}]
      | sort_by(.role == "releaser")' "$roster" 2>/dev/null) || wakefirst='[]'
fi

# The desk's wake also lists every open ask. ask.sh is in the work-graph skill, beside the wake skill, as inbox.sh is.
# show exits 3 but still prints JSON when a bd read failed: what it could read, with errors.
asks='null'
if [ "$group" = desk ]; then
  asksh=""
  for f in "$here/ask.sh" "$here/../../work-graph/scripts/ask.sh"; do
    [ -f "$f" ] && { asksh="$f"; break; }
  done
  if [ -z "$asksh" ]; then
    asks='{"error": "no ask.sh in the work-graph skill beside the wake skill: the desk needs skills/work-graph in its include"}'
  else
    shown=$(limited "$ask_secs" bash "$asksh" show --all --dir . 2>/dev/null); askrc=$?
    if [ "$askrc" = 142 ]; then
      asks=$(jq -nc --arg e "ask.sh show gave up after ${ask_secs}s (bd busy); run it yourself: bash $asksh show --all" '{error: $e}')
    elif [ -n "$shown" ] && jq -e 'type == "object" and has("asks")' >/dev/null 2>&1 <<<"$shown"; then
      asks=$(jq -c . <<<"$shown")
    else
      err=$(limited "$ask_secs" bash "$asksh" show --all --dir . 2>&1 >/dev/null | head -1)
      asks=$(jq -nc --arg e "${err:-ask.sh show failed}" '{error: $e}')
    fi
  fi
fi

# The desk's and the releaser's wakes show the standing orders in force (assistants #565), which orders.sh reads
# from origin/main. A read that changes nothing (--set, --no-sync) does not fetch.
orders='null'
if [ "$group" = desk ] || [ "$(jq -r '.role // ""' <<<"$entry")" = releaser ]; then
  orderssh=""
  for f in "$here/orders.sh" "$here/../../work-graph/scripts/orders.sh"; do
    [ -f "$f" ] && { orderssh="$f"; break; }
  done
  nofetch=""
  if [ "${nosync:-0}" = 1 ] || [ -n "$setsize" ]; then nofetch=--no-fetch; fi
  if [ -n "$orderssh" ]; then
    orders=$(limited "$((${WL_ORDERS_SECS:-10} + 2))" bash "$orderssh" --dir . $nofetch 2>/dev/null)
    jq -e 'type == "object" and has("orders")' >/dev/null 2>&1 <<<"$orders" ||
      orders='{"orders": [], "problems": [], "error": "orders.sh failed or gave up"}'
  else
    orders='{"orders": [], "problems": [], "error": "no orders.sh in the work-graph skill beside the wake skill"}'
  fi
fi

# The desk's wake shows what the record sensors counted at the patrol's last run: one line per sensor above zero, and a line
# for a sensor that could not run or when the results are older than twice the patrol's interval (the patrol may be down).
# The results are the patrol's record-sensors.json, beside its snapshot; no file means no patrol has run, and the wake says nothing.
recordsensors='null'
if [ "$group" = desk ]; then
  rsfile="${WHEELHOUSE_RECORD_SENSORS:-.wheelhouse/record-sensors.json}"
  if [ -f "$rsfile" ]; then
    recordsensors=$(jq -c --argjson now "$(date +%s)" '
      ((($now - .at) / 60) | floor) as $age
      | {ageMinutes: $age, intervalMinutes: .interval_minutes, stale: ($age > 2 * .interval_minutes),
         lines: [.sensors | to_entries[] | select((.value.count // 0) > 0)
                 | {sensor: .key, count: .value.count, previous: .value.previous, rose: .value.rose}],
         errors: [.sensors | to_entries[] | select(.value.error != null) | {sensor: .key, error: .value.error}]}' "$rsfile" 2>/dev/null) ||
      recordsensors=$(jq -nc --arg f "$rsfile" '{error: "\($f) could not be read"}')
  fi
fi

# The seat's scratch home: <scratch_root>/<seat> when worktrees.json names a scratch_root (~ and $HOME
# expand), so a headless seat with no Claude scratchpad knows where to work. Only printed, never made.
scratchhome=""
if [ -f worktrees.json ]; then
  sroot=$(jq -r '.scratch_root // empty' worktrees.json 2>/dev/null)
  case "$sroot" in
    \~) sroot=$HOME ;;
    \~/*) sroot="$HOME/${sroot#\~/}" ;;
    '$HOME') sroot=$HOME ;;
    '$HOME/'*) sroot="$HOME/${sroot#'$HOME/'}" ;;
  esac
  [ -z "$sroot" ] || scratchhome="${sroot%/}/$seat"
fi

# The seat's ynm session-start hook, and the namespaces it loads: the one list both the brief block's hint
# and --set use, so neither builds a name of its own.
manifest="$(jq -r .harness <<<"$entry")/.agents/harness/plugin.json"
hook=$(jq -r '[.hooks.on_session_start[]?.command | select(test("ynm hook session-start"))][0] // empty' "$manifest" 2>/dev/null)
hook_namespaces() {
  # The line's words, split as a shell would: quotes are read and $(id -un) becomes the login name.
  # Nothing on the line is run. The namespaces are the ynm command's --namespace flags (up to the next
  # shell operator), or with none, its YNM_CONTEXT_NAMESPACES setting.
  jq -Rsr --arg me "$(id -un)" '
    def unquoted: gsub("[\"\u0027]"; "");
    [gsub("\\$\\(id -un\\)"; $me)
      | scan("(?:\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027;&|<>]+)+|[;&|<>]+")] as $w
    | ([range($w | length) | select(($w[.] | test("(^|/)ynm$")) and $w[. + 1] == "hook" and $w[. + 2] == "session-start")][0]) as $i
    | if $i == null then empty else
        $w[$i + 3:] as $rest
        | $rest[:([range($rest | length) | select($rest[.] | test("^[;&|<>]"))][0] // ($rest | length))] as $a
        | [range($a | length) as $j | $a[$j]
            | if . == "--namespace" then $a[$j + 1] // empty
              elif startswith("--namespace=") then ltrimstr("--namespace=") else empty end] as $flags
        | (if $flags != [] then $flags
           else [$w[:$i][] | select(startswith("YNM_CONTEXT_NAMESPACES="))] | last // ""
             | ltrimstr("YNM_CONTEXT_NAMESPACES=") | unquoted | [splits("[, ]+")] end)
        | .[] | unquoted
      end' <<<"$hook"
}
namespaces=()
if [ -n "$hook" ]; then
  while IFS= read -r ns; do
    [ -z "$ns" ] || namespaces+=("$ns")
  done < <(hook_namespaces)
fi
nsjson=$(printf '%s\n' ${namespaces[@]+"${namespaces[@]}"} | jq -Rsc 'split("\n") | map(select(. != ""))')

# Linux refuses one argument over 131072 bytes (assistants #544), and these grow with the Wheelhouse:
# they reach jq as files read from pipes (printf is a builtin, so no limit; no temp file).
json=$(jq -n \
  --slurpfile _identity <(printf '%s' "$identity") \
  --slurpfile _handoff <(printf '%s' "$handoff") \
  --slurpfile _kudos <(printf '%s' "$kudos") \
  --slurpfile _closenotes <(printf '%s' "$closenotes") \
  --slurpfile _facts <(printf '%s' "$facts") \
  --slurpfile _record <(printf '%s' "$record") \
  --slurpfile _inprogress <(printf '%s' "$inprogress") \
  --slurpfile _assigned <(printf '%s' "$assigned") \
  --slurpfile _retro <(printf '%s' "$retro") \
  --slurpfile _unassigned <(printf '%s' "$unassigned") \
  --slurpfile _inbox <(printf '%s' "$inbox") \
  --slurpfile _asks <(printf '%s' "$asks") \
  --arg seat "$seat" --arg scratchhome "$scratchhome" --arg group "$group" --arg mandate "$mandate" \
  --argjson handoffid "$handoffid" --argjson totals "$totals" --arg backend "$backend" \
  --arg namespace "$namespace" --arg nameerror "$nameerror" --argjson legacy "$legacy" --arg sharedlegacy "$sharedlegacy" \
  --arg memsync "$memsync" --arg worksync "$worksync" --arg syncwhy "$syncwhy" --argjson workread "$workread" --argjson memoryread "$memoryread" --arg wakemode "$wakemode" --argjson born "$born" --argjson hooknamespaces "$nsjson" \
  --arg today "${WAKE_TODAY:-$(date -u +%F)}" \
  --slurpfile _orders <(printf '%s' "$orders") \
  --argjson session "$sessionjson" --argjson wakefirst "$wakefirst" --argjson recordsensors "$recordsensors" '
  # The go-ahead for a retro cycle is due once it is open and a Tuesday has come since it was filed
  # (the first Tuesday after its creation day, or any day after that): the every-other-Tuesday reminder.
  def retro_due($inbox; $today):
    ($today + "T00:00:00Z" | fromdateiso8601) as $now
    | [($inbox.humans? // [])[] | (.beads // [])[]
       | select((.title // "") | startswith("Go-ahead for retro cycle"))
       | select(.createdAt != null)
       | ((.createdAt[0:10] + "T00:00:00Z" | fromdateiso8601)) as $c
       | (((2 - ($c | strftime("%u") | tonumber) + 7) % 7) | if . == 0 then 7 else . end) as $add
       | ($c + $add * 86400) as $due
       | select($now >= $due)
       | {id, title, dueSince: ($due | strftime("%Y-%m-%d")), waitingDays: (($now - $c) / 86400 | floor)}];
  $_identity[0] as $identity | $_handoff[0] as $handoff | $_kudos[0] as $kudos | $_closenotes[0] as $closenotes | $_facts[0] as $facts | $_record[0] as $record | $_inprogress[0] as $inprogress | $_assigned[0] as $assigned | $_retro[0] as $retro | $_unassigned[0] as $unassigned | $_inbox[0] as $inbox | $_asks[0] as $asks |
  {
    namespace: $namespace, hookNamespaces: $hooknamespaces, nameError: $nameerror, legacyNotes: $legacy, legacyShared: $sharedlegacy,
    seat: $seat, group: $group, backend: $backend, wake: $wakemode, firstWake: ($memoryread and $identity == null and ($born | not)), memoryRead: $memoryread, identity: $identity,
    mandate: $mandate, handoff: $handoff, handoffId: $handoffid, facts: $facts, totals: $totals, kudos: $kudos, closeNotes: $closenotes, record: $record,
    inProgress: $inprogress, assigned: $assigned, retro: $retro, unassignedReady: $unassigned, workRead: $workread,
    sync: ({memory: $memsync, work: $worksync} + (if $syncwhy != "" then {why: $syncwhy} else {} end)), session: $session, inbox: $inbox,
    retroDue: (if $inbox == null then null else retro_due($inbox; $today) end), asks: $asks, wakeFirst: $wakefirst, recordSensors: $recordsensors, standingOrders: $_orders[0],
    scratchHome: (if $scratchhome == "" then null else $scratchhome end)
  }')

if [ "$format" = json ] && [ -z "$setsize" ]; then
  echo "$json"
  exit 0
fi

[ -f "$here/render-wake.jq" ] || { echo "no render-wake.jq beside wake.sh in the wake skill: reinstall the seat (ynh update)" >&2; exit 3; }
[ -f "$here/limit-wake.jq" ] || { echo "no limit-wake.jq beside wake.sh in the wake skill: reinstall the seat (ynh update)" >&2; exit 3; }
short=$(jq --arg memsh "$memorysh" -f "$here/limit-wake.jq" <<<"$json") || exit $?
block=$(jq -r --arg memsh "$memorysh" -f "$here/render-wake.jq" <<<"$short") || exit $?
# The last guard on size, should the sections' own limits not be enough.
printed=$(jq -Rrs --argjson max 10000 'if length > $max then .[0:$max] + "\n\n**Cut here: this wake block passed \($max) characters. Say so when you reply.**\n\nBefore you talk to the human, load the comms skill." else rtrimstr("\n") end' <<<"$block")
if [ -z "$setsize" ]; then
  printf '%s\n' "$printed"
  exit 0
fi

# --set: the ynm block the seat's own session-start hook would add, from the namespaces its harness names.
ynmblock='null'
if [ -n "$hook" ]; then
  args=(context --json --memory "$setsize")
  for ns in ${namespaces[@]+"${namespaces[@]}"}; do args+=(--namespace "$ns"); done
  if command -v ynm >/dev/null 2>&1 && ctx=$(limited "$ynm_secs" ynm "${args[@]}" 2>/dev/null) && jq -e 'type == "object" and has("markdown")' >/dev/null 2>&1 <<<"$ctx"; then
    ynmblock=$(jq -c --argjson ns "$nsjson" '{namespaces: $ns} + .' <<<"$ctx")
  else
    ynmblock=$(jq -nc --argjson ns "$nsjson" '{namespaces: $ns, error: "ynm context failed: the seat'"'"'s ynm block could not be read"}')
  fi
fi

# The memories the block shows: the newest of each section, as many as limit-wake.jq kept, and the
# inbox's notes and the desk's reports.
jq -n --arg seat "$seat" --arg size "$setsize" --arg backend "$backend" --arg wakemode "$wakemode" \
  --arg block "$printed" \
  --slurpfile _json <(printf '%s' "$json") --slurpfile _short <(printf '%s' "$short") --slurpfile _mine <(printf '%s' "$mine") --slurpfile _shared <(printf '%s' "$shared") --slurpfile _ynm <(printf '%s' "$ynmblock") '
  $_json[0] as $json | $_short[0] as $short | $_mine[0] as $mine | $_shared[0] as $shared | $_ynm[0] as $ynm |
  def of($k): [$mine[] | select(.kind == $k)];
  def from($list; $n; $kind; $reason): $list[:$n] | map({id, source: "wake", kind: $kind, reason: $reason, text});
  {
    seat: $seat, size: $size, backend: $backend, wake: $wakemode,
    memories: (
      from(of("identity"); (if $short.identity then 1 else 0 end); "identity"; "identity")
      + from(of("handoff"); (if $short.handoff then 1 else 0 end); "handoff"; "newest handoff")
      + from($shared; ($short.facts | length); "fact"; "newest shared facts")
      + from(of("kudos"); ($short.kudos | length); "kudos"; "newest kudos")
      + from(of("close-note"); ($short.closeNotes | length); "close-note"; "newest close notes")
      + [($short.inbox.humans? // [])[] | (.notes // [])[] | {id: .memoryId, source: "wake", kind: "note", reason: "note in the humans\u0027 inbox", text: .content}]
      + [($short.asks.reports? // [])[] | {id: (.id // .memoryId), source: "wake", kind: "report", reason: "unread report to the desk", text: (.text // .title)}]
      + [($ynm // {}) | (.reasons // (.included // [] | map({id: .}))) [] | {id, source: "ynm", reason: (.reason // null), kind: null} + (if .tag then {tag} else {} end)]
    ),
    ynm: (if $ynm == null then null else $ynm | del(.reasons, .included) end),
    work: ($json | {group, mandate, record, inProgress, assigned, retro, unassignedReady, workRead, inbox, asks, retroDue, wakeFirst, recordSensors, standingOrders, scratchHome}),
    block: $block, blockCut: ($block | contains("**Cut here: this wake block passed"))
  }'
