#!/usr/bin/env bash
# Patrols a Wheelhouse's repositories on GitHub and prints only what changed
# since the last patrol, so a seat on a timer is woken only when there's news.
#
# Each run reads, with gh, every repository's open and recently updated closed
# pull requests (state, draft, base branch, merge state, CI on the head) and
# issues (every open one, however old), and the latest CI on its default branch. It compares them with the
# snapshot the last run left, prints the changes as a JSON list, and saves the
# new snapshot. Nothing changed: it prints [] and exits 0. The first run has
# nothing to compare with: it saves the snapshot and prints [].
#
# The repositories: each --repo <owner/name>, else $WHEELHOUSE_REPOS
# (space-separated owner/name), else the Wheelhouse's own GitHub remote and
# that of every checkout its constitution (AGENTS.md) names under
# "## What it reaches" as a backticked relative path, such as `../api`.
#
# The snapshot: --snapshot <file>, else .wheelhouse/patrol.json in the
# Wheelhouse repository (the folder ignores itself in git, as it does for any
# snapshot named under .wheelhouse/, even in a sub-folder). --dry-run compares
# and prints without saving it, so a timer can ask whether there's news and
# leave the patrol itself to the seat it wakes.
#
# A change: {kind, repo, number, title, url, ...}. kind is one of
#   pr-opened, pr-merged (method: merge|squash), pr-closed, pr-reopened,
#   pr-draft, pr-ready, pr-retargeted (from, to), pr-dirty, pr-ci-red,
#   pr-ci-green (red before, green again), pr-stalled (a draft, green on CI,
#   whose last commit is older than --stale-after minutes and newer than its
#   last review, or that has no review: it wants sending to review), issue-opened, issue-closed
#   (reason), issue-reopened, ci-red and ci-green (the default branch's CI;
#   branch instead of number), and error (detail), when gh couldn't read a
#   repository: its last snapshot is kept, so nothing is lost or reported twice.
#   ask-overdue (id, title, ask, askedBy, assignee, answered, age, ageSeconds), an open ask between
#   seats (ask.sh show --all) whose age passed the threshold since the last patrol: reported once,
#   never again while it stays open. The threshold is --ask-overdue-after, else
#   $WHEELHOUSE_ASK_OVERDUE_AFTER, else 24h (a number and one of s, m, h or d). An ask labelled
#   ask:report needs no answer and is never overdue. Asks are read only when the Wheelhouse has a
#   work graph (.beads/) and an ask.sh beside patrol.sh (or in the work-graph skill); an ask.sh
#   that fails is an error (source asks) and the last asks snapshot is kept.
# A squash merge and a rebase merge both leave one parent: both read as squash.
#
# The record sensors (sensors/record/ in the plugin) run on every patrol that saves its snapshot:
# the patrol runs sensors/run-record-sensors.sh, which keeps their counts in record-sensors.json
# beside the snapshot, and a count that rose since the last patrol is a change of kind
# record-sensor-rose (sensor, from, to, lines). The desk's wake shows the counts above zero. The
# snapshot also records when the patrol ran (at) and --interval (interval_minutes), which the
# patrol-alive sensor reads. The sensors are found at $WHEELHOUSE_SENSORS_DIR, else in the plugin
# beside this skill (a checkout), else where ynh keeps the plugin a seat includes: its clone under
# $YNH_HOME/cache (default ~/.ynh), the one whose commit an installed harness's record names for
# plugins/wheelhouse. ynh copies only the plugin's skills into a seat's run folder, so an installed
# patrol has no sensors folder beside it. Where none exists the patrol says so on stderr and goes on.
#
# After the record sensors, the patrol runs close-merged.sh, which closes each open bead whose 'PR: <url>'
# note names a merged pull request, with the merge commit in the reason (a merge releases the author's
# claim; a review fix, a blocked bead and a human's inbox bead are left alone). Each close is a change of
# kind bead-closed (bead, pr, sha, holder when it released one); a close that failed is an error change.
# --no-close skips it; a --dry-run never closes; a folder with no .beads has nothing to close. It acts as $WHEELHOUSE_CLOSE_ACTOR, else patrol.

