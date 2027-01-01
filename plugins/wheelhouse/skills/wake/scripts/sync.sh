#!/usr/bin/env bash
# Syncs a Wheelhouse's memory and work graph, at a seat's session start and end. It does that and
# nothing else: wake.sh calls it at the start (and for --end), and a seat's session-end hook runs
# wake.sh --end, which hands over to this.
#
# With ynm, memory syncs when the repository has a git remote and the Beads work graph when it has
# a Dolt remote. With Beads, memory and work are one database and one bd sync, with one result for
# both. Each sync is skipped when there is no remote, gives up after WAKE_SYNC_SECS (default 45) at
# a session's start, and never stops the wake. --no-sync skips both.
#
# At a start the Dolt-remote check and bd sync are tried again when bd is busy (wl_retry, inside
# WAKE_SYNC_SECS), and a sync that still fails says why in "why" (the check gave up, or bd sync's exit
# code and first line, or, with ynm, ynm sync's limit or exit code and first line, which comes first,
# joined to the work reason with "; "), which the wake block shows beside "Not synced".
#
# At a start it prints {memory, work, remote[, why]}: each of memory and work is synced, skipped or
# failed, and remote is yes, no or busy (a Dolt-remote check that gave up or failed is not "no
# remote", it is a bd that cannot be reached, which is reported as a failed sync).
#
# With --end it syncs what the session wrote: memory (ynm sync) and the work graph (bd sync),
# each skipped without a remote and run side by side (with Beads, memory and work are one bd sync,
# reported for both; the Dolt-remote check is inside the work sync's budget, a third of it) and
# given up after 25 seconds, inside the 30-second session-end hook (WHEELHOUSE_END_SYNC_SECS sets
# the budget, at most 28). The budget is the most the syncs may take in all: limited() runs its
# command up to WL_KILL_GRACE (2 seconds) past its limit, so each limit is the budget less the grace. A full sync, not a push alone: when another seat has pushed since, a
# push alone is rejected until it merges. It prints {seat, push {memory, work:
# pushed|skipped|failed|timeout}} and, when a sync did not push, errors {memory, work}: its exit
# code and the first line it printed. With --no-sync it syncs neither and reports both as skipped.
#
# --no-work-sync, at a start, skips the work graph's part alone: no Dolt-remote check and no bd sync
# (work: skipped, remote: no), and memory (ynm sync) still runs. wake.sh passes it for a worker's
# wake, because the patrol's push (and, unless patrol_pushes_work is set, the session-end sync) keeps the work graph's remote
# current and bd's queue is the wake's slowest wait (ynw-8p27d: bd sync 22.6 s under load). With the
# Beads backend memory and work are one database, so it skips that one sync for both. --end ignores it.
#
# wheelhouse.json "patrol_pushes_work": true says another process keeps the work graph's remote current
# (ynw's patrol runs bd-push.sh every tick), so --end skips the work-graph sync: bd sync's pull holds
# bd's gate as a write for several seconds and, under load, runs out its limit. Memory (ynm sync) still
# syncs. It prints work: skipped and a "skipped" note saying why, so it never looks like a failed sync.
# With the Beads backend memory and work are one database, so the one sync is skipped for both and the
# note says so. Unset or false, --end behaves as before. It does not change a start.
#
# Usage: sync.sh [--end] [--no-sync] [--no-work-sync] [--seat <name>] [--dir <wheelhouse repo>]
# Exit codes: 0 printed, 1 bad args, 2 not a Wheelhouse, 3 a tool it needs (jq, bd, ynm) is missing.
set -uo pipefail

usage() {
  echo "Usage: sync.sh [--end] [--no-sync] [--no-work-sync] [--seat <name>] [--dir <wheelhouse repo>]"
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
seat="${BEADS_ACTOR:-}"
dir="."
sync=1
worksync_off=0
end=0
while [ $# -gt 0 ]; do
  case "$1" in
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --no-sync) sync=0; shift ;;
    --no-work-sync) worksync_off=1; shift ;;
    --end) end=1; shift ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
for tool in jq bd; do need "$tool"; done
[ -f "$dir/$WL_ROSTER_REL" ] || { echo "not a Wheelhouse (no $dir/$WL_ROSTER_REL)" >&2; exit 2; }
cd "$dir" || exit 2

