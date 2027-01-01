#!/usr/bin/env bash
# Seat-to-seat asks: how one seat asks another for something, in the work graph,
# so the ask is recorded, shown at the answering seat's wake and can be flagged
# when it is left unanswered. It sits beside inbox.sh, which stays about humans.
#
# An ask is a bead labelled `ask` plus one kind label, `ask:<kind>`:
#
#   question  something the asker needs to know. Assigned to the seat that
#             answers it; blocks the asker's bead when --blocks says so.
#   request   something the asker needs done. Same shape as a question.
#   return    a bead a seat hands back (outside its charter, unclear, unsafe).
#             It is the bead itself, re-assigned to the desk: no new bead.
#   report    something the desk should read, which needs no answer. It is no bead:
#             a ynm memory in the desk's namespace (kind report, tagged with the bead
#             it concerns), written through memory.sh as inbox.sh note writes a
#             human's. The desk's wake shows it and retires it once relayed. A
#             report bead made before this stays an ask until the desk closes it.
#
# The desk is the roster's seat in the `desk` group; its command is the
# Wheelhouse's name. `--to desk` (or its command) means it.
#
#   open      creates the ask, as the asking seat, and prints the session address
#             of the seat that answers it, for the asking seat to nudge.
#   answer    the answering seat comments the answer and re-assigns the ask to
#             the seat that asked, who closes it (which unblocks its bead).
#   return    comments why, releases the seat's claim on a bead and re-assigns it
#             to the desk, labelled ask and ask:return.
#             It replaces any other kind label, so a returned ask is only a return.
#   show      the open asks for a seat, or every seat's with --all.
#
# Run it from the Wheelhouse repository's root, or pass --dir.
# Output: JSON on stdout; diagnostics on stderr.
# Exit codes: 0 done, 1 bad args or refused, 2 not a Wheelhouse, 3 a tool it needs
# (jq, bd) is missing or failed. Every bd call is bounded (ASK_BD_TIMEOUT seconds,
# default 20). show exits 3 when a read failed, and still prints what it could read,
# with what failed in errors.
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: ask.sh open --to <seat|desk> --kind question|request|report --title <title> --from <seat>
                   [--blocks <bead>] [--repo <repo>] [--description <text>] [--priority 0-4]
                   [--bead <bead>]  (report only)
       ask.sh answer <ask> --text <answer> --from <seat>
       ask.sh return <bead> --reason <text> --from <seat>
       ask.sh show [--seat <command>] [--all] [--older-than <duration>] [--no-reports]

Common: --dir <wheelhouse repo> (default: the current directory).
--from defaults to $BEADS_ACTOR; every command that changes the graph needs it, as a
seat in the roster or a seat on trial (harnesses/<command>/AGENTS.md on this branch).

