#!/usr/bin/env bash
# The humans' inbox: work and notes for the people who work with a Wheelhouse.
# The roster (.agents/skills/roster/assets/roster.json) holds one human: the default
# human (`"default": true` in `humans`), the name for work that needs a human
# but no particular one. Any other human is per session and is never written
# down: a person names themselves at the desk, and their command is their name
# in lowercase. Nothing here stores a person, an email or a username, and
# nothing here writes to the repository.
#
#   assign    a bead for a human to do (a merge, a decision, a credential) or
#             read (a report),
#             assigned to them, created as the seat that asked, optionally
#             blocking the bead it holds up, labelled with the repository it
#             touches. A merge or review needs --url and a repository.
#   note      an FYI for a human: a memory of kind note for that human, written
#             through memory.sh (ynm namespace wheelhouse/<w>/human/<command> tagged inbox, or a
#             Beads memory human/<command>/note/...), shown at the desk's wake
#             until it is relayed.
#   close     closes a human's inbox bead with a reason, once the human has done
#             it and the work is verified (alias: done). Only the desk runs it,
#             and only on an inbox bead assigned to a human.
#   show      the ready beads and notes for the default human and, when
#             --name says who is at the desk for this session, for them too.
#
# Run it from the Wheelhouse repository's root, or pass --dir.
# Output: JSON on stdout; diagnostics on stderr.
# Exit codes: 0 done, 1 bad args or refused, 2 not a Wheelhouse, 3 a tool it
# needs (jq, bd, memory.sh and its backend, git) is missing or failed. show exits 3 when bd or ynm
# failed, and still prints what it could read, with what failed in errors.
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: inbox.sh assign --title <title> --from <seat or seat on trial> [--to default|<command>]
                       [--url <url>] [--blocks <bead>] [--repo <repo>]
                       [--description <text>] [--priority 0-4]
                       [--kind merge|review|decision|credential|report|other]
       inbox.sh note --content <text> --from <seat> [--to default|<command>]
       inbox.sh close <bead> --reason <text> --from <desk seat>
       inbox.sh show [--name <Name>]

Common: --dir <wheelhouse repo> (default: the current directory).

assign    Creates a bead assigned to a human (--to: default, the default human,
          or any human's command, their name in lowercase),
          as the seat that asked (--from, default: $BEADS_ACTOR). --url is kept
          as the bead's external_ref; a merge or review is refused without
          one. A merge whose pull request is a draft, merged or closed is refused
          when gh can tell (with gh missing or failing, it warns and carries on).
          --kind says which it is; without --kind, a title with the word
          "merge" or "review" in it (any case, anywhere) is taken as one.
          --blocks makes the given bead wait on this one. --repo labels the
          bead repo:<repo>, the one repository it touches; without --repo it
          takes the repo: label of the --blocks bead. A merge or review must
          end up with one; other kinds go unlabelled when the work touches no
          repository. --kind report is something to read, such as a weekly
          report: it needs no --url or repository, gets priority 3 unless
          --priority says otherwise, and show lists it after the rest.
          Every kind is labelled inbox:<kind>. --priority sets any bead's
          priority (0 highest, 4 lowest; bd's default, 2, unless given).
note      Leaves an FYI for the human through memory.sh (kind note, --human <command>),
          in whichever memory the Wheelhouse keeps (wheelhouse.json: ynm or Beads).
close     (alias: done) Closes a human's bead (<bead>, or --id) with a reason
          (--reason, or --note), as the seat recording it (--from, default:
          $BEADS_ACTOR), once the human has done it or told you it is done and
          the work is verified. Only the desk runs it: --from must be a seat in
          the desk group. The bead must be an inbox bead (labelled inbox)
          assigned to a human, never a seat's work. bd refuses a plain close of
          a bead like this, so close forces it: the one forced close a seat
          makes of a bead it does not hold, which is why it is limited to inbox
          beads. Prints {id, closedBy, note}.
show      Prints {you, humans: [{name, command,
          role: you|anyone, beads: [{id, title, kind, askedBy, priority, createdAt,
          ref: {short, url}, unblocks}] (reports last, then by priority), notes: [{memoryId, content}]}],
          errors, empty, relay (what to do with it)}. A merge item whose pull request
          (asked of gh) is not open and ready is not in beads. It is in held (back in
          draft or conflicting: waits, returns by itself when ready), merged (done: the
          desk closes the item with inbox.sh close) or closed (the desk routes it: the
          work is stuck), with why. The default human's entry also has ready: the open work beads
          whose latest review note ("review <sha7> ✅ merge:<method>", written by ready-for-merge.sh) is
          ✅ at the pull request's current head (the bead's last "PR: <url>" note names it), each {id, title, ref, sha, method}, the "Ready to merge"
          list (no merge bead is filed for them); a moved head, a draft or a conflict puts one in held
          instead, and a merged or closed pull request drops it. Each human's entry has beads, held,
          merged, closed and ready: [{id, title, why, ref, ...}]. All states are read in one
          bounded gh call (WL_INBOX_GH_SECS, default 10); if it fails, every item is kept. --name is the human at
          the desk for this session ("it's me, <name>"): their inbox is the
          beads assigned to their command (the name in lowercase ASCII, [a-z0-9][a-z0-9-]*)
          and the notes memory.sh recalls for human <command>, with no roster entry. you is
          {name, command}, or null with no --name, when the desk treats the
          human as the default human. Nothing is stored or written.
          Each note is {memoryId (the id memory.sh gave), content, by, at}.
          If bd or memory.sh fails, that human's beads or notes are null, errors
          says what failed, empty is null (never true) and show exits 3,
          still printing what the other tool returned.
EOF
}

