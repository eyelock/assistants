#!/usr/bin/env bash
# wheelhouse-lib.sh: the helpers every wheelhouse script shares. Source it; never run it.
#
# A script sources it from beside itself, or from the work-graph skill's scripts folder (ynh delivers only skill folders, so the library rides in a skill every seat picks):
#
#   here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
#   for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
#     [ -f "$lib" ] && { . "$lib"; break; }
#   done
#   type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found" >&2; exit 3; }
#
# Each helper is defined here and nowhere else. Names the scripts use without a prefix
# (limited, die, need) are the library's; the rest start with wl_. Nothing here runs at
# source time, sets shell options or exits the caller, except die and need, whose job is to.
#
# Interface
#   limited SECS CMD...      run CMD with a time limit; kills its whole process group on the
#                            alarm (SIGTERM, then SIGKILL after WL_KILL_GRACE, 2s) and exits 142.
#                            No perl: runs CMD unbounded and says so once.
#   wl_retry SECS CMD...     as limited, but a command that fails fast is tried again, at most
#                            WL_RETRIES (3) times in all, pausing WL_RETRY_PAUSE (1) seconds, then
#                            twice that, plus up to a second of jitter, between tries, all inside the
#                            SECS: a bd busy with another seat's write often frees within a second or
#                            two. Each call first waits its turn in a per-Wheelhouse queue (WL_QUEUE_SECS,
#                            60; WL_QUEUE=0 turns it off; none in proxied-server mode), outside the SECS, because bd makes seats
#                            starting together wait on one another and the limit would cut the last off. A command that gave up
#                            at the limit (142) or a stale guard (13) is not tried again. Prints the
#                            last try's output and returns its exit code.
#   die CODE MSG...          print "${WL_PREFIX}MSG" to stderr and exit CODE
#   need CMD                 die 3 "CMD is not installed" unless CMD is on PATH
#   bd_data                  stdin: a bd --json result, unwrapped from {"data": ...} when
#                            BD_JSON_ENVELOPE=1 wraps it; stdout: compact JSON
#   bd_first                 as bd_data, and the first element when the result is an array
#   WL_ROSTER_REL            the roster's path under a Wheelhouse's root
#   wl_valid_command C       C is a command name: lower-case letters, digits, hyphens
#   wl_backend [DIR]         print the memory backend (ynm or beads) from DIR/wheelhouse.json,
#                            ynm when there is no file or no key; return 2 on any other value
#   wl_conf KEY [DIR]        print the value of KEY (memory, tasks, shared_checkouts,
#                            protected_branches, sanctioned_force, budgets, merge_labels, guards, wake, seat_wake
#                            or limits) from DIR/wheelhouse.json as compact JSON (not telemetry: telemetry.sh and
#                            check.sh read that key with jq, and wl_conf_problems still checks it), its default when the file or
#                            key is missing (memory "ynm", tasks "beads", lists [], budgets {},
#                            guards {"mode":"block","overrides":{}}, limits {"sessions":9,"reviewers":3});
#                            guards and limits are each merged over their default, so a file with only overrides
#                            still has a mode, and one with only sessions still has reviewers. Returns
#                            2 on an unknown KEY, 1 when the file is not a JSON object.
#   wl_conf_problems [DIR]   print one line per problem in DIR/wheelhouse.json, each saying the
#                            key, what is wrong and how to fix it; return 1 when there is any.
#                            A missing file has none. Unknown top-level keys are problems.
#   wl_repos [DIR]           print the GitHub repositories a Wheelhouse watches, one owner/name per
#                            line: $WHEELHOUSE_REPOS (space-separated) if set, else DIR's own
#                            remote and that of every checkout its AGENTS.md names under "## What it
#                            reaches" as a backticked relative path; return 1 when there are none
#   wl_is_trial_seat DIR C   C has no roster entry but a harness at DIR/harnesses/C/AGENTS.md
#   wl_is_seat ROSTER DIR C  C is in the roster's seats, or is a seat on trial
#   wl_default_humans ROSTER print how many humans the roster marks "default": true
#   wl_has_git_remote        the current git repository has a remote
#   wl_dolt_remote [SECS]    print yes, no, busy or server: whether bd has a Dolt remote; busy when the
#                            check gave up or failed (a bd that can't be reached is not "no"); server in
#                            proxied-server mode, where bd refuses the check and sessions don't sync
#   wl_server_remote [SECS]  print yes, no or busy: whether the Dolt server (proxied-server mode) has a
#                            remote, read from its dolt_remotes table
#   wl_proxied [DIR]         DIR's work graph runs in bd's proxied-server mode (.beads/metadata.json)
#   WL_BD_MIN                the oldest bd the plugin's scripts work with (1.3.0: `bd update --if-assignee`
#                            and `--if-status`, which exit 13 on a stale guard, the claim, ask and close-merged scripts
#                            rest on them); raise it with the first script that needs a newer bd
#   WL_YNR_MIN               the oldest ynr whose relay a Wheelhouse's telemetry rests on (0.6.0: the standing
#                            relay's holder record in `ynr info`, and the attribute-name report in `ynr doctor`)
#   wl_version_ge A B        dotted version A is at least B (numeric parts compared in order; a missing
#                            part is 0, and anything after a part's digits, such as -rc.1, is ignored)
#   wl_born_by ROSTER C      print who births seat C: its seated-by, the dispatcher for a
#                            worker, else the human
#   wl_identity_pinned BACKEND DIR C MEMORY_SH
#                            print yes or no: seat C has a pinned identity in its own memory
#                            (ynm: namespace seat/C, project mount; beads: through MEMORY_SH);
#                            return 1 when memory can't say
#   WL_JQ_MODELS             jq definition: wl_model($vendor) (for each seat:
#                            {seat, harness, vendor, tier, model}: model is the seat's per-vendor override,
#                            else its tier word, which ynh resolves; null when it has neither);
#                            use as: jq "$WL_JQ_MODELS"' ... ' roster.json
#   WL_JQ_WAKERS             jq definitions: wl_desk (the roster's desk seat, the one whose group is
#                            "desk", else whose harness is "."), wl_dispatcher (the first seat whose
#                            role is "dispatcher": found by role, so a renamed one is still found) and
#                            wl_waker($command) (the seat that wakes seat $command, or null: the desk
#                            wakes every seat whose group is not workers, and the dispatcher wakes every
#                            seat whose group is workers, else the desk does, when there is no dispatcher).
#                            The group is "workers" (the code also accepts "worker"). It names no seat.
#                            use as: jq "$WL_JQ_WAKERS"' ... ' roster.json
#
# Time limits, in seconds, each overridable by the environment: WL_BD_SECS (20), WL_YNM_SECS
# (30), WL_YNM_WRITE_SECS (120, a ynm write), WL_GH_SECS (30), WL_YNH_SECS (30), WL_TRUST_SECS (120), WL_YNR_SECS (30), WL_SYNC_SECS (45), WL_ASK_SECS (90). Every outside
# call (bd, gh, ynh, ynr, ynm) in a wheelhouse script goes through limited with one of them. WL_ASK_SECS
# bounds a whole `ask.sh show`, whose reads each wait their turn in the queue (WL_QUEUE_SECS, 60)
# before their WL_BD_SECS (20): the wake (WAKE_ASK_SECS) and the patrol both default to it.