open      Creates a bead labelled ask and ask:<kind>, assigned to --to (a seat's command,
          or desk), created as --from. --blocks makes the given bead wait on this one
          (a question or request only), and --repo labels it repo:<repo>; without --repo it
          takes the repo: label of the --blocks bead. A report is no bead: it is a ynm memory
          in the desk's namespace (kind report; the title, then the description), tagged with
          --bead, the bead it concerns, and --repo. --to defaults to the desk, and another seat,
          --blocks or --priority is refused. It prints {id (the memory's), to, askedBy, kind,
          bead, repo, store: memory}; there is no session to nudge. The desk's wake lists it,
          and the desk retires it with memory.sh forget once relayed. A question or request needs --to, which may not be --from.
          Prints {id, to, askedBy, kind, blocks, repo, session, nudge}. session is the
          address of the seat that answers it: its live interactive session's ynh:<uuid>
          from `ynh ps` (empty when it has none, even with a headless run live), or
          <wheelhouse>-<command> (just <wheelhouse> for the desk) only where `ynh ps` is
          unavailable. Nudge interactive sessions only: where the vendor can message one
          (Claude's SendMessage), send it one line and, if that fails or there is none, say
          so on the ask. A message to a headless run is held for approval and not delivered.
          A delegate_to_<seat> task is not a nudge: queued, it waits, and with no live session
          it starts a headless run. A seat with that call still messages a live interactive
          target. The script cannot send the line, a tool of the agent, not of the shell.
          A delegated run (YNH_DELEGATION_RECORD is set) sends no message at all: its nudge
          line says to name the ask in its final report.
answer    Comments --text on the ask and re-assigns it to its asker (the bead's creator).
          Only the seat the ask is assigned to answers it, and only a question or request.
          The asker reads the answer at its next wake, under "Waiting for you", and closes
          the ask. Prints {id, answeredBy, to}.
return    Comments --reason on the bead, releases --from's claim on it (status open) and
          re-assigns it to the desk, labelled ask and ask:return, and drops any other
          kind label (ask:question, ask:request), so the desk sees a return. No new bead is made. The
          seat must hold the bead (be its assignee); a report and the desk's own beads are
          refused. Prints {id, returnedBy, to}.
show      Prints {seat, all, olderThanSeconds, count, asks: [{id, title, kind, askedBy,
          assignee, answered, createdAt, ageSeconds, age, priority, blocks}], errors}, oldest
          first, and reports: [{id, title, text, askedBy, bead, at}], the desk's unread
          report memories (shown for --all, and for the desk's own --seat). By default the
          open asks assigned to --seat (default: $BEADS_ACTOR); --all for every seat's. answered is true for a question or request the answering seat
          has handed back to its asker. --older-than keeps asks at least that old (a number
          and one of s, m, h or d: 30m, 24h, 2d). A read that fails is never an empty list:
          errors says what failed and show exits 3. --no-reports leaves the desk's reports out and
          does not read ynm at all, for a caller that wants only the asks (the patrol's ages).
USAGE
}

[ $# -gt 0 ] || { usage >&2; exit 1; }
cmd="$1"; shift
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
case "$cmd" in
  open | answer | return | show) ;;
  --help | -h) usage; exit 0 ;;
  *) echo "unknown command: $cmd" >&2; usage >&2; exit 1 ;;
esac

dir="."
to=""; kind=""; title=""; from="${BEADS_ACTOR:-}"; blocks=""; repo=""; description=""; priority=""
text=""; reason=""; seat=""; all=0; older=""; id=""; aboutbead=""; noreports=0
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --all) all=1; shift ;;
    --no-reports) noreports=1; shift ;;
    --dir | --to | --kind | --title | --from | --blocks | --repo | --description | --priority | --text | --reason | --seat | --older-than | --bead)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      v="$2"
      case "$1" in
        --dir) dir="$v" ;; --to) to="$v" ;; --kind) kind="$v" ;; --title) title="$v" ;; --from) from="$v" ;;
        --blocks) blocks="$v" ;; --repo) repo="$v" ;; --description) description="$v" ;; --priority) priority="$v" ;;
        --bead) aboutbead="$v" ;; --text) text="$v" ;; --reason) reason="$v" ;; --seat) seat="$v" ;; --older-than) older="$v" ;;
      esac
      shift 2 ;;
    -*) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
    *)
      # answer and return take the bead bare: ask.sh answer <ask> --text <answer>
      if { [ "$cmd" = answer ] || [ "$cmd" = return ]; } && [ -z "$id" ]; then id="$1"; shift
      else echo "unknown argument: $1" >&2; usage >&2; exit 1; fi ;;
  esac
done

need jq
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || die 2 "not a Wheelhouse (no $roster)"
need bd
cd "$dir" || exit 2
roster=$WL_ROSTER_REL

# Every bd call is bounded, so a stuck database can't hold a seat (limited kills bd's process
# group and exits 142). ASK_BD_TIMEOUT sets the limit.
bd_secs="${ASK_BD_TIMEOUT:-$WL_BD_SECS}"
case "$bd_secs" in '' | *[!0-9]*) bd_secs=20 ;; esac
bdb() { limited "$bd_secs" bd "$@"; }
# show's reads wait their turn and try a busy bd again, as the wake's do (wl_retry).
bdr() { wl_retry "$bd_secs" bd "$@"; }