[ $# -gt 0 ] || { usage >&2; exit 1; }
cmd="$1"; shift
# memory.sh sits beside this script (the plugin's scripts/, and a Wheelhouse's scripts/).
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
case "$cmd" in
  assign | note | show | close | done) ;;
  --help | -h) usage; exit 0 ;;
  *) echo "unknown command: $cmd" >&2; usage >&2; exit 1 ;;
esac

dir="."
title=""; from="${BEADS_ACTOR:-}"; to="default"; url=""; blocks=""; repo=""; description=""; kind=""; priority=""
content=""; name=""; id=""; note=""
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --dir | --title | --from | --to | --url | --blocks | --repo | --priority | --description | --kind | --content | --name | --id | --note | --reason)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      v="$2"
      case "$1" in
        --dir) dir="$v" ;; --title) title="$v" ;; --from) from="$v" ;; --to) to="$v" ;;
        --url) url="$v" ;; --blocks) blocks="$v" ;; --repo) repo="$v" ;; --priority) priority="$v" ;; --description) description="$v" ;;
        --kind) kind="$v" ;; --content) content="$v" ;; --name) name="$v" ;; --id) id="$v" ;; --note | --reason) note="$v" ;;
      esac
      shift 2 ;;
    -*) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
    *)
      # close takes the bead bare: inbox.sh close <bead> --reason <text>
      if { [ "$cmd" = close ] || [ "$cmd" = "done" ]; } && [ -z "$id" ]; then id="$1"; shift
      else echo "unknown argument: $1" >&2; usage >&2; exit 1; fi ;;
  esac
done

need jq
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || die 2 "not a Wheelhouse (no $roster)"
cd "$dir" || exit 2
roster=$WL_ROSTER_REL
memory="$here/memory.sh"
[ -f "$memory" ] || die 3 "memory.sh is missing: it belongs beside inbox.sh, in the work-graph skill ($memory)"
wroot=$PWD

# The default human's command; there must be exactly one.
default_human() {
  local n
  n=$(wl_default_humans "$roster")
  [ "$n" = 1 ] || die 1 "the roster must have exactly one default human (\"default\": true in humans); it has $n"
  jq -r '[.humans[] | select(.default == true)][0].command' "$roster"
}

