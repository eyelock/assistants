#!/usr/bin/env bash
# For a person, never an unattended seat: merge the fix held in a security advisory's temporary
# private fork with the advisory page's own button. It opens the admin bypass on the rulesets in the
# way, waits for the merge or a time limit, puts every ruleset back and reads it back to prove it.
# How to use it: docs/wheelhouse/merge-an-advisory-fix.md.
#
#   merge-advisory.sh --repo <owner/name> --ghsa <GHSA-id> --head <base branch>=<40-char sha> ...
#                     [--minutes <1-60, default 15>] [--open-all] [--dry-run]
#   merge-advisory.sh --repo <owner/name> --ghsa <GHSA-id> --restore
#
# Messages and prompts go to stderr; one JSON result goes to stdout.
# Exit: 0 merged (or dry run, or restored), 1 refused or failed, 2 usage, 3 time limit passed with
# no merge, 4 a ruleset could NOT be proven restored (run --restore). ADVISORY_POLL_SECS (10) and
# ADVISORY_WAIT_SECS (only ever shortens --minutes) are for the tests.
set -uo pipefail

usage() { sed -n '/^#   merge-advisory/,/^# Messages/{/^# Messages/!p;}' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
say() { printf '%s\n' "$*" >&2; }
die() { say "merge-advisory: $*"; exit 1; }

repo='' ghsa='' heads='' minutes=15 open_all=0 dry=0 restore_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --open-all) open_all=1; shift; continue ;;
    --dry-run) dry=1; shift; continue ;;
    --restore) restore_only=1; shift; continue ;;
    --help|-h) usage ;;
    --repo|--ghsa|--head|--minutes) [ $# -ge 2 ] || usage ;;
    *) usage ;;
  esac
  case "$1" in
    --repo) repo=$2 ;;
    --ghsa) ghsa=$2 ;;
    --head)
      [[ $2 =~ ^[A-Za-z0-9._/-]+=[0-9a-f]{40}$ ]] || usage
      heads="$heads${2%=*} ${2##*=}"$'\n' ;;
    --minutes) minutes=$2 ;;
  esac
  shift 2