# A pin bump due (kind pin-bump-due: seat, repo, pinned, pinned_tag, tag, commit, manifests, title,
# url) is reported for each seat whose harness manifest (the desk's .agents/harness/plugin.json and
# harnesses/*/.agents/harness/plugin.json) has a GitHub git include pinned to a full commit that is
# a release tag, when the repository has a newer release of the same tag family. It is reported once
# for each seat, repository, pin and tag: the snapshot keeps what was reported (pins_reported). An
# include pinned to a branch or a tag name, or to a commit that is no release, is skipped.
#
# Exit codes: 0 done, 1 bad args, 2 not a Wheelhouse, 3 a tool (jq, gh, git)
# is missing or gh failed for a repository (the change list says which).
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: patrol.sh [--dir <wheelhouse repo>] [--repo <owner/name>]... [--snapshot <file>]
                 [--limit <n>] [--stale-after <minutes>] [--ask-overdue-after <duration>] [--interval <minutes>] [--no-sensors] [--no-close] [--dry-run]

Prints a JSON list of what changed in the repositories' pull requests, issues
and CI since the last run, and saves a new snapshot. [] means nothing changed.
Every open pull request and issue is read. --limit is how many of the most
recently updated closed ones are read per repository (default 30). --dry-run prints the changes without saving the
snapshot.
--stale-after is how many minutes a green draft pull request may sit with
commits no review has seen before it is reported as stalled (default 30).
--interval is the minutes between the patrol's runs on its timer (default 5): the
patrol-alive sensor calls the patrol dead after twice that. --no-sensors skips the
record sensors. --no-close leaves merged beads open (they are closed by close-merged.sh).
--ask-overdue-after is how old an open ask between seats may get before it is
reported once as overdue (default 24h; $WHEELHOUSE_ASK_OVERDUE_AFTER sets it too).
EOF
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }

dir="."; snapshot=""; limit=30; every=100000; stale=30; interval=5; overdue="${WHEELHOUSE_ASK_OVERDUE_AFTER:-24h}"; repos=(); dry=false; sensors=true; close=true
while [ $# -gt 0 ]; do
  case "$1" in
    --help | -h) usage; exit 0 ;;
    --dry-run) dry=true; shift ;;
    --no-sensors) sensors=false; shift ;;
    --no-close) close=false; shift ;;
    --dir | --repo | --snapshot | --limit | --stale-after | --interval | --ask-overdue-after)
      [ $# -ge 2 ] || { usage >&2; exit 1; }
      case "$1" in
        --dir) dir="$2" ;; --repo) repos+=("$2") ;; --snapshot) snapshot="$2" ;; --limit) limit="$2" ;; --stale-after) stale="$2" ;; --interval) interval="$2" ;; --ask-overdue-after) overdue="$2" ;;
      esac
      shift 2 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
[[ "$limit" =~ ^[1-9][0-9]*$ ]] || die 1 "--limit must be a positive number"
[[ "$interval" =~ ^[1-9][0-9]*$ ]] || die 1 "--interval must be a positive number of minutes"
[[ "$stale" =~ ^[0-9]+$ ]] || die 1 "--stale-after must be a number of minutes"
[[ "$overdue" =~ ^([0-9]+)([smhd])$ ]] || die 1 "--ask-overdue-after must be a number and one of s, m, h or d (30m, 24h, 2d)"
case "${BASH_REMATCH[2]}" in s) overdue_secs=${BASH_REMATCH[1]} ;; m) overdue_secs=$((BASH_REMATCH[1] * 60)) ;; h) overdue_secs=$((BASH_REMATCH[1] * 3600)) ;; d) overdue_secs=$((BASH_REMATCH[1] * 86400)) ;; esac

for t in jq gh git; do need "$t"; done
[ -d "$dir" ] || die 2 "no folder $dir"
# $here, the script's own folder, was resolved before moving into --dir, or a relative
# `bash scripts/patrol.sh --dir <elsewhere>` looks for its .jq files there.
cd "$dir" || exit 2