# A human's command is wl_valid_command: it names an ynm namespace (wheelhouse/<w>/human/<command>), so
# nothing else gets in.

# A name's command: the name in lowercase ASCII, spaces and other characters dropped.
command_of() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-'; }

# Resolves --to (default, or a human's command) to a command. A human needs no
# roster entry, but is never a seat.
resolve_to() {
  if [ "$1" = default ]; then default_human; return; fi
  wl_valid_command "$1" || die 1 "$1 is not a human's command: use --to default, or a name in lowercase ASCII letters, digits and '-', starting with a letter or digit"
  if jq -e --arg c "$1" '.seats | any(.command == $c)' "$roster" >/dev/null; then
    die 1 "$1 is a seat, not a human: use --to default, or a human's command"
  fi
  printf '%s\n' "$1"
}

# The seat that asked must be a seat in the roster, or a seat on trial: one whose
# harness (harnesses/<command>/AGENTS.md) is on the checked-out branch and which has no
# roster entry until the trial ends. wake.sh and the doctor recognise it the same way.
check_from() {
  [ -n "$from" ] || die 1 "say which seat is asking: --from <seat>, or set BEADS_ACTOR"
  wl_valid_command "$from" && wl_is_seat "$roster" . "$from" && return 0
  die 1 "$from is not a seat in the roster, and there is no harnesses/$from/AGENTS.md here (a seat on trial has one on its branch)"
}