done
[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage
[[ $ghsa =~ ^GHSA(-[a-z0-9]{4}){3}$ ]] || usage
[[ $minutes =~ ^[1-9][0-9]?$ ]] && [ "$minutes" -le 60 ] || usage
[ "$restore_only" = 1 ] || [ -n "$heads" ] || usage
[ -z "$(printf '%s' "$heads" | awk '{print $1}' | sort | uniq -d)" ] || die "--head names a branch twice"
for t in gh jq; do command -v "$t" >/dev/null 2>&1 || die "$t is required"; done
if [ "$dry" = 0 ]; then
  [ -z "${YNH_DELEGATION_RECORD:-}" ] || die "a delegated seat never runs this; a person does"
  [ -t 0 ] || die "run this from a terminal: a person approves it before anything changes"
fi

poll=${ADVISORY_POLL_SECS:-10}
limit=$((minutes * 60))
if [[ ${ADVISORY_WAIT_SECS:-} =~ ^[0-9]+$ ]] && [ "$ADVISORY_WAIT_SECS" -lt "$limit" ]; then limit=$ADVISORY_WAIT_SECS; fi

# What this run changed, kept on disk so a killed run can still be put back.
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/wheelhouse/advisory-merge"
state_file="$state_dir/${repo%/*}--${repo#*/}--$ghsa.json"
advisory_url="https://github.com/$repo/security/advisories/$ghsa"

actors() { jq -cS '.bypass_actors | sort_by([.actor_type, (.actor_id // 0), .bypass_mode])'; }
ruleset() { gh api "repos/$repo/rulesets/$1"; }
put_actors() { # put_actors <ruleset id> <bypass_actors JSON array>
  jq -cn --argjson a "$2" '{bypass_actors: $a}' | gh api -X PUT "repos/$repo/rulesets/$1" --input - >/dev/null
}

# Puts back every ruleset in the state file and reads each one back. The file goes only on proof.
restore() {
  local id before want now i ok failed=0
  [ -f "$state_file" ] || return 0
  # Slurped, so that an empty file is a failure on every jq.
  if ! jq -se 'length == 1 and (.[0].rulesets | type == "array" and length > 0
      and all(.[]; (.id | type) == "number" and (.before.bypass_actors | type) == "array"))' "$state_file" >/dev/null 2>&1; then
    say "!! NOT RESTORED: cannot read which rulesets to put back from $state_file; it is kept."
    say "!! Check the bypass lists at https://github.com/$repo/settings/rules, then delete that file."
    return 1
  fi
  for id in $(jq -r '.rulesets[].id' "$state_file"); do
    before=$(jq -c --arg id "$id" '.rulesets[] | select((.id | tostring) == $id) | .before' "$state_file")
    want=$(actors <<<"$before")
    ok=0
    for i in 1 2 3 4 5; do
      put_actors "$id" "$(jq -c .bypass_actors <<<"$before")" || true
      if now=$(ruleset "$id") && [ "$(actors <<<"$now")" = "$want" ]; then ok=1; break; fi
      [ "$i" = 5 ] || sleep "$poll"
    done
    if [ "$ok" = 1 ]; then
      say "Restored and read back: ruleset $id bypass actors are $want"
      [ "$(jq -cS '{enforcement, conditions, rules}' <<<"$now")" = "$(jq -cS '{enforcement, conditions, rules}' <<<"$before")" ] ||
        say "Note: ruleset $id's rules, conditions or enforcement differ from before the run. This command never writes them: check who did."
    else
      failed=1
      say "!! NOT RESTORED: ruleset $id of $repo. Its bypass actors must be: $want"
    fi
  done
  if [ "$failed" = 1 ]; then
    say "!! Run: bash $0 --repo $repo --ghsa $ghsa --restore   (or edit them at https://github.com/$repo/settings/rules)"
    return 1
  fi
  rm -f "$state_file"
}

if [ "$restore_only" = 1 ]; then
  [ "$dry" = 0 ] || usage
  [ -f "$state_file" ] || die "no run left anything to restore for $repo $ghsa on this machine ($state_file)"
  restore || exit 4
  jq -cn --arg repo "$repo" --arg ghsa "$ghsa" '{repo: $repo, ghsa: $ghsa, restored: true}'
  exit 0
fi