# shellcheck shell=bash

wl_loaded() { :; }

WL_PREFIX="${WL_PREFIX:-}"
# shellcheck disable=SC2034  # the library's interface, read by the scripts that source it
WL_ROSTER_REL=.agents/skills/roster/assets/roster.json
WL_BD_SECS="${WL_BD_SECS:-20}"
# shellcheck disable=SC2034  # read by check.sh, which sources this library
WL_BD_MIN=1.3.0
# shellcheck disable=SC2034  # read by check.sh, which sources this library
WL_YNR_MIN=0.6.0
WL_YNM_SECS="${WL_YNM_SECS:-30}"
# A ynm write (remember, supersede, pin, forget) commits to git notes and took 30.4s measured (ynw-3hxcg), so it
# has its own, longer limit than a read.
WL_YNM_WRITE_SECS="${WL_YNM_WRITE_SECS:-120}"
WL_GH_SECS="${WL_GH_SECS:-30}"
# The one gh call that reads every merge item's pull request for inbox.sh show: well inside WAKE_INBOX_SECS.
WL_INBOX_GH_SECS="${WL_INBOX_GH_SECS:-10}"
WL_YNH_SECS="${WL_YNH_SECS:-30}"
# `ynh trust ls` digests every installed harness and takes about 40s with a full roster: past WL_YNH_SECS.
WL_TRUST_SECS="${WL_TRUST_SECS:-120}"
WL_YNR_SECS="${WL_YNR_SECS:-30}"
WL_SYNC_SECS="${WL_SYNC_SECS:-45}"
WL_ASK_SECS="${WL_ASK_SECS:-90}"

die() { local c=$1; shift; echo "${WL_PREFIX}$*" >&2; exit "$c"; }
need() { command -v "$1" >/dev/null 2>&1 || die 3 "$1 is not installed"; }

# A command that hangs gives up after SECS seconds (macOS has no timeout; perl's alarm does it).
# The command runs in a process group of its own and the whole group is killed on the alarm: a bd
# that has spawned a child would otherwise hold the output pipe open past the limit. The timer
# (perl) sits in a group of its own too, so killing the caller's group (the session-end hook's
# timeout, Ctrl-C) cannot take the timer and leave the command running with no limit: the timer
# outlives the caller and still kills and reaps the command at the alarm. The group
# gets SIGTERM, then SIGKILL after WL_KILL_GRACE seconds (default 2): a bd sync that ignores or is
# stuck past SIGTERM would otherwise be orphaned and keep holding Dolt's lock. Exit 142. The
# command can run SECS plus the grace, so a caller with a hard deadline passes SECS minus it.
limited() {
  local secs="$1"; shift
  if command -v perl >/dev/null 2>&1; then
    WL_KILL_GRACE="${WL_KILL_GRACE:-2}" perl -e 'my $s = shift; my $g = $ENV{WL_KILL_GRACE} + 0;
      setpgrp(0, 0);
      my $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV; exit 127 }
      setpgrp($p, $p);
      $SIG{ALRM} = sub { $SIG{TERM} = "IGNORE"; kill "TERM", -$p;
        select(undef, undef, undef, 0.1) while $g > 0 && ($g -= 0.1) > 0 && !waitpid($p, 1);
        kill "KILL", -$p; waitpid($p, 0); exit 142 };
      alarm $s; waitpid($p, 0); exit(($? & 127) ? 128 + ($? & 127) : $? >> 8)' -- "$secs" "$@"
  else
    [ -n "${WL_WARNED_NO_PERL:-}" ] || echo "wheelhouse-lib: perl is not installed, so '$1' runs with no time limit" >&2
    WL_WARNED_NO_PERL=1
    "$@"
  fi
}