# Where memory lives: wheelhouse.json's "memory", ynm when there is no file or no key.
backend=$(wl_backend .) || { echo "wheelhouse.json: memory must be \"ynm\" or \"beads\"" >&2; exit 2; }
if [ "$backend" = ynm ]; then need ynm; fi

sync_secs="${WAKE_SYNC_SECS:-45}"
remote=no

# At the end of a session, sync what it wrote (--no-sync skips both).
if [ "$end" = 1 ]; then
  mempush=skipped
  workpush=skipped
  memerr=""
  workerr=""
  # The two syncs run side by side, each given the same budget, so the worst case is the budget
  # itself, not twice it. The session-end hook gives wake.sh 30 seconds and kills it after that,
  # before the JSON below prints, so the budget stays under it: 25 seconds by default, never more
  # than 28 (WHEELHOUSE_END_SYNC_SECS lowers or raises it within that).
  budget="${WHEELHOUSE_END_SYNC_SECS:-25}"
  case "$budget" in '' | *[!0-9]*) budget=25 ;; esac
  [ "$budget" -gt 28 ] && budget=28
  [ "$budget" -lt 1 ] && budget=1
  # limited() gives a command up to WL_KILL_GRACE seconds past its limit before SIGKILL, so the
  # limits below are the budget less the grace: budget 28 stays 28 in all, not 28 + 2 = the hook's 30.
  # The queue (wl_retry waits its turn outside a call's limit, up to WL_QUEUE_SECS) is for starts
  # that crowd bd; the end has a hard deadline and its calls are not in that crowd, so none waits.
  export WL_QUEUE=0
  # A Wheelhouse whose patrol keeps the work graph's remote current has the work sync skipped.
  patrol_work=$(wl_conf patrol_pushes_work .) || patrol_work=false
  skipnote=""
  if [ "$patrol_work" = true ] && [ "$sync" = 1 ]; then
    if [ "$backend" = beads ]; then
      skipnote="memory and work skipped: one database, kept current by the patrol (wheelhouse.json patrol_pushes_work)"
    else
      skipnote="work skipped: kept current by the patrol (wheelhouse.json patrol_pushes_work)"
    fi
  fi
  grace="${WL_KILL_GRACE:-2}"
  case "$grace" in '' | *[!0-9]*) grace=2 ;; esac
  [ "$grace" -ge "$budget" ] && grace=$(( budget / 3 ))
  export WL_KILL_GRACE="$grace"
  # Each sync prints one line, "<name> <exit code> <error text>" (142 when the alarm killed it),
  # and the two run side by side in one substitution, so the lines come back through its pipe, not
  # a file: a line this short is written whole.
  endsync() {
    local secs="$1" name="$2"; shift 2
    local rc first res
    res=$(limited "$(( secs > grace ? secs - grace : 1 ))" "$@" 2>&1); rc=$?
    first=
    if [ "$rc" != 0 ]; then
      first=$(printf '%s\n' "$res" | grep -m1 . | cut -c1-200)
      first="exit $rc${first:+: $first}"
    fi
    printf '%s %s %s\n' "$name" "$rc" "$first"
  }
  # The work sync, with its Dolt-remote check in the same budget (at most a third for the check,
  # the sync gets what is left of it), run in the background beside the memory sync. A check that
  # gave up or failed is a failed sync, not "no remote".
  endwork() {
    local check=$(( budget / 3 )) began=$SECONDS rest
    [ "$check" -ge 1 ] || check=1
    remote=$(wl_dolt_remote "$(( check > grace ? check - grace : 1 ))")
    # SECONDS counts whole seconds, so one more is held back for the rounding.
    rest=$(( budget - (SECONDS - began) - 1 ))
    [ "$rest" -ge 1 ] || rest=1
    if [ "$remote" = busy ]; then
      echo "work 142 exit 142: the Dolt-remote check gave up or failed (bd busy)"
    elif [ "$remote" = yes ]; then
      endsync "$rest" work bd sync
    fi
  }
  # With Beads, memory and work are one database: one bd sync, and its result is both.
  results=$(
    if [ "$backend" = ynm ]; then
      if [ "$sync" = 1 ] && wl_has_git_remote; then endsync "$budget" mem ynm sync --quiet & fi
      if [ "$sync" = 1 ] && [ "$patrol_work" != true ]; then endwork & fi
    else
      if [ "$sync" = 1 ] && [ "$patrol_work" != true ]; then endwork & fi
    fi
    wait
  )
  memrc='' memtext='' workrc='' worktext=''
  while read -r name rc text; do
    case "$name" in
      mem) memrc=$rc memtext=$text ;;
      work) workrc=$rc worktext=$text ;;
    esac
  done <<<"$results"
  if [ "$backend" = beads ]; then memrc=$workrc memtext=$worktext; fi
  # <var> becomes pushed, timeout or failed from the sync's exit code; <errvar> its error text.
  endresult() {
    local rc="$1" text="$2" var="$3" errvar="$4"
    [ -n "$rc" ] || return 0
    if [ "$rc" = 0 ]; then printf -v "$var" pushed
    else
      if [ "$rc" = 142 ]; then printf -v "$var" timeout; else printf -v "$var" failed; fi
      printf -v "$errvar" '%s' "$text"
    fi
  }
  endresult "$memrc" "$memtext" mempush memerr
  endresult "$workrc" "$worktext" workpush workerr
  jq -nc --arg seat "$seat" --arg m "$mempush" --arg w "$workpush" --arg me "$memerr" --arg we "$workerr" --arg sn "$skipnote" \
    '{seat: $seat, push: {memory: $m, work: $w}} + (if $sn != "" then {skipped: $sn} else {} end) + (if $me != "" or $we != "" then {errors: ({memory: $me, work: $we} | with_entries(select(.value != "")))} else {} end)'
  exit 0