# A record for any advisory of this repository: its rulesets may still be open, and this run would
# take that for how they are meant to be. GitHub names are case-blind, so the match is too.
shopt -s nocaseglob nullglob
records=("$state_dir/${repo%/*}--${repo#*/}--GHSA-"*.json)
shopt -u nocaseglob nullglob
if [ ${#records[@]} -gt 0 ]; then
  for f in "${records[@]}"; do
    other=${f##*--}
    say "An earlier run did not prove its restore ($f). Run: bash $0 --repo $repo --ghsa ${other%.json} --restore"
  done
  die "nothing was changed; run with --restore first"
fi

work=$(mktemp -d) || die "no temporary folder"
merged=false restored=null opened='[]' report=0 left='[]' tips='{}'
# shellcheck disable=SC2329 # run by the EXIT trap
finish() {
  local code=$?
  trap '' INT TERM HUP QUIT PIPE
  trap - EXIT
  if [ -f "$state_file" ] && [ "$armed" = 1 ]; then
    if restore; then restored=true; [ "$code" != 4 ] || code=1; else restored=false; code=4; fi
  fi
  if [ "$report" = 1 ]; then
    jq -cn --arg repo "$repo" --arg ghsa "$ghsa" --argjson merged "$merged" --argjson restored "$restored" \
      --argjson opened "$opened" --argjson tips "$tips" --argjson left "$left" \
      '{repo: $repo, ghsa: $ghsa, merged: $merged, restored: $restored, opened: $opened, bases: $tips, open_private_prs: $left}'
  fi
  rm -rf "$work"
  exit "$code"
}
armed=0
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap 'exit 131' QUIT
trap '' PIPE

confirm() { # confirm <word> <what will happen>
  local answer=''
  printf '\n%s\nType "%s" to go on: ' "$2" "$1" >&2
  read -r answer || true
  [ "$answer" = "$1" ] || die "not confirmed; stopped"
}

# --- reads only -----------------------------------------------------------------------------
[ "$(gh api "repos/$repo" --jq .permissions.admin)" = true ] || die "you are not an admin of $repo"
advisory=$(gh api "repos/$repo/security-advisories/$ghsa") || die "cannot read the advisory"
[ "$(jq -r .state <<<"$advisory")" = draft ] || die "the advisory is $(jq -r .state <<<"$advisory"), not a draft"
fork=$(jq -r '.private_fork.full_name // empty' <<<"$advisory")
[ -n "$fork" ] || die "the advisory has no temporary private fork"

read_prs() { gh pr list -R "$fork" --state all --limit 100 --json number,state,isDraft,baseRefName,headRefOid; }
# contained <branch> <sha>: the public branch already holds the commit. 0 yes, 1 no, 2 unknown.
contained() {
  local status
  if status=$(gh api "repos/$repo/compare/$2...$1" --jq .status 2>"$work/err"); then
    case "$status" in ahead|identical) return 0 ;; *) return 1 ;; esac
  fi
  grep -q 'HTTP 404' "$work/err" && return 1
  cat "$work/err" >&2
  return 2
}
# landed <branch> <sha> <pull requests>
landed() {
  contained "$1" "$2" && return 0
  [ "$(jq --arg b "$1" --arg s "$2" '[.[] | select(.baseRefName == $b and .headRefOid == $s and .state == "MERGED")] | length' <<<"$3")" != 0 ]
}
tip() { gh api "repos/$repo/branches/$1" --jq .commit.sha; }

# The button merges every open private pull request, so each one, into any branch, must be at a
# --head. unnamed <state> <pull requests> [numbers to skip] prints "<base> <sha>" of the first not.
unnamed() {
  jq -r --arg st "$1" --arg h "$heads" --argjson skip "${3:-[]}" '($h | split("\n")) as $ok
    | first(.[] | select(.state == $st and (.number as $n | $skip | index([$n]) | not)
        and ((.baseRefName + " " + .headRefOid) as $k | $ok | index([$k]) | not))
      | "\(.baseRefName) \(.headRefOid)") // empty' <<<"$2"
}
check_open() { # check_open <pull requests>
  local found b h sha
  found=$(unnamed OPEN "$1") || die "cannot check the private pull requests"
  [ -n "$found" ] || return 0
  b=${found% *} h=${found##* }
  sha=$(printf '%s' "$heads" | awk -v b="$b" '$1 == b {print $2}')
  [ -n "$sha" ] ||
    die "$fork has an open pull request into $b and no --head $b=<reviewed sha>: the button would merge it unreviewed"
  die "the pull request into $b is at $h, not the reviewed $sha, which was not reviewed: review the new head first"
}
# What was merged before this run is history; anything merged since must be at a --head.
check_merged() { # check_merged <pull requests>
  local found
  found=$(unnamed MERGED "$1" "$earlier") || die "cannot check what was merged"
  [ -z "$found" ] ||
    die "UNREVIEWED: the pull request into ${found% *} was merged at ${found##* }, which no --head names. Look at ${found% *} now"
}

prs=$(read_prs) || die "cannot list the private pull requests of $fork"
earlier=$(jq -c '[.[] | select(.state == "MERGED") | .number]' <<<"$prs")
check_open "$prs"

pending='' drafts=''
while read -r b sha; do
  [ -n "$b" ] || continue
  t=$(tip "$b") || die "cannot read $repo branch $b"
  tips=$(jq -c --arg b "$b" --arg t "$t" '.[$b] = {before: $t}' <<<"$tips")
  contained "$b" "$sha"; rc=$?
  [ "$rc" != 2 ] || die "cannot tell whether $b already holds $sha"
  if [ "$rc" = 0 ] || landed "$b" "$sha" "$prs"; then say "$b already holds $sha"; continue; fi
  pr=$(jq -c --arg b "$b" '[.[] | select(.state == "OPEN" and .baseRefName == $b)]' <<<"$prs")
  [ "$(jq length <<<"$pr")" = 1 ] || die "expected one open pull request into $b in $fork, found $(jq length <<<"$pr")"
  [ "$(jq -r '.[0].isDraft' <<<"$pr")" = false ] || drafts="$drafts $(jq -r '.[0].number' <<<"$pr")"
  pending="$pending$b $sha"$'\n'
done <<<"$heads"

# The rulesets in the way, from the live rules of each branch still to merge. A plain merge is not
# stopped by deletion, non_fast_forward or creation rules, so those stay shut unless --open-all.
ids=''
while read -r b sha; do
  [ -n "$b" ] || continue
  rules=$(gh api --paginate "repos/$repo/rules/branches/$b") || die "cannot read the rules of $b"
  found=$(jq -r --argjson all "$open_all" '.[] | select($all == 1 or (.type | IN("deletion", "non_fast_forward", "creation") | not))
    | "\(.ruleset_id):\(.ruleset_source_type)"' <<<"$rules") || die "unreadable rules for $b"
  ids="$ids $found"
done <<<"$pending"

change=''
# shellcheck disable=SC2086 # ids are split into words on purpose
for entry in $(printf '%s\n' $ids | sort -u); do
  id=${entry%%:*}
  [ "${entry#*:}" = Repository ] ||
    die "ruleset $id comes from the ${entry#*:}, which this command cannot change; nothing was changed"
  r=$(ruleset "$id") || die "cannot read ruleset $id"
  # Without the list we would "restore" to an empty one, so refuse.
  jq -e '.bypass_actors | type == "array"' <<<"$r" >/dev/null || die "cannot see the bypass actors of ruleset $id; nothing was changed"
  if jq -e 'any(.bypass_actors[]; .actor_type == "RepositoryRole" and .actor_id == 5 and .bypass_mode == "always")' <<<"$r" >/dev/null; then
    say "Ruleset $id ($(jq -r .name <<<"$r")) already lets admins bypass always. This run leaves it alone: check that is intended."
  else
    printf '%s\n' "$r" >"$work/$id.json"
    change="$change $id"
    say "Will open ruleset $id ($(jq -r .name <<<"$r")): admin bypass to always; now $(actors <<<"$r")"
  fi
done

report=1
if [ "$dry" = 1 ]; then
  say "Dry run: nothing changed."
  [ -z "$pending" ] || say "Branches still to merge:"$'\n'"$pending"
  exit 0
fi

# --- the merge --------------------------------------------------------------------------------
if [ -n "$pending" ]; then
  say "To become PUBLIC on $repo:"$'\n'"$pending"
  confirm open "Until the merge or $minutes minutes, every account with the admin role (seats sharing yours included) can push past the rulesets above."
  for n in $drafts; do gh pr ready "$n" -R "$fork" >&2 || die "cannot mark private pull request $n ready"; done

  if [ -n "$change" ]; then
    mkdir -p "$state_dir" || die "cannot make $state_dir"
    for id in $change; do cat "$work/$id.json"; done |
      jq -s --arg repo "$repo" --arg ghsa "$ghsa" '{repo: $repo, ghsa: $ghsa, rulesets: [.[] | {id, before: .}]}' >"$work/state.json" ||
      die "cannot write what to restore"
    # noclobber: two runs never both record a "before".
    (set -C; cat "$work/state.json" >"$state_file") || die "another run holds $state_file"
    armed=1 restored=false
    for id in $change; do
      want=$(jq -c '[.bypass_actors[] | select((.actor_type == "RepositoryRole" and .actor_id == 5) | not)]
        + [{actor_id: 5, actor_type: "RepositoryRole", bypass_mode: "always"}]' "$work/$id.json")
      opened=$(jq -c --argjson id "$id" '. + [$id]' <<<"$opened")
      put_actors "$id" "$want" || die "cannot open ruleset $id"
      now=$(ruleset "$id") || die "cannot read ruleset $id back"
      [ "$(actors <<<"$now")" = "$(jq -cn --argjson a "$want" '{bypass_actors: $a}' | actors)" ] ||
        die "ruleset $id did not read back as opened"
    done
  fi

  # The confirmation can sit unanswered, so look again before inviting the click.
  now_prs=$(read_prs) || die "cannot list the private pull requests of $fork"
  check_merged "$now_prs"
  check_open "$now_prs"

  say ""
  say "READY. Reload $advisory_url and click \"Merge pull requests\". Waiting up to ${limit}s."
  say "If the page still refuses, stop with Ctrl-C (rulesets are restored) and run again with --open-all."
  start=$SECONDS
  while :; do
    missing=0
    if now_prs=$(read_prs); then
      check_merged "$now_prs"
      check_open "$now_prs"
      while read -r b sha; do
        [ -n "$b" ] || continue
        landed "$b" "$sha" "$now_prs" 2>/dev/null || missing=1
      done <<<"$pending"
      [ "$missing" = 1 ] || break
    fi
    if [ $((SECONDS - start)) -ge "$limit" ]; then
      say "No merge of every branch within ${limit}s."
      exit 3
    fi
    sleep "$poll"
  done
  say "Merged."
fi
merged=true
# A push and a click between two looks would still leave the reviewed commit in the branch.
prs=$(read_prs) || die "merged, but cannot check what was merged: compare the fork's pull requests with the reviewed commits"
check_merged "$prs"
while read -r b sha; do
  [ -n "$b" ] || continue
  other=$(jq -r --arg b "$b" --arg s "$sha" 'first(.[] | select(.baseRefName == $b and .state == "MERGED" and .headRefOid != $s)
    | .headRefOid) // empty' <<<"$prs")
  [ -z "$other" ] || die "UNREVIEWED: the pull request into $b was merged at $other, not the reviewed $sha. Look at $b now"
done <<<"$pending"
while read -r b sha; do
  [ -n "$b" ] || continue
  t=$(tip "$b") || t=unknown
  tips=$(jq -c --arg b "$b" --arg t "$t" '.[$b].after = $t' <<<"$tips")
done <<<"$heads"

# Put the rulesets back before anything else is asked of the person.
if [ "$armed" = 1 ]; then
  trap '' INT TERM HUP QUIT
  restore || exit 4
  restored=true armed=0
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP
  trap 'exit 131' QUIT
fi

# GitHub refuses to publish an advisory while its fork has open pull requests.
left=$(jq -c '[.[] | select(.state == "OPEN") | .number]' <<<"$prs")
if [ "$left" != '[]' ]; then
  stray=$(jq -r --arg h "$heads" '($h | split("\n") | map(select(. != ""))) as $ok
    | .[] | select(.state == "OPEN" and ((.baseRefName + " " + .headRefOid) as $k | $ok | index($k) | not)) | .number' <<<"$prs")
  [ -z "$stray" ] || die "merged, but private pull request(s) $stray hold commits no --head names; look before closing them"
  confirm close "The fix is merged. Close the still-open private pull request(s) $left in $fork, so the advisory can be published."
  for n in $(jq -r '.[]' <<<"$left"); do
    gh pr close "$n" -R "$fork" >&2 || die "cannot close private pull request $n"
    left=$(jq -c --argjson n "$n" 'map(select(. != $n))' <<<"$left")
  done
fi
say "Done. Still yours: release, any back-merge, then publish at $advisory_url"