# wl_sleep_jitter SECS: sleeps SECS plus up to a second more, so seats that began together do not
# come back together.
wl_sleep_jitter() { sleep "$(printf '%d.%03d' "$1" $(( RANDOM % 1000 )))"; }

# bd's embedded database lets one process in at a time and makes the rest wait, so seats waking
# together queue inside bd, each read against its own limit, and the last in line is cut off
# (measured: at 10 seats the reads waited up to 42s against a 20s limit). A lock outside the limit
# puts that queue where it belongs: a call waits for its turn first, then runs against its full limit.
#
# The lock is a ledger of generation files in the Wheelhouse's .beads folder (git ignores *.lock
# there): wl-bd.g<12 digits>.lock, and only the highest counts. A generation file holds "held PID"
# or "free" and is whole from the moment it exists: it is written under a private name and linked
# into place with ln, which fails when the name is taken, so taking a generation is one atomic
# step that exactly one caller wins. To take the lock a caller links generation N+1 over a head that
# is free, or held by a process that has gone (or unreadable: nothing here writes one half-made), or
# held for over 2 minutes. To release it links generation N+1 "free". Nobody ever removes or
# renames a lock another may hold: a stale holder is not cleared, it is outvoted by a higher
# generation, so two waiters that both judge a holder gone cannot both win, and no waiter can
# delete a lock that has just been re-taken. Files below the head are removed after a take; the
# head is never removed, so a name that is free to link always has a higher generation above it.
# A caller that linked a generation below the head (it was slow, and the lower ones had gone)
# sees that and does not hold. Needs ln and rm; liveness is the shell's kill -0 and the 2-minute
# age is checked with find where there is one (a stale holder is mostly caught by kill -0 alone).
# The 2-minute age is what keeps a live holder from being outvoted, so a holder must finish inside it:
# wl_retry holds the lock for at most WL_QUEUE_HOLD_MAX (100) seconds however large its limit, and
# limited's kill grace comes on top, so a raised WL_SYNC_SECS or WAKE_SYNC_SECS cannot make two live
# holders. A caller killed between writing its private file (wl-bd.t<pid>.<n>.lock) and removing it
# leaves that file behind: a take removes those older than 2 minutes (a live one lasts milliseconds).
# WL_QUEUE_UNTIL, when set (seconds since the epoch, from date +%s), is the end of a wake-wide queue
# budget: no call waits for its turn past it, and a call that finds it spent goes without the queue.
WL_QUEUE_PREFIX=wl-bd.g
WL_QUEUE_HOLD_MAX="${WL_QUEUE_HOLD_MAX:-100}"