# The desk: the roster's one seat in the desk group. Its command is the Wheelhouse's name.
desk=$(jq -r '[.seats[] | select(.group == "desk")][0].command // empty' "$roster")
[ -n "$desk" ] || die 1 "the roster has no seat in the desk group"

# A seat is in the roster, or is on trial: its harness is on the checked-out branch and it
# has no roster entry until the trial ends. wake.sh, inbox.sh and the doctor agree.
is_seat() { wl_valid_command "$1" && wl_is_seat "$roster" . "$1"; }
check_from() {
  [ -n "$from" ] || die 1 "say which seat is acting: --from <seat>, or set BEADS_ACTOR"
  is_seat "$from" || die 1 "$from is not a seat in the roster, and there is no harnesses/$from/AGENTS.md here (a seat on trial has one on its branch)"
}

# A seat's session address: the ynh address (ynh:<uuid>) of its live interactive session, found in
# `ynh ps` by its harness (local--<command>, or <source>--<command>). A headless run (a delegate or a
# one-shot) is no address: a message to it is held for approval and not delivered. Prints
# "<address>|<true when only headless runs are live>"; the address is empty when `ynh ps` works and no
# interactive session is live. Only where `ynh ps` is unavailable (not installed, failing or
# unreadable) it falls back to <wheelhouse>-<command>, the desk just <wheelhouse>, a name a session
# only has when it was launched with that name.
session_of() {
  local fallback ps addr
  if [ "$1" = "$desk" ]; then fallback="$desk"; else fallback="$desk-$1"; fi
  ps=$(limited 10 ynh ps --json 2>/dev/null) || { echo "$fallback|false"; return; }
  addr=$(jq -r --arg c "$1" '
    [(.sessions // [])[] | select(.status == "live" and ((.harness // "") | test("(^|--)" + $c + "$")))]
    | (map(select(.mode == "interactive"))[0].address // "") as $a
    | "\($a)|\($a == "" and length > 0)"' <<<"$ps" 2>/dev/null) || { echo "$fallback|false"; return; }
  # `ynh ps` that printed nothing is unreadable too.
  echo "${addr:-$fallback|false}"
}

# Reads a bead as one JSON object, or refuses: a missing bead and a bd that failed or is busy are told apart.
read_bead() {
  wl_read_bead "$1" "$bd_secs" || exit $?
}

case "$cmd" in
  open)
    [ -n "$title" ] || die 1 "open needs --title"
    case "$kind" in
      question | request | report) ;;
      *) die 1 "open needs --kind question, request or report (a return is made with ask.sh return)" ;;
    esac
    check_from
    priority="${priority#[Pp]}"
    case "$priority" in "" | 0 | 1 | 2 | 3 | 4) ;; *) die 1 "--priority must be 0 to 4 (0 highest)" ;; esac
    if [ "$to" = desk ]; then to="$desk"; fi
    if [ -z "$to" ]; then
      [ "$kind" = report ] || die 1 "a $kind needs --to: the seat that answers it (or desk, when you don't know who should)"
      to="$desk"
    fi
    wl_valid_command "$to" || die 1 "$to is not a seat's command: use a seat's command in lowercase, or desk"
    jq -e --arg c "$to" '.humans // [] | any(.command == $c)' "$roster" >/dev/null &&
      die 1 "$to is a human, not a seat: ask a human with inbox.sh assign"
    is_seat "$to" || die 1 "$to is not a seat in the roster, and there is no harnesses/$to/AGENTS.md here"
    [ "$to" != "$from" ] || die 1 "an ask to yourself is no ask: address the seat that answers it"
    if [ "$kind" = report ]; then
      [ "$to" = "$desk" ] || die 1 "a report goes to the desk ($desk), not to $to"
      [ -z "$blocks" ] || die 1 "a report blocks nothing: leave out --blocks"
      [ -z "$priority" ] || die 1 "a report is a note, not a bead: it has no priority"
    elif [ -n "$aboutbead" ]; then
      die 1 "--bead tags a report with the bead it concerns: a $kind uses --blocks"
    fi
    repo="${repo#repo:}"
    if [ -n "$repo" ] && ! [[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
      die 1 "$repo is not a repository name: one name, of letters, digits, '.', '_' and '-'"
    fi
    if [ "$kind" = report ]; then
      # A report is a memory, never a bead: the cheapest record for a fact the desk reads once.
      if [ -n "$aboutbead" ] && ! [[ "$aboutbead" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then die 1 "$aboutbead is not a bead id"; fi
      body="$title"
      [ -z "$description" ] || body="$title"$'\n\n'"$description"
      [ -z "$aboutbead" ] || body="$body"$'\n\n'"Bead: $aboutbead"
      [ -z "$repo" ] || body="$body"$'\n'"Repository: $repo"
      memsh="$here/memory.sh"
      [ -f "$memsh" ] || memsh="$here/../../work-graph/scripts/memory.sh"
      [ -f "$memsh" ] || die 3 "memory.sh not found beside $0 or in the work-graph skill"
      margs=(remember --dir . --actor "$from" --kind report --seat "$to" --text "$body")
      [ -z "$aboutbead" ] || margs+=(--bead "$aboutbead")
      out=$(bash "$memsh" "${margs[@]}" 2>&1) || die 3 "memory.sh remember failed: $out"
      memid=$(jq -r '.id // empty' <<<"$out" 2>/dev/null)
      [ -n "$memid" ] || die 3 "memory.sh printed no memory id: $out"
      jq -n --arg id "$memid" --arg to "$to" --arg from "$from" --arg bead "$aboutbead" --arg repo "$repo" \
        '{id: $id, to: $to, askedBy: $from, kind: "report", blocks: null,
          bead: (if $bead == "" then null else $bead end),
          repo: (if $repo == "" then null else $repo end), store: "memory",
          nudge: "A report is a note the desk reads at its next wake; there is no session to nudge."}'
      exit 0
    fi
    if [ -n "$blocks" ]; then
      bead=$(read_bead "$blocks") || exit $?
      [ -n "$repo" ] || repo=$(jq -r '[(.labels // [])[] | select(startswith("repo:"))][0] // "" | ltrimstr("repo:")' <<<"$bead")
    fi
    # --title, never positional, so a title starting with "-" is not a flag. One name per
    # --labels: bd reads commas as more labels.
    args=(create --title "$title" --actor "$from" --assignee "$to" --labels ask --labels "ask:$kind")
    [ -n "$repo" ] && args+=(--labels "repo:$repo")
    [ -n "$description" ] && args+=(--description "$description")
    [ -n "$priority" ] && args+=(--priority "$priority")
    [ -n "$blocks" ] && args+=(--deps "blocks:$blocks")
    out=$(bdb "${args[@]}" --json 2>&1) || die 3 "bd create failed: $out"
    newid=$(bd_first <<<"$out" 2>/dev/null | jq -r '.id // empty' 2>/dev/null)
    [ -n "$newid" ] || die 3 "bd create printed no id: $out"
    found=$(session_of "$to")
    addr=${found%|*}
    headless=${found##*|}
    delegated=false
    [ -z "${YNH_DELEGATION_RECORD:-}" ] || delegated=true
    jq -n --argjson delegated "$delegated" --argjson headless "$headless" --arg id "$newid" --arg to "$to" --arg from "$from" --arg kind "$kind" --arg blocks "$blocks" --arg repo "$repo" --arg session "$addr" \
      '{id: $id, to: $to, askedBy: $from, kind: $kind,
        blocks: (if $blocks == "" then null else $blocks end),
        repo: (if $repo == "" then null else $repo end),
        session: $session,
        nudge: (if $delegated then "This run is delegated, so send no message: it would be held and not delivered. Ask \($id) is recorded; name it in your final report."
          else ((if $session != "" then "Nudge interactive sessions only: if the vendor can message one (Claude: SendMessage), send \($session) one line saying ask \($id) is waiting; if the send fails, comment that on the ask. Where it can'"'"'t, the check-in rule (ask.sh show at each natural break) is how \($to) finds it."
          else (if $headless then "\($to) has only a headless run live, and a message to it is held for approval and not delivered, so don'"'"'t send one"
            else "\($to) has no live session, so there is nothing to nudge" end)
            + ": comment that on the ask; the check-in rule (ask.sh show at each natural break) is how \($to) finds it at its next wake." end)
          + " A delegate_to_<seat> task is not a nudge: queued, it waits, and with no live session it starts a headless run.") end)}'
    ;;

  answer)
    [ -n "$id" ] || die 1 "answer needs the ask: ask.sh answer <ask> --text <answer>"
    [ -n "$text" ] || die 1 "answer needs --text: the answer, as the comment on the ask"
    check_from
    bead=$(read_bead "$id") || exit $?
    jq -e '(.labels // []) | index("ask")' <<<"$bead" >/dev/null || die 1 "$id is not an ask (no ask label)"
    akind=$(jq -r '[(.labels // [])[] | select(startswith("ask:")) | ltrimstr("ask:")][0] // ""' <<<"$bead")
    case "$akind" in
      question | request) ;;
      return) die 1 "$id is a returned bead: the desk re-routes it, nothing is answered" ;;
      report) die 1 "$id is a report: it needs no answer, and the desk retires it once read" ;;
      *) die 1 "$id has no ask kind (ask:question or ask:request)" ;;
    esac
    [ "$(jq -r '.status // ""' <<<"$bead")" != closed ] || die 1 "$id is already closed"
    holder=$(jq -r '.assignee // ""' <<<"$bead")
    [ "$holder" = "$from" ] || die 1 "$id is assigned to ${holder:-no one}, not to $from: only the seat an ask is assigned to answers it"
    asker=$(jq -r '.created_by // ""' <<<"$bead")
    [ -n "$asker" ] || die 1 "$id records no asker (created_by), so there is no one to hand the answer back to"
    [ "$asker" != "$from" ] || die 1 "$id was asked by $from itself: there is no one to hand the answer to"
    res=$(bdb comments add "$id" "$text" --actor "$from" 2>&1) || die 3 "bd comments add failed: $res"
    res=$(bdb update "$id" --assignee "$asker" --actor "$from" --if-assignee "$from" 2>&1) || die 3 "bd update failed (the answer is commented, the ask is not yet re-assigned): $res"
    jq -n --arg id "$id" --arg from "$from" --arg to "$asker" '{id: $id, answeredBy: $from, to: $to}'
    ;;

  return)
    [ -n "$id" ] || die 1 "return needs the bead: ask.sh return <bead> --reason <text>"
    [ -n "$reason" ] || die 1 "return needs --reason: why the bead is going back"
    check_from
    [ "$from" != "$desk" ] || die 1 "$from is the desk: it has no one to return a bead to"
    bead=$(read_bead "$id") || exit $?
    [ "$(jq -r '.status // ""' <<<"$bead")" != closed ] || die 1 "$id is already closed"
    jq -e '(.labels // []) | index("ask:report")' <<<"$bead" >/dev/null && die 1 "$id is a report: it is closed by the desk, not returned"
    holder=$(jq -r '.assignee // ""' <<<"$bead")
    [ "$holder" = "$from" ] || die 1 "$id is assigned to ${holder:-no one}, not to $from: only the seat that holds a bead returns it"
    res=$(bdb comments add "$id" "Returned to the desk by $from: $reason" --actor "$from" 2>&1) || die 3 "bd comments add failed: $res"
    # A returned bead carries ask:return and no other kind, so the desk sees a return to route, not
    # a request addressed to it that it could "answer" back to the original asker.
    uargs=(update "$id" --status open --assignee "$desk" --add-label ask --add-label ask:return --actor "$from" --if-assignee "$from")
    while IFS= read -r old; do
      [ -n "$old" ] && uargs+=(--remove-label "$old")
    done < <(jq -r '(.labels // [])[] | select(startswith("ask:") and . != "ask:return")' <<<"$bead")
    res=$(bdb "${uargs[@]}" 2>&1) ||
      die 3 "bd update failed (the reason is commented, the bead is not yet re-assigned): $res"
    jq -n --arg id "$id" --arg from "$from" --arg to "$desk" '{id: $id, returnedBy: $from, to: $to}'
    ;;

  show)
    secs=""
    if [ -n "$older" ]; then
      [[ "$older" =~ ^([0-9]+)([smhd])$ ]] || die 1 "--older-than is a number and s, m, h or d: 30m, 24h, 2d"
      n="${BASH_REMATCH[1]}"
      case "${BASH_REMATCH[2]}" in s) secs=$n ;; m) secs=$((n * 60)) ;; h) secs=$((n * 3600)) ;; d) secs=$((n * 86400)) ;; esac
    fi
    if [ "$all" = 1 ]; then
      [ -z "$seat" ] || die 1 "--all and --seat say opposite things: use one"
    else
      [ -n "$seat" ] || seat="$from"
      [ -n "$seat" ] || die 1 "say whose asks to show: --seat <command>, --all, or set BEADS_ACTOR"
      wl_valid_command "$seat" || die 1 "$seat is not a seat's command"
    fi
    errors='[]'
    failed() { errors=$(jq -c --arg e "$1" 'if index($e) then . else . + [$e] end' <<<"$errors"); }
    largs=(list --label ask --status "open,in_progress,blocked" --limit 0 --json)
    [ "$all" = 1 ] || largs+=(--assignee "$seat")
    # Once bd has failed or timed out, bd is not called again: a hung database would otherwise cost
    # one wait per call, and the desk's wake and the patrol both run show --all. bdfail marks it.
    bdfail=0
    # why <what> <rc>: the first line bd said, or that it ran out of time.
    why() {
      if [ "$2" = 142 ]; then echo "$1 timed out after ${bd_secs}s"
      else
        local m; m=$(printf '%s\n' "$WL_ERR" | head -1)
        echo "$1 failed: ${m:-no readable output}"
      fi
    }
    asks='[]'
    wl_capture bdr "${largs[@]}"; rc=$?; out=$WL_OUT
    if [ "$rc" != 0 ]; then
      failed "$(why "bd list" "$rc")"; bdfail=1
    elif asks=$(bd_data <<<"$out" 2>/dev/null | jq -c 'if type == "array" then . else error("not a list") end' 2>/dev/null) && [ -n "$asks" ]; then :; else
      failed "bd list printed nothing readable"; bdfail=1; asks='[]'
    fi
    now="${ASK_NOW:-$(date +%s)}"
    case "$now" in '' | *[!0-9]*) now=$(date +%s) ;; esac
    rows=$(jq -c --argjson now "$now" '
      def age: (.created_at // "") as $c
        | (try ($c | sub("\\.[0-9]+"; "") | sub("[+-]00:?00$"; "Z") | fromdateiso8601) catch null) as $t
        | if $t == null then null else ($now - $t) end;
      def human: if . == null then null elif . < 3600 then "\(. / 60 | floor)m" elif . < 172800 then "\(. / 3600 | floor)h" else "\(. / 86400 | floor)d" end;
      map(select((.status // "") != "closed")
        | (age) as $a
        | ([(.labels // [])[] | select(startswith("ask:")) | ltrimstr("ask:")]) as $ks
        | (if ($ks | index("return")) then "return" else ($ks[0] // null) end) as $k
        | {id, title, kind: $k, askedBy: (.created_by // null), assignee: (.assignee // null),
           answered: (($k == "question" or $k == "request") and (.assignee // "") == (.created_by // "-")),
           createdAt: (.created_at // null), ageSeconds: $a, age: ($a | human), priority: (.priority // null),
           dependents: (.dependent_count // null)})
      | sort_by(-(.ageSeconds // -1))' <<<"$asks" 2>/dev/null) || { failed "could not read the asks bd listed"; rows='[]'; }
    if [ -n "$secs" ]; then
      rows=$(jq -c --argjson s "$secs" 'map(select(.ageSeconds != null and .ageSeconds >= $s))' <<<"$rows")
    fi
    # What each ask blocks: the beads that depend on it. bd list already says how many depend on each
    # ask (dependent_count), so only an ask with dependents costs a dep list; a row with no count is read.
    withblocks='[]'
    while IFS= read -r row; do
      [ -n "$row" ] || continue
      aid=$(jq -r .id <<<"$row")
      bl=null
      if [ "$bdfail" = 0 ] && [ "$(jq -r '.dependents // "unknown"' <<<"$row")" = 0 ]; then
        bl='[]'
      elif [ "$bdfail" = 0 ]; then
        wl_capture bdr dep list "$aid" --direction up --json; rc=$?; out=$WL_OUT
        if [ "$rc" != 0 ]; then
          failed "$(why "bd dep list $aid" "$rc")"; bdfail=1
        elif bl=$(bd_data <<<"$out" 2>/dev/null | jq -c 'map(select((.dependency_type // "blocks") == "blocks") | .id)' 2>/dev/null) && [ -n "$bl" ]; then :; else
          failed "bd dep list $aid printed nothing readable"; bdfail=1; bl=null
        fi
      fi
      withblocks=$(jq -c --argjson r "$row" --argjson b "$bl" '. + [($r | del(.dependents)) + {blocks: $b}]' <<<"$withblocks")
    done < <(jq -c '.[]' <<<"$rows")
    # The desk's unread reports are memories, not beads (memory.sh, kind report). They are the desk's to
    # read, so --all and the desk's own --seat list them; another seat has none. A failed read is named
    # in errors, never shown as none. --older-than filters beads by their age, not these.
    reports='[]'
    if [ "$noreports" = 0 ] && { [ "$all" = 1 ] || [ "$seat" = "$desk" ]; }; then
      memsh="$here/memory.sh"
      [ -f "$memsh" ] || memsh="$here/../../work-graph/scripts/memory.sh"
      if [ ! -f "$memsh" ]; then
        failed "memory.sh not found beside ask.sh: the reports could not be read"
      elif rout=$(limited "${ASK_MEMORY_SECS:-30}" bash "$memsh" recall --dir . --seat "$desk" --kind report --limit 200 2>/dev/null) &&
        reports=$(jq -c 'map({id, title: (.text | split("\n")[0]), text, askedBy: .by, bead, at})' <<<"$rout" 2>/dev/null) && [ -n "$reports" ]; then :
      else
        reports='[]'; failed "the desk's reports (memory.sh recall) could not be read"
      fi
    fi
    jq -n --arg seat "$seat" --argjson all "$all" --arg secs "$secs" --argjson errors "$errors" \
      --slurpfile _asks <(printf '%s' "$withblocks") --slurpfile _reports <(printf '%s' "$reports") \
      '$_asks[0] as $asks | $_reports[0] as $reports |
      {seat: (if $all == 1 then null else $seat end), all: ($all == 1),
        olderThanSeconds: (if $secs == "" then null else ($secs | tonumber) end),
        count: ($asks | length), asks: $asks, reports: $reports, errors: $errors}'
    if [ "$errors" != '[]' ]; then
      jq -r '.[]' <<<"$errors" >&2
      exit 3
    fi
    ;;
esac