fi

# At a session's start, sync first, so what follows is current.
memsync=skipped
worksync=skipped
why=""
memwhy=""
# Runs bd sync (tried again when bd is busy, inside the limit) and sets why to its first line when it fails.
startbdsync() {
  local out rc first
  out=$(wl_retry "$sync_secs" bd sync 2>&1); rc=$?
  [ "$rc" = 0 ] && return 0
  first=$(printf '%s\n' "$out" | grep -m1 . | cut -c1-200)
  if [ "$rc" = 142 ]; then why="bd sync gave up after ${sync_secs}s${first:+: $first}"; else why="bd sync exit $rc${first:+: $first}"; fi
  return 1
}
busywhy="the Dolt-remote check gave up or failed: bd is busy or cannot be reached"
if [ "$sync" = 1 ]; then
  if [ "$backend" = ynm ]; then
    if wl_has_git_remote; then
      mout=$(limited "$sync_secs" ynm sync --quiet 2>&1); mrc=$?
      if [ "$mrc" = 0 ]; then memsync=synced; else
        memsync=failed
        mfirst=$(printf '%s\n' "$mout" | grep -m1 . | cut -c1-200)
        if [ "$mrc" = 142 ]; then memwhy="ynm sync gave up after ${sync_secs}s${mfirst:+: $mfirst}"; else memwhy="ynm sync exit $mrc${mfirst:+: $mfirst}"; fi
      fi
    fi
    remote=no
    [ "$worksync_off" = 1 ] || remote=$(wl_dolt_remote "$sync_secs")
    if [ "$worksync_off" = 1 ]; then :
    elif [ "$remote" = busy ]; then worksync=failed; why="$busywhy"
    elif [ "$remote" = yes ]; then
      if startbdsync; then worksync=synced; else worksync=failed; fi
    fi
  else
    # Memory and work are one database: one sync, one result for both.
    remote=no
    [ "$worksync_off" = 1 ] || remote=$(wl_dolt_remote "$sync_secs")
    if [ "$worksync_off" = 1 ]; then :
    elif [ "$remote" = busy ]; then memsync=failed; why="$busywhy"
    elif [ "$remote" = yes ]; then
      if startbdsync; then memsync=synced; else memsync=failed; fi
    fi
    worksync=$memsync
  fi
fi
[ -z "$memwhy" ] || why="$memwhy${why:+; $why}"
jq -nc --arg m "$memsync" --arg w "$worksync" --arg r "$remote" --arg why "$why" '{memory: $m, work: $w, remote: $r} + (if $why != "" then {why: $why} else {} end)'