# wl_queue_top DIR: sets WL_QUEUE_TOP to the highest generation (0 when there is none) and
# WL_QUEUE_HEAD to its file.
wl_queue_top() {
  local f n
  WL_QUEUE_TOP=0 WL_QUEUE_HEAD=
  for f in "$1/$WL_QUEUE_PREFIX"*.lock; do
    [ -e "$f" ] || continue
    n=${f##*/"$WL_QUEUE_PREFIX"}; n=${n%.lock}
    case "$n" in '' | *[!0-9]*) continue ;; esac
    n=$(( 10#$n ))
    [ "$n" -gt "$WL_QUEUE_TOP" ] && { WL_QUEUE_TOP=$n; WL_QUEUE_HEAD=$f; }
  done
  return 0
}

# wl_queue_link DIR GEN TEXT: makes generation GEN, holding TEXT, whole. Returns 0 when it made it,
# 1 when the name was taken (someone else won that generation), 2 when it could not (no ln, a
# read-only folder, a filesystem with no hard links): the caller then goes without the queue.
wl_queue_link() {
  local tmp="$1/wl-bd.t${BASHPID:-$$}.$RANDOM$RANDOM.lock" gen rc=0
  gen="$1/$WL_QUEUE_PREFIX$(printf '%012d' "$2").lock"
  printf '%s\n' "$3" >"$tmp" 2>/dev/null || return 2
  ln "$tmp" "$gen" 2>/dev/null || { rc=2; [ ! -e "$gen" ] || rc=1; }
  rm "$tmp" 2>/dev/null
  return "$rc"
}

# wl_proxied [DIR]: 0 when the Wheelhouse at DIR (default WL_QUEUE_DIR, else .) runs bd in
# proxied-server mode (.beads/metadata.json's dolt_mode). There one long-lived Dolt server serves every
# bd call over loopback with no file gate, so calls run side by side and the queue below only puts them
# back in single file (measured: 8 seats at once, a read's worst 2.89s through the queue, 0.47s
# without). bd also refuses `bd sync`, `bd dolt push`, `bd dolt pull` and `bd dolt remote list` there:
# the Wheelhouse's scheduled push goes through the server's dolt_push instead.
wl_proxied() {
  [ "$(jq -r '.dolt_mode // empty' "${1:-${WL_QUEUE_DIR:-.}}/.beads/metadata.json" 2>/dev/null)" = proxied-server ]
}

# wl_queue_enter: waits up to WL_QUEUE_SECS for its turn. 0 when it holds the lock (WL_QUEUE_GEN is
# its generation), 1 when it does not (no queue, or its wait ran out). In proxied-server mode there is
# no queue (wl_proxied).
wl_queue_enter() {
  [ "${WL_QUEUE:-1}" != 0 ] && [ -d "${WL_QUEUE_DIR:-.}/.beads" ] || return 1
  ! wl_proxied || return 1
  local dir="${WL_QUEUE_DIR:-.}/.beads" wait="${WL_QUEUE_SECS:-60}" end state pid me="${BASHPID:-$$}" g f rc left
  case "$wait" in '' | *[!0-9]*) wait=60 ;; esac
  case "${WL_QUEUE_UNTIL:-}" in
    '' | *[!0-9]*) ;;
    *) left=$(( WL_QUEUE_UNTIL - $(date +%s) ))
       [ "$left" -gt 0 ] || return 1
       [ "$left" -ge "$wait" ] || wait=$left ;;
  esac
  end=$(( SECONDS + wait ))
  while :; do
    wl_queue_top "$dir"
    state=free pid=
    [ -z "$WL_QUEUE_HEAD" ] || read -r state pid <"$WL_QUEUE_HEAD" 2>/dev/null
    if [ "$state" = held ]; then
      case "$pid" in '' | *[!0-9]*) state=free ;; esac
      kill -0 "$pid" 2>/dev/null || state=free
      [ -z "$(find "$WL_QUEUE_HEAD" -maxdepth 0 -mmin +2 2>/dev/null)" ] || state=free
    fi
    if [ "$state" != held ]; then
      g=$(( WL_QUEUE_TOP + 1 ))
      wl_queue_link "$dir" "$g" "held $me"; rc=$?
      [ "$rc" -ne 2 ] || return 1
      if [ "$rc" -eq 0 ]; then
        wl_queue_top "$dir"
        if [ "$WL_QUEUE_TOP" -eq "$g" ]; then
          WL_QUEUE_GEN=$g
          for f in "$dir/$WL_QUEUE_PREFIX"*.lock; do [ "$f" = "$WL_QUEUE_HEAD" ] || rm "$f" 2>/dev/null; done
          find "$dir" -maxdepth 1 -name 'wl-bd.t*.lock' -mmin +2 -exec rm {} + 2>/dev/null
          return 0
        fi
      fi
      [ "$SECONDS" -lt "$end" ] || return 1
      continue
    fi
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep "0.$(printf '%03d' $(( 100 + RANDOM % 400 )))"
  done
}
# wl_queue_leave: releases by linking the next generation "free", then removes its own, now below the head.
wl_queue_leave() {
  local dir="${WL_QUEUE_DIR:-.}/.beads" own
  own="$dir/$WL_QUEUE_PREFIX$(printf '%012d' "${WL_QUEUE_GEN:-0}").lock"
  wl_queue_link "$dir" $(( ${WL_QUEUE_GEN:-0} + 1 )) free && rm "$own" 2>/dev/null
  return 0
}

# A call that waited its turn in vain (WL_QUEUE_SECS) runs without the lock: never worse than before.
wl_retry() {
  local secs="$1"; shift
  local deadline tries="${WL_RETRIES:-3}" pause="${WL_RETRY_PAUSE:-1}" n=1 left out rc held=0
  case "$tries" in '' | *[!0-9]*) tries=3 ;; esac
  case "$pause" in '' | *[!0-9]*) pause=1 ;; esac
  # The limit starts when the call has its turn, not while it queues.
  if wl_queue_enter; then
    held=1
    case "$WL_QUEUE_HOLD_MAX" in '' | *[!0-9]*) ;; *) [ "$secs" -le "$WL_QUEUE_HOLD_MAX" ] || secs=$WL_QUEUE_HOLD_MAX ;; esac
  fi
  deadline=$(( SECONDS + secs ))
  while :; do
    left=$(( deadline - SECONDS )); [ "$left" -ge 1 ] || left=1
    out=$(limited "$left" "$@"); rc=$?
    case "$rc" in 0 | 13 | 142) break ;; esac
    [ "$n" -lt "$tries" ] && [ $(( SECONDS + pause * n + 1 )) -lt "$deadline" ] || break
    wl_sleep_jitter $(( pause * n ))
    n=$(( n + 1 ))
  done
  [ "$held" = 0 ] || wl_queue_leave
  printf '%s\n' "$out"
  return "$rc"
}

# Beads' --json output is an array or an object, or {"data": ...} with BD_JSON_ENVELOPE=1.
bd_data() { jq -c '.data? // .'; }
bd_first() { jq -c '(.data? // .) | if type == "array" then .[0] else . end'; }