case "$cmd" in
  assign)
    need bd
    [ -n "$title" ] || die 1 "assign needs --title"
    check_from
    human=$(resolve_to "$to") || exit $?
    case "$kind" in "" | merge | review | decision | credential | report | other) ;; *) die 1 "--kind must be merge, review, decision, credential, report or other" ;; esac
    priority="${priority#[Pp]}"
    case "$priority" in "" | 0 | 1 | 2 | 3 | 4) ;; *) die 1 "--priority must be 0 to 4 (0 highest)" ;; esac
    # A report is read, not done: it sorts below the work a human has to do.
    [ "$kind" != report ] || [ -n "$priority" ] || priority=3
    # Without --kind, the first whole word "merge" or "review" in the title
    # (any case, anywhere: "Merge: widget #13", "Please review ...") makes it one.
    if [ -z "$kind" ]; then
      kind=$(tr '[:upper:]' '[:lower:]' <<<"$title" | grep -oE '(^|[^a-z0-9])(merge|review)([^a-z0-9]|$)' | head -1 | tr -cd 'a-z')
    fi
    if [ -z "$url" ] && { [ "$kind" = merge ] || [ "$kind" = review ]; }; then
      die 1 "a $kind needs --url: the pull request it is about, so the human can open it"
    fi
    # A merge is asked of a human only while its pull request is open and out of
    # draft. With gh, a draft, a merged or a closed one is refused; without gh, or
    # if gh can't tell, warn and go on.
    if [ "$kind" = merge ]; then
      if ! command -v gh >/dev/null 2>&1; then
        echo "warning: gh is not installed, so I can't check $url is open and out of draft" >&2
      elif prstate=$(limited "$WL_GH_SECS" gh pr view "$url" --json state,isDraft --jq '"\(.state) \(.isDraft)"' 2>/dev/null) && [ -n "$prstate" ]; then
        case "$prstate" in
          MERGED* | CLOSED*) die 1 "$url is already ${prstate%% *}: there is nothing left for a human to merge (close the work bead if it merged)" ;;
          "OPEN true") die 1 "$url is still a draft: ask a human to merge it only once it has left draft (the review seat takes it out of draft when satisfied)" ;;
          "OPEN false") ;;
          *) echo "warning: couldn't read $url's state from gh ($prstate); carrying on" >&2 ;;
        esac
      else
        echo "warning: couldn't ask gh whether $url is open and out of draft; carrying on" >&2
      fi
    fi
    # A merge item says what happens if its pull request goes back to draft.
    if [ "$kind" = merge ]; then
      description="${description:+$description

}If this pull request goes back to draft or conflicts, inbox.sh show holds this item back from the human's queue (and lists it as held) until the pull request is ready again. If it is merged, the desk closes this item. If it is closed without merging, inbox.sh show lists it under closed (Needs a decision) and the desk routes it. The work bead stays blocked on it. Do not ask for the merge again."
    fi
    # The repository: --repo (with or without its repo: prefix), else the
    # repo: label of the bead this one blocks. One name, never a list: bd
    # reads commas in --labels as more labels.
    repo="${repo#repo:}"
    if [ -n "$repo" ] && ! [[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
      die 1 "$repo is not a repository name: one name, of letters, digits, '.', '_' and '-'"
    fi
    if [ -n "$blocks" ]; then
      out=$(wl_read_bead "$blocks") || exit $?
      [ -n "$repo" ] || repo=$(jq -r '[(.labels // [])[] | select(startswith("repo:"))][0] // "" | ltrimstr("repo:")' <<<"$out" 2>/dev/null)
    fi
    if [ -z "$repo" ] && { [ "$kind" = merge ] || [ "$kind" = review ]; }; then
      die 1 "a $kind needs --repo: the repository its pull request is in (or --blocks a bead with a repo: label)"
    fi
    # --title, never positional, so a title starting with "-" is not a flag.
    args=(create --title "$title" --actor "$from" --assignee "$human" --labels inbox)
    [ -n "$kind" ] && args+=(--labels "inbox:$kind")
    [ -n "$repo" ] && args+=(--labels "repo:$repo")
    [ -n "$description" ] && args+=(--description "$description")
    [ -n "$priority" ] && args+=(--priority "$priority")
    [ -n "$url" ] && args+=(--external-ref "$url")
    [ -n "$blocks" ] && args+=(--deps "blocks:$blocks")
    out=$(limited "$WL_BD_SECS" bd "${args[@]}" --json 2>&1) || die 3 "bd create failed: $out"
    id=$(bd_first <<<"$out" | jq -r '.id')
    jq -n --arg id "$id" --arg to "$human" --arg from "$from" --arg url "$url" --arg blocks "$blocks" --arg kind "$kind" --arg repo "$repo" --arg priority "$priority" \
      '{id: $id, to: $to, askedBy: $from, kind: (if $kind == "" then null else $kind end),
        priority: (if $priority == "" then null else ($priority | tonumber) end),
        repo: (if $repo == "" then null else $repo end),
        url: (if $url == "" then null else $url end), blocks: (if $blocks == "" then null else $blocks end)}'
    ;;

  note)
    [ -n "$content" ] || die 1 "note needs --content"
    check_from
    human=$(resolve_to "$to") || exit $?
    out=$(bash "$memory" remember --dir "$wroot" --actor "$from" --kind note --human "$human" --text "$content" 2>&1) ||
      die 3 "memory.sh remember failed: $out"
    memid=$(jq -r '.id // empty' <<<"$out" 2>/dev/null)
    [ -n "$memid" ] || die 3 "memory.sh remember printed no id: $out"
    backend=$(jq -r '.backend // empty' <<<"$out")
    # Beads keys are human/<c>/...; a ynm note is in the namespace memory.sh builds.
    namespace="human/$human"
    [ "$backend" != ynm ] || namespace=$(bash "$memory" namespace --dir "$wroot" --human "$human") || die 3 "memory.sh namespace failed"
    jq -n --arg to "$human" --arg from "$from" --arg id "$memid" --arg b "$backend" --arg ns "$namespace" \
      '{to: $to, from: $from, namespace: $ns, backend: (if $b == "" then null else $b end), memoryId: $id}'
    ;;

  close | done)
    need bd
    [ -n "$id" ] || die 1 "close needs the bead to close: inbox.sh close <bead> --reason <text>"
    [ -n "$note" ] || die 1 "close needs --reason: what the human did, for the close reason"
    check_from
    jq -e --arg c "$from" '.seats | any(.command == $c and .group == "desk")' "$roster" >/dev/null ||
      die 1 "$from is not the desk: only the desk closes a human's bead (hand it to the desk)"
    bead=$(wl_read_bead "$id") || exit $?
    jq -e '(.labels // []) | index("inbox")' <<<"$bead" >/dev/null ||
      die 1 "$id is not an inbox bead (no inbox label): close it with bd close, not through the inbox"
    owner=$(jq -r '.assignee // ""' <<<"$bead")
    if [ -z "$owner" ] || jq -e --arg c "$owner" '.seats | any(.command == $c)' "$roster" >/dev/null; then
      die 1 "$id is not assigned to a human (assignee: ${owner:-none}): close it with bd close"
    fi
    status=$(jq -r '.status // ""' <<<"$bead")
    [ "$status" != closed ] || die 1 "$id is already closed"
    res=$(limited "$WL_BD_SECS" bd close "$id" --reason "$note" --force --actor "$from" 2>&1) || die 3 "bd close failed: $res"
    jq -n --arg id "$id" --arg from "$from" --arg note "$note" '{id: $id, closedBy: $from, note: $note}'
    ;;

  show)
    need bd
    dflt=$(default_human) || exit $?
    you=""
    if [ -n "$name" ]; then
      you=$(command_of "$name")
      wl_valid_command "$you" || die 1 "can't make a command from $name: it needs a letter or digit in it"
      if jq -e --arg c "$you" '.seats | any(.command == $c)' "$roster" >/dev/null; then
        die 1 "$you is a seat, not a human: name yourself with your own name"
      fi
      # The default human at the desk is the default human's inbox, shown once.
      [ "$you" != "$dflt" ] || { you=""; name=""; }
    fi

    # The states of every pull request the merge items name, in ONE bounded gh call (a GraphQL
    # query with an alias per pull request), so a slow GitHub costs the inbox one budget and never
    # one per item. Prints {url: "STATE isDraft mergeable head7"} for the ones it could read; nothing is
    # printed when gh is missing, slow or fails, and an item whose state is unknown is kept.
    pr_states() {
      command -v gh >/dev/null 2>&1 || return 0
      local urls="$1" q out
      q=$(jq -Rrn '[inputs | capture("^https://github\\.com/(?<o>[A-Za-z0-9_.-]+)/(?<r>[A-Za-z0-9_.-]+)/pull/(?<n>[0-9]+)$")]
        | to_entries | map("p\(.key): repository(owner: \"\(.value.o)\", name: \"\(.value.r)\") { pullRequest(number: \(.value.n)) { url state isDraft mergeable headRefOid } }")
        | if length == 0 then empty else "query { " + join(" ") + " }" end' <<<"$urls" 2>/dev/null) || return 0
      [ -n "$q" ] || return 0
      out=$(limited "$WL_INBOX_GH_SECS" gh api graphql -f query="$q" 2>/dev/null) || return 0
      jq -c '[.data // {} | .[] | select(. != null and .pullRequest != null) | .pullRequest | {key: .url, value: "\(.state) \(.isDraft) \(.mergeable) \(.headRefOid[0:7])"}] | from_entries' <<<"$out" 2>/dev/null || return 0
    }
    # What a merge item's pull request state means: held (draft, conflicting), merged (the desk
    # closes the inbox item) or closed (the desk decides what happens to the work). Ready or
    # unreadable prints nothing.
    pr_class() {
      case "$1" in
        MERGED* ) echo "merged" ;;
        CLOSED* ) echo "closed" ;;
        "OPEN true"*) echo "held:its pull request is back in draft" ;;
        "OPEN false CONFLICTING"*) echo "held:its pull request conflicts with its base" ;;
      esac
    }

    # A web URL's short form, for a Markdown link: <repo> #<n> for a GitHub pull
    # request or issue, <repo> run <id> for a CI run, <repo> <sha> for a commit.
    short='def short: if . == null or . == "" then null
      else (capture("^https?://github\\.com/[^/]+/(?<repo>[^/]+)/(?<kind>pull|issues|actions/runs|commit)/(?<n>[0-9A-Za-z]+)") // null) as $m
      | if $m == null then null
        elif $m.kind == "actions/runs" then "\($m.repo) run \($m.n)"
        elif $m.kind == "commit" then "\($m.repo) \($m.n[0:7])"
        else "\($m.repo) #\($m.n)" end end;'
    # A read that fails is never an empty list: its beads or notes are null,
    # and what failed goes in errors, so nobody is told nothing is waiting
    # when nobody could look. What the other tool returned is still shown.
    # Run each read without a temp file (a sandboxed seat may not write one);
    # on failure, run it again for the first line of what it said.
    errors='[]'
    failed() { errors=$(jq -c --arg e "$1" 'if index($e) then . else . + [$e] end' <<<"$errors"); }
    inbox_of() {
      local c="$1" role="$2" n="$3" out beads notes msg
      if out=$(limited "$WL_BD_SECS" bd ready --assignee "$c" --json 2>/dev/null) && beads=$(bd_data <<<"$out" | jq -c "$short"'
        map(select(.issue_type != "epic"))
        | map(. + {kind: ([(.labels // [])[] | select(startswith("inbox:")) | ltrimstr("inbox:")][0] // null)})
        | sort_by([(.kind == "report"), .priority])
        | map({id, title, kind, askedBy: (.created_by // null), priority, createdAt: (.created_at // null),
               ref: (if (.external_ref // "") == "" then null else {short: (.external_ref | short), url: .external_ref} end),
               unblocks: (.dependent_count // 0)})' 2>/dev/null) && [ -n "$beads" ]; then :; else
        msg=$(limited "$WL_BD_SECS" bd ready --assignee "$c" --json 2>&1 | head -1)
        failed "bd ready failed: ${msg:-no readable output}"
        beads=null
      fi
      # A merge item is the human's only while its pull request is open, out of draft and free of
      # conflicts. Otherwise it leaves beads: draft or conflicting is held (waits, comes back by
      # itself); merged is done (the desk closes the inbox item); closed needs the desk's decision.
      # Nothing is written to the graph.
      held='[]'; merged='[]'; closed='[]'
      if [ "$beads" != null ]; then
        local states classes='{}' u st cl
        states=$(pr_states "$(jq -r '.[] | select(.kind == "merge" and .ref != null) | .ref.url' <<<"$beads" | sort -u)")
        [ -n "$states" ] || states='{}'
        while IFS= read -r u; do
          [ -n "$u" ] || continue
          st=$(jq -r --arg u "$u" '.[$u] // empty' <<<"$states")
          [ -n "$st" ] || continue
          cl=$(pr_class "$st")
          [ -z "$cl" ] || classes=$(jq -c --arg u "$u" --arg c "$cl" '. + {($u): $c}' <<<"$classes")
        done < <(jq -r '.[] | select(.kind == "merge" and .ref != null) | .ref.url' <<<"$beads" | sort -u)
        local cls='def cls: if .kind == "merge" and .ref != null then ($r[.ref.url] // "") else "" end;'
        held=$(jq -c --argjson r "$classes" "$cls"' [.[] | select(cls | startswith("held:")) | . + {why: (cls | ltrimstr("held:"))}]' <<<"$beads")
        merged=$(jq -c --argjson r "$classes" "$cls"' [.[] | select(cls == "merged") | . + {why: "its pull request has merged"}]' <<<"$beads")
        closed=$(jq -c --argjson r "$classes" "$cls"' [.[] | select(cls == "closed") | . + {why: "its pull request was closed without merging"}]' <<<"$beads")
        beads=$(jq -c --argjson r "$classes" "$cls"' map(select(cls == ""))' <<<"$beads")
      fi
      # Ready to merge: no bead was filed for it. The default human's inbox lists each open work bead whose
      # latest review note ("review <sha7> ✅ merge:<method>", written by ready-for-merge.sh) is ✅ at its
      # pull request's current head, as a link with its merge method. A moved head, a draft or a conflict
      # holds it; a merged or closed pull request drops it (close-merged.sh closes the work bead on a merge, so
      # it leaves by itself). An old-style merge bead for the same pull request wins: it is already above.
      ready='[]'
      if [ "$c" = "$dflt" ]; then
        local wb wbj rstates rurls
        if wb=$(limited "$WL_BD_SECS" bd list --status in_progress --limit 0 --json 2>/dev/null) && wbj=$(bd_data <<<"$wb" | jq -c 'if type == "array" then . else null end' 2>/dev/null) && [ "$wbj" != null ] && [ -n "$wbj" ]; then
          local rmore
          if rmore=$(limited "$WL_BD_SECS" bd list --status open --limit 0 --json 2>/dev/null) && rmore=$(bd_data <<<"$rmore" | jq -c 'if type == "array" then . else null end' 2>/dev/null) && [ "$rmore" != null ] && [ -n "$rmore" ]; then
            wbj=$(jq -c --slurpfile _m <(printf '%s' "$rmore") '. + $_m[0]' <<<"$wbj")
          fi
          ready=$(jq -c "$short"'
            def prurl: ([(.notes // "") | scan("PR: ([^ \\n]+/pull/[0-9]+)") | .[0]] | last) // (if (.external_ref // "") | test("/pull/[0-9]+$") then .external_ref else null end);
            def verdict: [(.notes // "") | split("\n")[] | select(test("^review [0-9a-f]{7} (✅|❌|❓)"))] | last // "";
            [.[] | select((.labels // []) | any(. == "inbox" or . == "ask" or . == "retro" or . == "review-fix") | not)
              | select(.issue_type != "epic") | . as $b | verdict as $v | select($v | test("^review [0-9a-f]{7} ✅"))
              | prurl as $u | select($u != null)
              | {id, title, askedBy: (.assignee // null), url: $u, ref: {short: ($u | short), url: $u},
                 sha: ($v | capture("^review (?<s>[0-9a-f]{7})").s),
                 method: ($v | capture("merge:(?<m>.*)$") // {m: null} | .m)}]' <<<"$wbj" 2>/dev/null) || { failed "inbox.sh show could not read the verdict notes on the work beads"; ready='[]'; }
          # An open old-style merge bead for the same pull request already lists it.
          ready=$(jq -c --slurpfile _b <(printf '%s' "$beads") --slurpfile _h <(printf '%s' "$held") '$_b[0] as $b | $_h[0] as $h | ($b + $h | map(.ref.url // empty)) as $seen | map(select(.url as $u | $seen | index($u) | not))' <<<"$ready")
          rurls=$(jq -r '.[].url' <<<"$ready" | sort -u)
          if [ -n "$rurls" ]; then
            rstates=$(pr_states "$rurls"); [ -n "$rstates" ] || rstates='{}'
            ready=$(jq -c --argjson st "$rstates" '
              map(. as $r | ($st[$r.url] // "") as $s | ($s | split(" ")) as $f
                | if $s == "" then . + {state: "ready"}
                  elif ($f[0] == "MERGED" or $f[0] == "CLOSED") then empty
                  elif $f[1] == "true" then . + {state: "held", why: "its pull request is back in draft"}
                  elif $f[2] == "CONFLICTING" then . + {state: "held", why: "its pull request conflicts with its base"}
                  elif ($f[3] // "") != "" and $f[3] != $r.sha then . + {state: "held", why: "its head moved to \($f[3]) after the ✅ review at \($r.sha): it needs a new verdict"}
                  else . + {state: "ready"} end)' <<<"$ready")
            held=$(jq -c --slurpfile _r <(printf '%s' "$ready") '. + [$_r[0][] | select(.state == "held") | del(.state)]' <<<"$held")
            ready=$(jq -c 'map(select(.state == "ready") | del(.state))' <<<"$ready")
          fi
        else
          failed "bd list failed (reading the work beads' verdict notes)"
        fi
      fi
      if out=$(bash "$memory" recall --dir "$wroot" --human "$c" --kind note --limit 20 2>/dev/null) &&
        notes=$(jq -c 'map({memoryId: .id, content: (if .by then "From \(.by): \(.text)" else .text end), by, at})' <<<"$out" 2>/dev/null) &&
        [ -n "$notes" ]; then :; else
        msg=$(bash "$memory" recall --dir "$wroot" --human "$c" --kind note --limit 20 2>&1 >/dev/null | head -1)
        msg="${msg#memory.sh: }"
        failed "${msg:-memory recall failed: no readable output}"
        notes=null
      fi
      humans=$(jq -nc --arg n "$n" --arg c "$c" --arg role "$role" \
        --slurpfile _beads <(printf '%s' "$beads") --slurpfile _held <(printf '%s' "$held") --slurpfile _merged <(printf '%s' "$merged") --slurpfile _closed <(printf '%s' "$closed") --slurpfile _ready <(printf '%s' "$ready") --slurpfile _notes <(printf '%s' "$notes") --slurpfile _hs <(printf '%s' "$humans") \
        '$_beads[0] as $beads | $_held[0] as $held | $_merged[0] as $merged | $_closed[0] as $closed | $_ready[0] as $ready | $_notes[0] as $notes | $_hs[0] as $hs |
        $hs + [{name: $n, command: $c, role: $role, beads: $beads, held: $held, merged: $merged, closed: $closed, ready: $ready, notes: $notes}]')
    }
    # One retire command for both backends: memory.sh knows which one holds the note.
    retire="bash $memory forget --id <its memoryId> --reason relayed"
    humans='[]'
    [ -n "$you" ] && inbox_of "$you" you "$name"
    inbox_of "$dflt" anyone "$(jq -r --arg c "$dflt" '[.humans[] | select(.command == $c)][0].name // $c' "$roster")"
    yours='null'
    [ -n "$you" ] && yours=$(jq -nc --arg n "$name" --arg c "$you" '{name: $n, command: $c}')
    # One line, so a reader that keeps only the head of the output keeps it all.
    # empty is true only when everything was read and nothing waits; with
    # errors it is null, never "nothing waiting".
    jq -nc --argjson you "$yours" --slurpfile _humans <(printf '%s' "$humans") --argjson errors "$errors" --arg retire "$retire" \
      '$_humans[0] as $humans |
      {you: $you, humans: $humans,
        errors: $errors,
        empty: (if ($errors | length) > 0 then null
                else ($humans | all((.beads | length) == 0 and (.held | length) == 0 and (.merged | length) == 0 and (.closed | length) == 0 and (.ready | length) == 0 and (.notes | length) == 0)) end),
        relay: ("Relay this to the human first. Retire each note you relay, in the same turn: \($retire). Leave the beads to the human."
                + (if ($humans | any((.ready | length) > 0)) then " Items in ready have a ✅ review at their current head: list each as a link with its merge method, never as a bead to close. Each leaves by itself once merged." else "" end)
                + (if ($humans | any((.held | length) > 0)) then " Items in held are merges whose pull request is draft or conflicting: do not ask the human for them; say they are held, and why, and leave them." else "" end)
                + (if ($humans | any((.merged | length) > 0)) then " Items in merged are done: their pull request has merged. Close each yourself, with a reason saying so: bash <skills>/work-graph/scripts/inbox.sh close <id> --reason \"pull request merged\" --from <your command>." else "" end)
                + (if ($humans | any((.closed | length) > 0)) then " Items in closed are merges whose pull request was closed without merging: the work behind them is stuck. Say so, and route each to the seat that should decide what happens next (or ask the human), rather than leaving it." else "" end)
                + (if $you == null then " With no name given, this is the default human\u0027s inbox: always end by telling the human they can name themselves for this session (\"it\u0027s me, <name>\") to see their own; nothing is saved." else "" end))}'
    if [ "$errors" != '[]' ]; then
      jq -r '.[]' <<<"$errors" >&2
      exit 3
    fi
    ;;
esac