if [ ${#repos[@]} -eq 0 ] && [ -n "${WHEELHOUSE_REPOS:-}" ]; then
  read -r -a repos <<<"$WHEELHOUSE_REPOS"
fi
if [ ${#repos[@]} -eq 0 ]; then
  [ -f AGENTS.md ] || die 2 "not a Wheelhouse (no AGENTS.md): pass --repo"
  while IFS= read -r name; do
    [ -z "$name" ] || repos+=("$name")
  done < <(wl_repos .)
fi
[ ${#repos[@]} -gt 0 ] || die 1 "no repositories: pass --repo <owner/name>, or name their checkouts under What it reaches"
for r in "${repos[@]}"; do
  [[ "$r" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die 1 "$r is not owner/name"
done

[ -n "$snapshot" ] || snapshot=.wheelhouse/patrol.json
# A snapshot inside the Wheelhouse's .wheelhouse/ folder (directly, or in a
# sub-folder made by hand) is local state: the folder ignores itself in git,
# whether the snapshot is the default or named.
# Resolve the snapshot's folder from its nearest existing ancestor, since
# .wheelhouse/ may not exist yet.
snap_dir=$(dirname "$snapshot")
snap_tail=
while [ ! -d "$snap_dir" ] && [ "$snap_dir" != / ] && [ "$snap_dir" != . ]; do
  snap_tail="/$(basename "$snap_dir")$snap_tail"
  snap_dir=$(dirname "$snap_dir")
done
snap_dir=$(cd -P "$snap_dir" 2>/dev/null && pwd -P)$snap_tail
case "$snap_dir/" in
  "$(pwd -P)/.wheelhouse/"*)
    mkdir -p .wheelhouse || die 3 "could not make .wheelhouse"
    [ -f .wheelhouse/.gitignore ] || printf '*\n' > .wheelhouse/.gitignore
    ;;
esac
old='null'
if [ -f "$snapshot" ]; then
  old=$(jq -c . "$snapshot" 2>/dev/null) || die 3 "the snapshot $snapshot isn't JSON: move it aside to start again"
fi

# gh pr|issue view for each number in $3 (space-separated) that the lists did not return, as a JSON
# list. One that no longer exists (deleted or transferred) is dropped; any other failure is printed
# and fails the read.
view_each() {
  local what="$1" r="$2" numbers="$3" fields="$4" n one out='[]'
  for n in $numbers; do
    if one=$(limited "$WL_GH_SECS" gh "$what" view "$n" -R "$r" --json "$fields" 2>&1); then
      out=$(printf '%s\n%s\n' "$out" "$one" | jq -sc '.[0] + [.[1]]') || return 1
    else
      case "$one" in *"Could not resolve"*) ;; *) echo "gh $what view $n: $one" | head -1; return 1 ;; esac
    fi
  done
  printf '%s\n' "$out"
}

# The numbers the last snapshot had open ($old, kind prs or issues) that are not in the list read now.
vanished() {
  printf '%s\n%s\n' "$old" "$3" | jq -rs --arg r "$1" --arg k "$2" '
    (.[1] | map(.number | tostring)) as $seen
    | ((.[0] // {}).repos[$r][$k] // {}) | to_entries
    | map(select(.value.state == "OPEN") | .key) - $seen | .[]'
}

# One repository's state now: {read, prs, issues, ci}, keyed by number. It reads every open pull
# request and issue (gh pages through them), and the $limit most recently updated closed ones. One
# that was open last time and is in neither is viewed by itself, so its merge or close is never lost.
# The pull request fields leave out commits: its authors take the query past GitHub's node limit.
read_repo() {
  local r="$1" prs issues more branch runs n oid date started
  local pr_fields=number,title,url,state,isDraft,baseRefName,mergeStateStatus,mergeCommit,statusCheckRollup,headRefOid,reviews,createdAt,closedAt
  local issue_fields=number,title,url,state,stateReason,createdAt,closedAt
  started=$(date +%s)
  prs=$(limited "$WL_GH_SECS" gh pr list -R "$r" --state open --limit "$every" --json "$pr_fields" 2>&1) || { echo "gh pr list: $prs" | head -1; return 1; }
  more=$(limited "$WL_GH_SECS" gh pr list -R "$r" --state closed --search sort:updated-desc --limit "$limit" --json "$pr_fields" 2>&1) || { echo "gh pr list: $more" | head -1; return 1; }
  prs=$(printf '%s\n%s\n' "$prs" "$more" | jq -sc add) || return 1
  more=$(view_each pr "$r" "$(vanished "$r" prs "$prs")" "$pr_fields") || { echo "$more"; return 1; }
  prs=$(printf '%s\n%s\n' "$prs" "$more" | jq -sc add) || return 1
  # An open draft's last commit date, which says whether it is stalled.
  while IFS=$'\t' read -r n oid; do
    [ -n "$oid" ] || continue
    date=$(limited "$WL_GH_SECS" gh api "repos/$r/commits/$oid" --jq .commit.committer.date 2>&1) || { echo "gh api commits: $date" | head -1; return 1; }
    prs=$(jq -c --argjson n "$n" --arg o "$oid" --arg d "$date" 'map(if .number == $n then .commits = [{oid: $o, committedDate: $d}] else . end)' <<<"$prs") || return 1
  done < <(jq -r '.[] | select(.state == "OPEN" and .isDraft) | [.number, .headRefOid // ""] | @tsv' <<<"$prs")

  issues=$(limited "$WL_GH_SECS" gh issue list -R "$r" --state open --limit "$every" --json "$issue_fields" 2>&1) || { echo "gh issue list: $issues" | head -1; return 1; }
  more=$(limited "$WL_GH_SECS" gh issue list -R "$r" --state closed --search sort:updated-desc --limit "$limit" --json "$issue_fields" 2>&1) || { echo "gh issue list: $more" | head -1; return 1; }
  issues=$(printf '%s\n%s\n' "$issues" "$more" | jq -sc add) || return 1
  more=$(view_each issue "$r" "$(vanished "$r" issues "$issues")" "$issue_fields") || { echo "$more"; return 1; }
  issues=$(printf '%s\n%s\n' "$issues" "$more" | jq -sc add) || return 1

  branch=$(limited "$WL_GH_SECS" gh repo view "$r" --json defaultBranchRef --jq .defaultBranchRef.name 2>&1) || { echo "gh repo view: $branch" | head -1; return 1; }
  runs=$(limited "$WL_GH_SECS" gh run list -R "$r" --branch "$branch" --limit 20 --json workflowName,status,conclusion,url,headSha 2>&1) || { echo "gh run list: $runs" | head -1; return 1; }
  # On stdin, not as arguments: every open item of a busy repository is past the argument limit.
  printf '%s\n%s\n%s\n' "$prs" "$issues" "$runs" |
    jq -nc --arg branch "$branch" --argjson stale "$stale" --argjson read "$started" -f "$here/patrol-read.jq"
}

# The snapshot and what is read now grow with every open item, so jq takes them from stdin, not as
# arguments.
now='{}'; errors='[]'; status=0
for r in "${repos[@]}"; do
  if state=$(read_repo "$r"); then
    now=$(printf '%s\n%s\n' "$now" "$state" | jq -sc --arg r "$r" '.[0] + {($r): .[1]}')
  else
    errors=$(jq -c --arg r "$r" --arg d "$state" '. + [{kind: "error", repo: $r, detail: $d}]' <<<"$errors")
    # Keep what the last run saw, so the next run compares with it.
    now=$(printf '%s\n%s\n' "$now" "$old" | jq -sc --arg r "$r" '.[0] + {($r): ((.[1] // {}).repos[$r] // null)} | with_entries(select(.value != null))')
    status=3
  fi
done

# The open asks between seats, from ask.sh show --all, keyed by id with whether each is overdue.
# Reports (ask:report) need no answer and are left out. null means asks were not read this run
# (no work graph, no ask.sh, or ask.sh failed): the last run's asks are kept, so nothing is lost
# or reported twice.
asksh=""
for f in "$here/ask.sh" "$here/../../work-graph/scripts/ask.sh"; do
  [ -f "$f" ] && { asksh="$f"; break; }
done
# ask.sh show's reads wait their turn in the bd queue before their limit, so this read gets WL_ASK_SECS
# (90, the wake's bound too), not the 30s of a single call. A kill that lands while ask.sh holds the
# queue's lock costs nothing: a holder that has gone is outvoted at the next call.
asknow='null'
if [ -n "$asksh" ] && [ -d .beads ] && command -v bd >/dev/null 2>&1; then
  shown=$(limited "$WL_ASK_SECS" bash "$asksh" show --all --dir . 2>/dev/null); askrc=$?
  if [ "$askrc" = 0 ] && asknow=$(jq -c --argjson t "$overdue_secs" '
      if type == "object" and (.asks | type) == "array" then
        .asks | map(select(.kind != "report"))
        | map({key: .id, value: {title, ask: .kind, askedBy, assignee, answered, age, ageSeconds,
                                 overdue: (.ageSeconds != null and .ageSeconds >= $t)}}) | from_entries
      else error("no asks list") end' <<<"$shown" 2>/dev/null) && [ -n "$asknow" ]; then :; else
    if [ "$askrc" = 142 ]; then detail="ask.sh show gave up after ${WL_ASK_SECS}s"
    else
      detail=$(limited "$WL_ASK_SECS" bash "$asksh" show --all --dir . 2>&1 >/dev/null | head -1)
      detail="ask.sh show failed: ${detail:-no readable output}"
    fi
    errors=$(jq -c --arg d "$detail" '. + [{kind: "error", source: "asks", detail: $d}]' <<<"$errors")
    asknow='null'; status=3
  fi
fi
# Keep the last asks when they were not read; the first read of them is a baseline.
askold=$(jq -c '.asks // null' <<<"$old")
asksave="$asknow"; [ "$asknow" != null ] || asksave="$askold"

changes='[]'
if [ "$old" != null ]; then
  changes=$(printf '%s\n%s\n%s\n%s\n' "$old" "$now" "$askold" "$asknow" | jq -nc -f "$here/patrol-diff.jq") || die 3 "could not compare with the snapshot"
fi

# How each newly merged pull request was merged: two parents is a merge
# commit; one is a squash (or a rebase, which looks the same).
merged=$(jq -c '[.[] | select(.kind == "pr-merged" and .mergeCommit != null)]' <<<"$changes")
if [ "$merged" != '[]' ]; then
  while IFS=$'\t' read -r r n oid; do
    parents=$(limited "$WL_GH_SECS" gh api "repos/$r/commits/$oid" --jq '.parents | length' 2>/dev/null) || parents=""
    case "$parents" in 2) m=merge ;; 1) m=squash ;; *) m="" ;; esac
    changes=$(jq -c --arg r "$r" --argjson n "$n" --arg m "$m" \
      'map(if .kind == "pr-merged" and .repo == $r and .number == $n then .method = (if $m == "" then null else $m end) else . end)' <<<"$changes")
  done < <(jq -r '.[] | [.repo, .number, .mergeCommit] | @tsv' <<<"$merged")
fi
changes=$(jq -c 'map(del(.mergeCommit))' <<<"$changes")

# Pin bumps due: every seat's include of a GitHub repository pinned to a release commit that has a
# newer release (patrol-pins.jq says which). Prints the due ones as {kind, seat, repo, ...} lines,
# and an error line for a repository git could not read. A pin's key (seat|repo|pin|tag) is what the
# snapshot remembers, so the same bump shows once.
pin_bumps() {
  local m seat url pin tags hit
  local -a manifests=()
  [ -f .agents/harness/plugin.json ] && manifests+=(.agents/harness/plugin.json)
  for m in harnesses/*/.agents/harness/plugin.json; do [ -f "$m" ] && manifests+=("$m"); done
  [ ${#manifests[@]} -gt 0 ] || return 0
  local pins; pins=$(for m in "${manifests[@]}"; do
    if [[ "$m" == harnesses/* ]]; then seat="${m#harnesses/}"; seat="${seat%%/*}"; else seat=desk; fi
    jq -r --arg seat "$seat" --arg m "$m" '.. | objects | select(has("git") and has("ref"))
      | select((.git | type == "string") and (.ref | type == "string"))
      | select((.git | test("^https://github\\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")) and (.ref | test("^[0-9a-f]{40}$")))
      | [.git, .ref, $seat, $m] | @tsv' "$m" 2>/dev/null
  done | sort -u)
  [ -n "$pins" ] || return 0
  local cache; cache=$(mktemp -d) || return 0
  local repo f
  while IFS=$'\t' read -r url pin seat m; do
    [ -n "$url" ] || continue
    repo="${url#https://github.com/}"; repo="${repo%.git}"
    f="$cache/$(printf '%s' "$url" | tr -c 'A-Za-z0-9' _)"
    # One ls-remote for each repository, however many seats pin it; a failure is kept (.err) and
    # reported once.
    if [ ! -f "$f" ] && [ ! -f "$f.err" ]; then
      tags=$(limited "$WL_GH_SECS" git ls-remote --tags "$url" 2>&1) && printf '%s\n' "$tags" > "$f" ||
        printf '%s\n' "$tags" | head -1 > "$f.err"
      [ ! -f "$f.err" ] || jq -nc --arg r "$repo" --arg d "git ls-remote: $(cat "$f.err")" '{kind: "error", repo: $r, detail: $d}'
    fi
    [ -f "$f" ] || continue
    hit=$(jq -Rsc --arg pin "$pin" -f "$here/patrol-pins.jq" "$f" 2>/dev/null) || continue
    [ -n "$hit" ] && [ "$hit" != null ] || continue
    jq -nc --arg seat "$seat" --arg repo "$repo" --arg url "https://github.com/$repo" --arg pin "$pin" --arg m "$m" --argjson hit "$hit" \
      '{kind: "pin-bump-due", seat: $seat, repo: $repo, pinned: $pin, pinned_tag: $hit.pinned_tag, tag: $hit.tag, commit: $hit.commit,
        manifests: [$m], title: ("Bump " + $repo + " pin to " + $hit.tag), url: $url}'
  done <<<"$pins"
  rm -rf "$cache"
}

# Where ynh keeps the plugin's sensors for a seat that includes it: the cache clone at the commit an
# installed harness's record (installed/*.json, resolved[]) names for the plugin's path. The running
# seat's own record comes first (its name is read from the run folder this script sits in:
# $YNH_HOME/run/<seat>/... or $YNH_HOME/run/.snapshots/<source>--<seat>/<hash>/...); then any other
# harness's record, by sha. Prints the sensors folder; nothing when there is none.
find_installed_sensors() {
  local home="${YNH_HOME:-$HOME/.ynh}" sha path c me="" rel
  rel="${here#"$home"/run/}"
  if [ "$rel" != "$here" ]; then
    me="${rel%%/*}"
    [ "$me" != .snapshots ] || { me="${rel#.snapshots/}"; me="${me%%/*}"; me="${me##*--}"; }
  fi
  compgen -G "$home/installed/*.json" >/dev/null || return 0
  while IFS=$'\t' read -r _ sha path; do
    [ -n "$sha" ] && [ -n "$path" ] || continue
    for c in "$home"/cache/*/; do
      [ -x "$c$path/sensors/run-record-sensors.sh" ] || continue
      [ "$(git -C "$c" rev-parse HEAD 2>/dev/null)" = "$sha" ] || continue
      printf '%s\n' "$c$path/sensors"; return 0
    done
  done < <(jq -r --arg me "$me" '. as $r | .resolved[]? | select((.path // "") == "plugins/wheelhouse") | [(($r.name // "") != $me | tostring), .sha, .path] | @tsv' "$home"/installed/*.json 2>/dev/null | sort -u)
}

# The record sensors run before the snapshot is saved, so patrol-alive and guard-log read the
# previous run's time from it.
if [ "$dry" = false ] && [ "$sensors" = true ]; then
  runner=""
  for d in "${WHEELHOUSE_SENSORS_DIR:-}" "$here/../../../sensors" "$(find_installed_sensors)"; do
    [ -n "$d" ] && [ -x "$d/run-record-sensors.sh" ] && { runner="$d/run-record-sensors.sh"; break; }
  done
  if [ -z "$runner" ]; then
    echo "patrol: the record sensors were not found (set WHEELHOUSE_SENSORS_DIR to the plugin's sensors folder, or update the seat so ynh has the plugin's sensors); skipped" >&2
  elif rose=$(bash "$runner" --dir . --out "$(dirname "$snapshot")/record-sensors.json" --patrol-file "$snapshot" --interval "$interval") &&
    jq -e 'type == "array"' <<<"$rose" >/dev/null 2>&1; then
    changes=$(jq -c --argjson r "$rose" '. + $r' <<<"$changes")
  else
    echo "patrol: the record sensors could not be run" >&2
    status=3
  fi
fi

# Close the beads whose pull request has merged, after the sensors have counted them.
if [ "$dry" = false ] && [ "$close" = true ] && [ -d .beads ]; then
  if closed=$(bash "$here/close-merged.sh" --dir . 2>/dev/null) && jq -e 'type == "array"' <<<"$closed" >/dev/null 2>&1; then
    :
  else
    echo "patrol: close-merged.sh could not close every merged bead" >&2
    status=3
  fi
  if jq -e 'type == "array"' <<<"${closed:-}" >/dev/null 2>&1; then
    changes=$(jq -c --argjson c "$closed" '. + [$c[] | select(.result == "closed") | {kind: "bead-closed", bead, pr, sha} + (if .holder then {holder} else {} end)]
      + [$c[] | select(.result == "error") | {kind: "error", bead, pr, detail}]' <<<"$changes")
  fi
fi

# What the last patrol reported as a pin bump due stays quiet; a pin bump that is no longer due drops
# out of the snapshot, so it shows again if it comes due again. A repository git could not read keeps
# its old keys.
reported=$(jq -c '.pins_reported // []' <<<"$old")
due=$(pin_bumps)
pin_news=$(jq -sc --argjson rep "$reported" '
  map(select(.kind == "pin-bump-due")) as $due
  | ($due | map(select((.seat + "|" + .repo + "|" + .pinned + "|" + .tag) as $k | ($rep | index($k)) == null))) as $news
  | {news: $news,
     keys: ($due | map(.seat + "|" + .repo + "|" + .pinned + "|" + .tag))}' <<<"$due")
pin_errors=$(jq -sc 'map(select(.kind == "error"))' <<<"$due")
changes=$(jq -c --argjson p "$pin_news" --argjson e "$pin_errors" '. + $p.news + $e' <<<"$changes")
[ "$pin_errors" = '[]' ] || status=3
keys=$(jq -c --argjson p "$pin_news" --argjson e "$pin_errors" --argjson rep "$reported" '
  ($e | map(.repo)) as $bad
  | $p.keys + ($rep | map(select((split("|")[1]) as $r | $bad | index($r))))
  | unique' <<<'null')

if [ "$dry" = false ]; then
  printf '%s\n' "$now" | jq -c --argjson at "$(date +%s)" --argjson i "$interval" --argjson pins "$keys" --argjson asks "$asksave" '{at: $at, interval_minutes: $i, repos: ., pins_reported: $pins} + (if $asks == null then {} else {asks: $asks} end)' > "$snapshot.new" && mv "$snapshot.new" "$snapshot" ||
    die 3 "could not write the snapshot $snapshot"
fi

jq -c --argjson e "$errors" '. + $e' <<<"$changes"
[ "$old" != null ] || [ "$dry" = true ] || echo "patrol: first run, snapshot saved to $snapshot; nothing to compare with yet" >&2
exit "$status"