# The verdict note a reviewer writes on a work bead: "review <sha7> ✅ merge:<method>", or
# "review <sha7> ❌ fixes:<round bead>", or "review <sha7> ❓ decision:<inbox bead>".
# wl_latest_review_note: reads a bead's JSON on stdin and prints its latest such line (the last in its
# notes), or nothing. Other tools' readers (inbox.sh, report.sh) use the same regex in jq.
wl_latest_review_note() {
  jq -r '[(.notes // "") | split("\n")[] | select(test("^review [0-9a-f]{7} (✅|❌|❓)"))] | last // empty' 2>/dev/null
}

# wl_read_bead <id> [secs]: prints the bead as one JSON object. A bead that does not exist is
# "no bead <id>" (exit 1); a bd that timed out, was busy or failed is said to be that, with bd's own
# message (exit 3, the scripts' "a tool it needs failed"; never 2, which means "not a Wheelhouse"), so a busy database is never reported as a missing bead. A busy bd is tried again.
wl_read_bead() {
  local id="$1" secs="${2:-$WL_BD_SECS}" out rc err bead
  wl_capture wl_retry "$secs" bd show "$id" --json; rc=$?
  out=$WL_OUT err=$WL_ERR
  if [ "$rc" = 0 ]; then
    bead=$(bd_first <<<"$out" 2>/dev/null)
    if [ -n "$bead" ] && [ "$bead" != null ]; then printf '%s\n' "$bead"; return 0; fi
    echo "${WL_PREFIX}bd show $id succeeded but printed no bead: ${out:-nothing}" >&2; return 3
  fi
  if [ "$rc" = 142 ]; then
    echo "${WL_PREFIX}bd timed out after ${secs}s reading $id (bd is busy, not 'no bead'): try again" >&2; return 3
  fi
  if grep -qiE 'not found|no issues? found|no issue ' <<<"$out"$'\n'"$err"; then
    echo "${WL_PREFIX}no bead $id" >&2; return 1
  fi
  err=$(printf '%s\n%s\n' "$err" "$out" | sed -n '/[^[:space:]]/{p;q;}')
  echo "${WL_PREFIX}bd failed reading $id (exit $rc, bd may be busy, not 'no bead'): ${err:-no message}: try again" >&2
  return 3
}

wl_valid_command() { [[ "$1" =~ ^[a-z0-9][a-z0-9-]*$ ]]; }

wl_backend() {
  local b=ynm
  if [ -f "${1:-.}/wheelhouse.json" ]; then
    b=$(jq -r '.memory // "ynm"' "${1:-.}/wheelhouse.json" 2>/dev/null) || b=""
  fi
  printf '%s\n' "$b"
  case "$b" in ynm | beads) return 0 ;; *) return 2 ;; esac
}

# wheelhouse.json: every key a Wheelhouse may set, with the default a script gets without it.
# shellcheck disable=SC2016  # jq source, not shell
WL_CONF_DEFAULTS='{"memory":"ynm","tasks":"beads","shared_checkouts":[],"protected_branches":[],"sanctioned_force":[],"conduct_skills":["seat-conduct","worker-conduct"],"budgets":{},"merge_labels":{"merge commit":"merge: merge commit","squash":"merge: squash"},"guards":{"mode":"block","overrides":{}},"patrol_pushes_work":false,"pin_exceptions":{},"wake":"full","seat_wake":{},"refresh_accept":"content","limits":{"sessions":9,"reviewers":3}}'

wl_conf() {
  local key="${1:?key}" file="${2:-.}/wheelhouse.json" cfg="{}"
  jq -e --arg k "$key" 'has($k)' <<<"$WL_CONF_DEFAULTS" >/dev/null || return 2
  if [ -f "$file" ]; then
    cfg=$(jq -c 'if type == "object" then . else error("not an object") end' "$file" 2>/dev/null) || return 1
  fi
  jq -nc --arg k "$key" --argjson d "$WL_CONF_DEFAULTS" --argjson c "$cfg" '
    if $k == "guards" or $k == "limits" then $d[$k] + ($c[$k] // {}) else ($c[$k] // $d[$k]) end'
}

# shellcheck disable=SC2016  # jq source, not shell
WL_JQ_CONF_PROBLEMS='
def strs: type == "array" and all(.[]; type == "string" and length > 0);
def obj($allowed): type == "object" and (keys - $allowed | length == 0);
(["memory","tasks","shared_checkouts","protected_branches","sanctioned_force","conduct_skills","budgets","merge_labels","guards","telemetry","patrol_pushes_work","pin_exceptions","wake","seat_wake","refresh_accept","limits"]) as $known
| ($known | join(", ")) as $list
| (keys[] | select(. as $k | $known | index($k) | not)
    | "\(.): unknown key. Fix: remove it, or spell it as one of: \($list)"),
  (if has("memory") and (.memory | IN("ynm","beads") | not)
    then "memory: must be \"ynm\" or \"beads\". Fix: set it to one of them" else empty end),
  (if has("tasks") and (.tasks != "beads")
    then "tasks: must be \"beads\". Fix: set it to \"beads\"" else empty end),
  (("shared_checkouts","protected_branches") as $k
    | select(has($k) and (.[$k] | strs | not))
    | "\($k): must be a list of non-empty strings. Fix: write it as [\"a\", \"b\"]"),
  (if has("sanctioned_force") and (
      (.sanctioned_force | type) != "array"
      or (.sanctioned_force | any(.[];
           (type == "object" | not)
           or (keys - ["who","on","via"] | length > 0)
           or ((.who | type) != "string") or (.who == "")
           or ((.on | type) != "string") or (.on == "")
           or (has("via") and (((.via | type) != "string") or .via == "")))))
    then "sanctioned_force: must be a list of {\"who\": ..., \"on\": ..., \"via\": ...} with who and on as text and via optional. Fix: give each entry its who and on, and no other keys" else empty end),
  (if has("conduct_skills") and (.conduct_skills | strs | not)
    then "conduct_skills: must be a list of skill names. Fix: write it as [\"seat-conduct\", \"worker-conduct\"]" else empty end),
  (if has("budgets") and (
      (.budgets | type) != "object"
      or (.budgets | any(.[]; (type == "number" | not) or . < 0 or . != floor)))
    then "budgets: must be an object of whole numbers, 0 or more, such as {\"charter_words\": 1715}. Fix: make each value a whole number" else empty end),
  (if has("merge_labels") and (
      (.merge_labels | type) != "object" or (.merge_labels | length) == 0
      or (.merge_labels | any(.[]; (type == "string" | not) or . == "")))
    then "merge_labels: must be an object mapping each merge method to the pull request label that names it, such as {\"squash\": \"merge: squash\"}. Fix: give each method a non-empty label" else empty end),
  (if has("guards") then
     (if (.guards | obj(["mode","overrides"]) | not)
      then "guards: must be an object with only mode and overrides. Fix: remove other keys"
      elif (.guards | has("mode")) and (.guards.mode | IN("block","log") | not)
      then "guards.mode: must be \"block\" or \"log\". Fix: set it to one of them"
      elif (.guards | has("overrides")) and (
             (.guards.overrides | type) != "object"
             or (.guards.overrides | any(.[]; . != "log")))
      then "guards.overrides: must map a guard name to \"log\". Fix: write it as {\"guard-name\": \"log\"}"
      else empty end)
   else empty end),
  (if has("wake") and (.wake | IN("full","brief") | not)
    then "wake: must be \"full\" or \"brief\". Fix: set it to one of them" else empty end),
  (if has("seat_wake") and ((.seat_wake | type) != "object" or (.seat_wake | any(.[]; IN("full","brief") | not)))
    then "seat_wake: must map a seat command to \"full\" or \"brief\". Fix: write it as {\"seat\": \"brief\"}" else empty end),
  (if has("patrol_pushes_work") and ((.patrol_pushes_work | type) != "boolean")
    then "patrol_pushes_work: must be true or false. Fix: set it to true when another process (the patrol) keeps the work graph'"'"'s remote current, else remove it" else empty end),
  (if has("refresh_accept") and (.refresh_accept | IN("content","all") | not)
    then "refresh_accept: must be \"content\" or \"all\". Fix: set it to one of them, or remove it" else empty end),
  (if has("pin_exceptions") and (
      (.pin_exceptions | type) != "object"
      or (.pin_exceptions | to_entries | any(.[];
           (.key | test("^[^/]+/[^/]+$") | not)
           or (.value | obj(["prefix","from"]) | not)
           or ((.value.from | type) != "string")
           or (.value.from | test("^[0-9]+\\.[0-9]+\\.[0-9]+$") | not)
           or (.value | has("prefix") and ((.prefix | type) != "string")))))
    then "pin_exceptions: must map each repository (owner/name) to {\"from\": \"X.Y.Z\"} and optionally \"prefix\" (the release tag family, such as \"v\" or \"@scope/name@\"; default \"v\"), and no other keys. Fix: write it as {\"owner/name\": {\"from\": \"0.6.0\"}}" else empty end),
  (if has("limits") and (
      (.limits | obj(["sessions","reviewers"]) | not)
      or (.limits | to_entries | any(.[]; .value | (type != "number") or . < 1 or . != floor)))
    then "limits: must be an object with sessions (the most live sessions of this Wheelhouse) and optionally reviewers (the most reviewer sessions), each a whole number above 0. Fix: write it as {\"sessions\": 9, \"reviewers\": 3}" else empty end),
  (if has("telemetry") and (
      (.telemetry | obj(["relay_port","spool","key_file"]) | not)
      or ((.telemetry.relay_port | type) != "number")
      or (.telemetry.relay_port != (.telemetry.relay_port | floor))
      or (.telemetry.relay_port < 1024) or (.telemetry.relay_port > 65535)
      or (.telemetry | has("spool") and (((.spool | type) != "string") or .spool == ""))
      or (.telemetry | has("key_file") and (((.key_file | type) != "string") or .key_file == "")))
    then "telemetry: must be an object with relay_port (a whole number, 1024 to 65535) and optionally spool and key_file (paths as text), and no other keys. Fix: run telemetry.sh init again, or correct the values" else empty end)
'

wl_conf_problems() {
  local file="${1:-.}/wheelhouse.json" out
  [ -f "$file" ] || return 0
  jq -e 'type == "object"' "$file" >/dev/null 2>&1 || { echo "wheelhouse.json: not a JSON object. Fix: make it a JSON object such as {\"memory\": \"ynm\"}"; return 1; }
  out=$(jq -r "$WL_JQ_CONF_PROBLEMS" "$file") || { echo "wheelhouse.json: could not be checked"; return 1; }
  [ -z "$out" ] && return 0
  printf '%s\n' "$out"; return 1
}

# owner/name of a checkout's GitHub remote, or nothing.
wl_gh_name() {
  git -C "$1" remote get-url origin 2>/dev/null |
    sed -nE 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/]+/[^/]+)$#\2#p' |
    sed -E 's#\.git$##'
}

wl_repos() {
  local dir="${1:-.}" found="" name path r
  if [ -n "${WHEELHOUSE_REPOS:-}" ]; then
    for r in $WHEELHOUSE_REPOS; do printf '%s\n' "$r"; done
    return 0
  fi
  [ -f "$dir/AGENTS.md" ] || return 1
  name=$(wl_gh_name "$dir")
  [ -z "$name" ] || found+="$name"$'\n'
  while IFS= read -r path; do
    name=$(wl_gh_name "$dir/$path")
    [ -z "$name" ] || found+="$name"$'\n'
  done < <(awk '/^## /{on = ($0 ~ /^## What it reaches/)} on' "$dir/AGENTS.md" | grep -oE '`\.\.?/[^`]+`' | tr -d '`')
  [ -n "$found" ] || return 1
  printf '%s' "$found"
}

# wl_wake_mode SEAT [DIR]: how SEAT wakes, "full" (the wake prints memory) or "brief" (ynm's session-start
# hook prints it, and the wake prints work only). wheelhouse.json's seat_wake.SEAT, else its wake, else full.
# With Beads memory there is no ynm brief, so always full.
wl_wake_mode() {
  local dir="${2:-.}" mode
  [ "$(wl_backend "$dir" 2>/dev/null)" = ynm ] && [ -f "$dir/wheelhouse.json" ] || { echo full; return 0; }
  mode=$(jq -r --arg s "$1" '(.seat_wake? // {})[$s]? // .wake // "full"' "$dir/wheelhouse.json" 2>/dev/null) || mode=full
  [ "$mode" = brief ] && echo brief || echo full
}
wl_is_trial_seat() { [ -f "$1/harnesses/$2/AGENTS.md" ]; }

wl_is_seat() {
  jq -e --arg c "$3" '.seats | any(.command == $c)' "$1" >/dev/null 2>&1 && return 0
  wl_is_trial_seat "$2" "$3"
}

wl_default_humans() { jq '[(.humans // [])[] | select(.default == true)] | length' "$1"; }

# wl_capture <command...>: runs it with no temp file. Its stdout lands in WL_OUT, its stderr in
# WL_ERR (the first 300 characters), and the return is its exit code. Stdout goes out through fd 3,
# stderr is captured by the inner substitution, and both come back in one string: stdout, then
# stderr, then its length and the exit code in three digits each. It is split by position, never
# with a ${var#pattern} or ${var%pattern}: bash 3.2 (macOS) takes quadratic time for those, even
# for a literal one.
# shellcheck disable=SC2034  # WL_OUT and WL_ERR are for the caller
wl_capture() {
  local res rc end len
  res=$({ e=$("$@" 2>&1 1>&3 3>&-); r=$?; } 3>&1; e=${e:0:300}; printf '%s%3d%3d' "$e" "${#e}" "$r")
  end=$(( ${#res} - 6 ))
  len=$(( ${res:end:3} ))
  rc=$(( ${res:end+3} ))
  end=$(( end - len ))
  WL_ERR=${res:end:len}
  # One trailing newline of stdout is dropped, as callers expect.
  [ "$end" -eq 0 ] || [ "${res:end-1:1}" != $'\n' ] || end=$(( end - 1 ))
  WL_OUT=${res:0:end}
  # limited exits 142 when it kills a call at its limit; the call prints nothing then, so name the timeout.
  if [ "$rc" = 142 ]; then WL_ERR="timed out: the call hit its time limit${WL_ERR:+ ($WL_ERR)}"; fi
  return "$rc"
}

wl_has_git_remote() { git remote 2>/dev/null | grep -q .; }

# wl_dolt_remote [SECS]: yes, no or busy (the check gave up or failed: never read as "no"). In
# proxied-server mode it prints "server" and runs no bd call, because bd refuses the check there: the
# session does not sync the work graph, the Wheelhouse's scheduled push carries it (wl_proxied).
wl_dolt_remote() {
  local out rc
  if wl_proxied .; then echo server; return 0; fi
  out=$(wl_retry "${1:-$WL_SYNC_SECS}" bd dolt remote list --json 2>/dev/null); rc=$?
  if [ "$rc" != 0 ]; then echo busy
  elif bd_data <<<"$out" 2>/dev/null | jq -e 'length > 0' >/dev/null 2>&1; then echo yes
  else echo no; fi
}

# wl_server_remote [SECS]: yes, no or busy, from the Dolt server's dolt_remotes table (the way to read
# the remote in proxied-server mode, where bd refuses `bd dolt remote list`).
wl_server_remote() {
  local out n
  out=$(limited "${1:-$WL_SYNC_SECS}" bd sql --json "select count(*) as n from dolt_remotes" 2>/dev/null) || { echo busy; return 0; }
  n=$(jq -r '(.data? // .) | .[0].n // empty' <<<"$out" 2>/dev/null)
  case "$n" in '' | *[!0-9]*) echo busy ;; 0) echo no ;; *) echo yes ;; esac
}

wl_version_ge() {
  local -a a b
  local i x y
  IFS=. read -ra a <<<"$1"
  IFS=. read -ra b <<<"$2"
  for i in 0 1 2; do
    x=${a[i]:-0}; y=${b[i]:-0}
    x=${x%%[!0-9]*}; y=${y%%[!0-9]*}
    x=${x:-0}; y=${y:-0}
    [ "$((10#$x))" -gt "$((10#$y))" ] && return 0
    [ "$((10#$x))" -lt "$((10#$y))" ] && return 1
  done
  return 0
}

# Memory names. Every ynm namespace of a Wheelhouse is built by wl_namespace, from the Wheelhouse's
# name: the desk manifest's labels.wheelhouse, never its "name" (that is the desk's seat name). ynm
# matches a namespace by prefix, so the name sits under wheelhouse/: <name>/seat/x would load with <name>.
#   wl_wheelhouse <root>                       print the name; 1, with why on stderr, when there is none
#   wl_namespace <name> seat|human <command>   wheelhouse/<name>/seat|human/<command>
#   wl_namespace <name> shared|roadmap         wheelhouse/<name>/shared|roadmap
#   wl_old_namespace <name> <kind> [command]   what the same notes were called before wheelhouse 0.6.0
wl_wheelhouse() {
  local manifest="$1/.agents/harness/plugin.json" name
  name=$(jq -r '(.labels.wheelhouse)? // empty | strings' "$manifest" 2>/dev/null)
  if ! [[ "$name" =~ ^[a-z0-9][a-z0-9._-]*$ ]]; then
    echo "the Wheelhouse has no usable name: set \"labels\": {\"wheelhouse\": \"<name>\"} (lowercase letters, digits, . _ -) in $manifest, which every memory name is built from" >&2
    return 1
  fi
  printf '%s\n' "$name"
}
wl_namespace() {
  case "$2" in
    seat | human) printf 'wheelhouse/%s/%s/%s\n' "$1" "$2" "$3" ;;
    shared | roadmap) printf 'wheelhouse/%s/%s\n' "$1" "$2" ;;
    *) return 1 ;;
  esac
}
wl_old_namespace() {
  case "$2" in
    seat | human) printf '%s/%s\n' "$2" "$3" ;;
    shared) printf '%s\n' "$1" ;;
    roadmap) echo roadmap ;;
    *) return 1 ;;
  esac
}

wl_born_by() {
  jq -r --arg s "$2" '
    (.seats[]? | select(.command == $s)) as $e
    | $e["seated-by"] // (if $e.group == "workers" then "the dispatcher" else "the human" end)' "$1" 2>/dev/null | head -1
}

wl_identity_pinned() {
  local found
  case "$1" in
    beads)
      found=$(bash "${4:?memory.sh path}" recall --dir "$2" --seat "$3" --kind identity --limit 1 2>/dev/null) || return 1
      jq -e 'length > 0' >/dev/null 2>&1 <<<"$found" && echo yes || echo no ;;
    ynm)
      local wname ns
      wname=$(wl_wheelhouse "$2" 2>/dev/null) || return 1
      for ns in "$(wl_namespace "$wname" seat "$3")" "$(wl_old_namespace "$wname" seat "$3")"; do
        found=$(cd "$2" && limited "$WL_YNM_SECS" ynm recall --mount project --namespace "$ns" --tags identity --json 2>/dev/null) || return 1
        if jq -e --arg ns "$ns" '[.[]? | select(.namespace == $ns and .pinned == true)] | length > 0' >/dev/null 2>&1 <<<"$found"; then
          echo yes
          return 0
        fi
      done
      echo no ;;
    *) return 1 ;;
  esac
}

# shellcheck disable=SC2016,SC2034  # jq source, not shell; read by the scripts that source it
WL_JQ_MODELS='
def wl_model($vendor): . as $root | .seats[]? | . as $s
  | ($s.model // ($root.models.groups // {})[$s.group]) as $tier
  | {seat: $s.command, harness: $s.harness, vendor: $vendor, tier: $tier,
     model: ($s.models[$vendor] // $tier)};
'

# shellcheck disable=SC2016,SC2034  # jq source, not shell; read by the scripts that source it
WL_JQ_WAKERS='
def wl_isworker: (.group == "worker" or .group == "workers");
def wl_desk: ([.seats[]? | select(.group == "desk")][0]) // ([.seats[]? | select(.harness == ".")][0]);
def wl_dispatcher: [.seats[]? | select(.role == "dispatcher")][0];
def wl_waker($cmd): . as $r
  | ([.seats[]? | select(.command == $cmd)][0]) as $s
  | if $s == null or ($s.group == "desk") then null
    elif ($s | wl_isworker) then (($r | wl_dispatcher) // ($r | wl_desk))
    else ($r | wl_desk) end
  | if . != null and .command == $cmd then null else . end;
'
