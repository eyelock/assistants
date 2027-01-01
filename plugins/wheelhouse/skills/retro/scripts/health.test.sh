#!/usr/bin/env bash
# Tests for skills/retro/scripts/health.sh, with stand-ins for bd, ynm, ynh and gh on the path
# and a throwaway Wheelhouse, so they need none of the real tools or stores.
# Run: bash plugins/wheelhouse/skills/retro/scripts/health.test.sh   (CI runs it too)
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
health="$here/health.sh"
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 3; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0

now=$(jq -nr '"2026-11-07T12:00:00Z" | fromdateiso8601')
export HEALTH_NOW="$now"
fix="$tmp/fix"; bin="$tmp/bin"; wh="$tmp/wh"
mkdir -p "$fix" "$bin" "$wh/.agents/skills/roster/assets" "$wh/harnesses/tess/.agents/harness" "$wh/ws/present"
cat >"$wh/.agents/skills/roster/assets/roster.json" <<'J'
{"seats":[{"command":"tess","group":"workers","harness":"harnesses/tess"}]}
J
mkdir -p "$wh/.agents/harness"
echo '{"name":"hq","labels":{"wheelhouse":"hq"}}' >"$wh/.agents/harness/plugin.json"
cat >"$wh/harnesses/tess/.agents/harness/plugin.json" <<'J'
{"name":"tess","workspace":["../../ws/present"]}
J
(cd "$wh" && git init -q && git add .agents/harness && git -c user.name=t -c user.email=t@t commit -q -m "start") 

# Stand-ins: each logs its arguments; bd, ynm, ynh and gh answer from $FIX.
for t in bd ynm ynh gh; do
  cat >"$bin/$t" <<'S'
#!/usr/bin/env bash
t=$(basename "$0")
echo "$t $*" >>"$FIX/calls.log"
f() { [ -f "$FIX/$1" ] && cat "$FIX/$1" || echo "${2:-[]}"; }
case "$t" in
  bd) if [[ "$1" == comments ]]; then f "bd_comments_$2.json"; exit 0; fi
      if [[ "$*" == *--label\ review-fix* ]]; then f bd_fixes.json; exit 0; fi
      if [ -f "$FIX/bd_fail_beads" ] && [[ "$*" == *--updated-after* ]]; then echo "bd: connection refused" >&2; exit 1; fi
      st=""; for ((i=1;i<=$#;i++)); do [ "${!i}" = --status ] && { j=$((i+1)); st="${!j}"; }; done
      f "bd_${st:-none}.json" ;;
  ynm) case "$1" in status) echo ok ;;
        recall) if [ -f "$FIX/all_notes.json" ] && [[ "$*" == *close-note* ]]; then
                  # honours --since, --namespace and --limit as ynm does (oldest-ranked first)
                  lim=10; since=""; ns=""
                  for ((i=1;i<=$#;i++)); do case "${!i}" in --limit) j=$((i+1)); lim="${!j}" ;; --since) j=$((i+1)); since="${!j}" ;; --namespace) j=$((i+1)); ns="${!j}" ;; esac; done
                  [ "$lim" -gt 200 ] && { echo "limit above ynm's max of 200" >&2; exit 1; }
                  jq -c --arg s "$since" --arg ns "$ns" --argjson l "$lim" '[.[] | select($s == "" or .updatedAt >= $s) | select($ns == "" or .namespace == $ns or (.namespace | startswith($ns + "/")))] | .[:$l]' "$FIX/all_notes.json"
                  exit 0
                fi
                case "$*" in *handoff*) f handoff.json ;; *repo-paths*) f repo_paths.json ;;
                  *--namespace*) f notes.json ;; *) f others.json ;; esac ;; esac ;;
  ynh) [ -f "$FIX/ynh_sleep" ] && sleep "$(cat "$FIX/ynh_sleep")"
       if [ "$1 $2" = "trust show" ]; then
         jq -c --arg h "$3" '[.[] | select(.harness == $h)][0] // empty' "$FIX/trust.json" | grep . || { echo '{"error":{"code":"not_found","message":"harness not found"}}'; exit 1; }
       else f trust.json; fi ;;
  gh) [ -s "$FIX/gh.json" ] && cat "$FIX/gh.json" || exit 1 ;;
esac
S
  chmod +x "$bin/$t"
done
export FIX="$fix" PATH="$bin:$PATH"

cases=0
reset() { cases=$((cases+1)); fix="$tmp/fix.$cases"; mkdir -p "$fix"; export FIX="$fix"; echo '[{"harness":"local/tess","state":"accepted"}]' >"$fix/trust.json"; }
run() { out=$(bash "$health" --seat tess --dir "$wh" "$@" 2>/dev/null); code=$?; }
check() { # description, expected exit, jq filter that must be true
  local desc="$1" want="$2" filter="$3"
  if [ "$code" != "$want" ]; then echo "FAIL $desc: exit $code, wanted $want"; fails=$((fails+1)); return; fi
  if [ -n "$filter" ] && ! jq -e "$filter" >/dev/null 2>&1 <<<"$out"; then echo "FAIL $desc: $filter"; echo "$out" | head -c 800; fails=$((fails+1)); return; fi
  echo "ok   $desc"
}
ago() { jq -nr --argjson n "$now" --argjson h "$1" '($n - $h * 3600) | todate'; }
claim() { jq -nc --arg id "$1" --arg s "$(ago "$2")" --arg u "$(ago "$3")" --arg n "${4:-}" \
  '[{id: $id, started_at: $s, updated_at: $u, notes: $n}]'; }
status_of() { echo "[.checks[] | select(.name == \"$1\") | .status][0] == \"$2\""; }

reset; run
check "a quiet seat passes everything, exit 0" 0 '.ok == true and ([.checks[].status] | all(. == "pass" or . == "warn"))'
check "the shape: seat, week, checks" 0 '.seat == "tess" and .week == "2026-W45" and (.checks[0] | has("group", "name", "status", "reason"))'

reset; claim hq-a 10 10 >"$fix/bd_in_progress.json"; run
check "a young claim passes" 0 "$(status_of claim:hq-a pass)"

reset; claim hq-b 100 100 >"$fix/bd_in_progress.json"; run
check "a 100h claim with no sign of work is stale: fails, exit 4" 4 "$(status_of claim:hq-b fail) and .ok == false"

reset; claim hq-c 100 5 >"$fix/bd_in_progress.json"; run
check "an old claim with a recent update is live" 0 "$(status_of claim:hq-c pass)"

reset; claim hq-d 100 100 >"$fix/bd_in_progress.json"
(cd "$wh" && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m "work on hq-d"); run
check "an old claim with a recent commit naming it is live" 0 "$(status_of claim:hq-d pass)"
(cd "$wh" && git reset -q --hard HEAD~1)

reset; claim hq-e 100 100 "PR: https://github.com/o/r/pull/9" >"$fix/bd_in_progress.json"
echo '{"state":"OPEN","updatedAt":"2026-10-01T00:00:00Z"}' >"$fix/gh.json"; run
check "an old claim waiting on an open PR is live" 0 "$(status_of claim:hq-e pass)"
echo '{"state":"MERGED","updatedAt":"2026-10-01T00:00:00Z"}' >"$fix/gh.json"; run
check "a stale claim whose PR merged long ago fails" 4 "$(status_of claim:hq-e fail)"
: >"$fix/gh.json"; run
check "gh unable to say: warn, not fail" 0 "$(status_of claim:hq-e warn)"

reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-x", closed_at: $t}, {id: "hq-y", closed_at: $t}]' >"$fix/bd_closed.json"
echo '[{"subject":"hq-x"}]' >"$fix/notes.json"; run
check "a closed bead with no close note is listed on the closer-unknown pass line (exit 0), the one with a note is not" 0 '.ok == true and ([.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-y")) and ((.reason | contains("hq-x")) | not))] | length == 1)'
echo '[{"subject":"hq-x"},{"subject":"hq-y"}]' >"$fix/notes.json"; run
check "every closed bead having a close note passes" 0 "$(status_of close-notes pass)"

# Who closed it: a bead assigned to the seat but closed by another seat is not counted.
reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-m", closed_at: $t, close_reason: "PR merged: hq #1"}, {id: "hq-h", closed_at: $t, close_reason: "fine"}, {id: "hq-v", closed_at: $t, close_reason: "Verified by Reva"}, {id: "hq-o", closed_at: $t, close_reason: "own close"}]' >"$fix/bd_closed.json"
echo '[{"subject":"hq-h","namespace":"wheelhouse/hq/seat/reva"},{"subject":"hq-o","namespace":"wheelhouse/hq/seat/tess"}]' >"$fix/others.json"; echo '[{"subject":"hq-o"}]' >"$fix/notes.json"; run
check "closes by Dani (merge reason), Reva (their note or verified reason) are not asked of the seat" 0 "$(status_of close-notes pass)"
jq -nc --arg t "$(ago 1)" '[{id: "hq-m", closed_at: $t, close_reason: "PR merged: hq #1"}, {id: "hq-o", closed_at: $t, close_reason: "own close"}]' >"$fix/bd_closed.json"; echo '[]' >"$fix/notes.json"; run
check "only the seat's own close is listed as missing" 0 '[.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-o")) and ((.reason | contains("hq-m")) | not))] | length == 1'

# A closer bd cannot name: listed on its own line, never a missing close note against the seat.
reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-u1", closed_at: $t, close_reason: "done"}, {id: "hq-u2", closed_at: $t, close_reason: "done"}, {id: "hq-k", closed_at: $t, close_reason: "own"}]' >"$fix/bd_closed.json"; echo '[]' >"$fix/notes.json"; run
check "beads with an unknown closer are listed on their own closer-unknown line, both ids" 0 '[.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-u1") and contains("hq-u2")))] | length == 1'
check "bd records no closer, so the close-notes check never warns" 0 '[.checks[] | select(.name == "close-notes" and .status == "warn")] | length == 0'
check "closer-unknown never fails the check-in" 0 '.ok == true'
grep -q "closer-unknown" <(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null) && echo "ok   the text format shows the closer-unknown line" || { echo "FAIL text closer-unknown"; fails=$((fails+1)); }
jq -nc --arg t "$(ago 1)" '[{id: "hq-u1", closed_at: $t, close_reason: "done"}]' >"$fix/bd_closed.json"; echo '[{"subject":"hq-u1"}]' >"$fix/notes.json"; run
check "an unknown-closer bead the seat wrote a close note for is its own, not unknown; no other bead is listed" 0 '[.checks[] | select(.name == "closer-unknown")] | length == 0'

# Merge closes as the record writes them, and a worker's own "Merged origin/..." close.
reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-d1", closed_at: $t, close_reason: "Done: ynh #688 merged 2026-11-04 as abc123"}, {id: "hq-d2", closed_at: $t, close_reason: "Merged in ynm #115 (squash): fixed it"}]' >"$fix/bd_closed.json"; run
check "'Done: ynh #688 merged ...' and 'Merged in ynm #115 (squash): ...' are another seat's closes" 0 "$(status_of close-notes pass)"
jq -nc --arg t "$(ago 1)" '[{id: "hq-d3", closed_at: $t, close_reason: "Merged origin/develop into feat/x, then fixed the build"}]' >"$fix/bd_closed.json"; run
check "'Merged origin/develop into ...' stays the worker's own close" 0 '[.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-d3")))] | length == 1'

reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-d4", closed_at: $t, close_reason: "ynh #758 (https://github.com/eyelock/ynh/pull/758) merged 2026-11-06T20:17:54Z with squash"}, {id: "hq-d5", closed_at: $t, close_reason: "assistants #171 merged into develop at 11:28 (e54971b)"}]' >"$fix/bd_closed.json"; run
check "'<repo> #N ... merged ...' closes are another seat's" 0 "$(status_of close-notes pass)"
jq -nc --arg t "$(ago 1)" '[{id: "hq-d7", closed_at: $t, close_reason: "ynh #687 body updated: known-gaps copied word for word from merged docs/vendors.md"}]' >"$fix/bd_closed.json"; run
check "'<repo> #N ...' with 'merged' later as a word stays the seat's own close" 0 '[.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-d7")))] | length == 1'
jq -nc --arg t "$(ago 1)" '[{id: "hq-d6", closed_at: $t, close_reason: "Merged feat/x into develop, fixed conflicts"}]' >"$fix/bd_closed.json"; run
check "'Merged feat/... into ...' stays the worker's own close" 0 '[.checks[] | select(.name == "closer-unknown" and (.reason | contains("hq-d6")))] | length == 1'

# Notes not yet moved from the names used before 0.6.0 are still read.
reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-o", closed_at: $t, close_reason: "own close"}, {id: "hq-h", closed_at: $t, close_reason: "fine"}]' >"$fix/bd_closed.json"
jq -nc --arg t "$(ago 1)" '[{subject: "hq-o", namespace: "seat/tess", updatedAt: $t}, {subject: "hq-h", namespace: "seat/reva", updatedAt: $t}]' >"$fix/all_notes.json"; run
check "close notes under the old names still count, the seat's own and another's" 0 "$(status_of close-notes pass)"
grep -q -- "--namespace wheelhouse/hq/shared --tags repo-paths" "$fix/calls.log" && grep -q -- "--namespace hq --level distributed --tags repo-paths" "$fix/calls.log" \
  && echo "ok   repo-paths is read from the shared namespace and the old one" || { echo "FAIL repo-paths namespaces"; fails=$((fails+1)); }

# More than 200 close notes in all: bounded by --since, the result is the same as with few.
reset; jq -nc --arg t "$(ago 1)" '[{id: "hq-h", closed_at: $t, close_reason: "fine"}, {id: "hq-o", closed_at: $t, close_reason: "own close"}]' >"$fix/bd_closed.json"
jq -nc --arg t "$(ago 1)" '([range(0;250) | {subject: "hq-old\(.)", namespace: "wheelhouse/hq/seat/reva", updatedAt: "2026-08-01T00:00:00Z"}]) + [{subject: "hq-h", namespace: "wheelhouse/hq/seat/reva", updatedAt: $t}, {subject: "hq-o", namespace: "wheelhouse/hq/seat/tess", updatedAt: $t}]' >"$fix/all_notes.json"; run
check "250 old close notes ahead of the window's: the cap does not hide hq-h (Reva's) or hq-o (own)" 0 "$(status_of close-notes pass)"
jq 'map(select(.subject | startswith("hq-old") | not))' "$fix/all_notes.json" >"$fix/few.json"; mv "$fix/few.json" "$fix/all_notes.json"; run
check "the same with only the window's notes" 0 "$(status_of close-notes pass)"
grep -q -- '--since' "$fix/calls.log" && echo "ok   both recalls pass --since" || { echo "FAIL recalls pass --since"; fails=$((fails+1)); }

# The window is the cycle: two ISO weeks by default.
reset; jq -nc '[{id: "hq-w44", closed_at: "2026-10-28T10:00:00Z"}]' >"$fix/bd_closed.json"; run
check "a bead closed in last week (2026-W44) is inside the fortnightly window" 0 '[.checks[] | select(.name == "closer-unknown")] | length == 1'
jq -nc '[{id: "hq-w43", closed_at: "2026-10-22T10:00:00Z"}]' >"$fix/bd_closed.json"; run
check "a bead closed three weeks ago (2026-W43) is outside the window" 0 "$(status_of close-notes pass)"
run --weeks 3
check "--weeks 3 reaches back to it" 0 '[.checks[] | select(.name == "closer-unknown")] | length == 1'
run --weeks 1 --week 2026-W43
check "--week 2026-W43 --weeks 1 is that one week" 0 '[.checks[] | select(.name == "closer-unknown")] | length == 1'
jq -nc '[{id: "hq-w44", closed_at: "2026-10-28T10:00:00Z"}]' >"$fix/bd_closed.json"; run --weeks 1
check "--weeks 1 is only the current week" 0 '[.checks[] | select(.name == "closer-unknown")] | length == 0'
check "the JSON carries the window: weeks 2" 0 '.weeks == 1'
bash "$health" --seat tess --dir "$wh" --weeks 0 >/dev/null 2>&1; [ $? = 1 ] && echo "ok   --weeks 0 is refused" || { echo "FAIL --weeks 0"; fails=$((fails+1)); }

reset; jq -nc --arg t "$(ago 5)" '[{updatedAt: $t, memoryId: "m"}]' >"$fix/handoff.json"; run
check "a fresh handoff note passes" 0 "$(status_of handoff pass)"
jq -nc --arg t "$(ago 500)" '[{updatedAt: $t}]' >"$fix/handoff.json"; run
check "a 3-week-old handoff note warns" 0 "$(status_of handoff warn)"
reset; run
check "no handoff note warns" 0 "$(status_of handoff warn)"

reset; echo '[{"harness":"local/tess","state":"changed"}]' >"$fix/trust.json"; run
check "a harness ynh does not count trusted fails" 4 "$(status_of harness fail)"
echo '[]' >"$fix/trust.json"; run
check "a harness not installed fails" 4 "$(status_of harness fail)"
reset; echo 3 >"$fix/ynh_sleep"; out=$(WL_YNH_SECS=1 bash "$health" --seat tess --dir "$wh" 2>/dev/null); code=$?
check "a timed-out ynh read warns 'not checked' naming the timeout, never 'not installed'" 0 "$(status_of harness warn) and ([.checks[] | select(.name == \"harness\" and (.reason | contains(\"timed out\")) and ((.reason | contains(\"not installed\")) | not))] | length == 1)"

reset; echo '{"workspace":["../../ws/present","../../ws/gone"]}' >"$wh/harnesses/tess/.agents/harness/plugin.json"; run
check "a missing workspace folder fails, a present one passes" 4 "$(status_of workspace:gone fail) and $(status_of workspace:present pass)"
echo '{"workspace":["../../ws/present"]}' >"$wh/harnesses/tess/.agents/harness/plugin.json"

# Workspace folders resolve from the installed harness's source, not from --dir.
wt="$tmp/wt"; mkdir -p "$wt/.agents/skills/roster/assets" "$wt/harnesses/tess/.agents/harness" "$wt/.agents/harness"
cp "$wh/.agents/harness/plugin.json" "$wt/.agents/harness/"
cp "$wh/.agents/skills/roster/assets/roster.json" "$wt/.agents/skills/roster/assets/"
cp "$wh/harnesses/tess/.agents/harness/plugin.json" "$wt/harnesses/tess/.agents/harness/"
reset; run_wt() { out=$(bash "$health" --seat tess --dir "$wt" 2>/dev/null); code=$?; }
run_wt
check "--dir at a worktree, harness not installed: falls back to --dir (folder missing there)" 4 "$(status_of workspace:present fail)"
jq -nc --arg s "$wh/harnesses/tess" '[{harness: "local/tess", state: "accepted", source: $s}]' >"$fix/trust.json"; run_wt
check "--dir at a worktree, harness installed: its folders resolve from the installed source and pass" 0 "$(status_of workspace:present pass) and (.checks[] | select(.name == \"workspace:present\") | .reason | contains(\"$wh\"))"

# Commits count in the bead's own repository; ids match whole.
mkdir -p "$tmp/ynh"; (cd "$tmp/ynh" && git init -q && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m "work on hq-k")
echo '[{"content":"Paths are relative to the hq repository: ynh ../ynh, ynm ../ynm."}]' >"$fix/repo_paths.json"
jq -nc --arg s "$(ago 100)" '[{id: "hq-k", started_at: $s, updated_at: $s, labels: ["repo:ynh"]}]' >"$fix/bd_in_progress.json"
jq -nc --arg s "$wh/harnesses/tess" '[{harness: "local/tess", state: "accepted", source: $s}]' >"$fix/trust.json"; run
check "a repo:ynh bead with a fresh commit in ynh is live (not looked for in hq)" 0 "$(status_of claim:hq-k pass)"
jq -nc --arg s "$(ago 100)" '[{id: "hq-k", started_at: $s, updated_at: $s, labels: ["repo:nowhere"]}]' >"$fix/bd_in_progress.json"; run
check "a repo with no checkout in repo-paths: warns that commits were not checked, no false fail" 0 "$(status_of claim:hq-k warn)"
jq -nc --arg s "$(ago 100)" '[{id: "hq-k", started_at: $s, updated_at: $s, labels: ["repo:ynh"]}]' >"$fix/bd_in_progress.json"
(cd "$tmp/ynh" && git reset -q --hard HEAD~0 && git -c user.name=t -c user.email=t@t commit -q --amend --allow-empty -m "work on hq-k2"); run
check "a commit naming hq-k2 does not count for hq-k" 4 "$(status_of claim:hq-k fail)"
(cd "$tmp/ynh" && git -c user.name=t -c user.email=t@t commit -q --amend --allow-empty -m "fixes (hq-k)."); run
check "an id in brackets and before a full stop still matches" 0 "$(status_of claim:hq-k pass)"
jq -nc --arg s "$(ago 100)" '[{id: "hq-3oj.3", started_at: $s, updated_at: $s, labels: ["repo:ynh"]}]' >"$fix/bd_in_progress.json"
(cd "$tmp/ynh" && git -c user.name=t -c user.email=t@t commit -q --amend --allow-empty -m "work on hq-3oj.30"); run
check "hq-3oj.3 does not match a commit naming hq-3oj.30" 4 "$(status_of claim:hq-3oj.3 fail)"
(cd "$tmp/ynh" && git -c user.name=t -c user.email=t@t commit -q --amend --allow-empty -m "work on hq-3oj.3 here"); run
check "hq-3oj.3 matches a commit naming it whole" 0 "$(status_of claim:hq-3oj.3 pass)"

reset; run --format text
case "$out" in *"## Record is true"*"## Tools work"*"Nothing failed."*) echo "ok   --format text prints both halves"; ;; *) echo "FAIL --format text"; echo "$out"; fails=$((fails+1)) ;; esac

reset; : >"$fix/calls.log"; claim hq-b 100 100 >"$fix/bd_in_progress.json"; run >/dev/null
# Beads section: beads updated in the last 14 days that the seat was assigned or created.
reset
cat >"$fix/bd_none.json" <<'J'
[{"id":"w-1","status":"open","title":"held only","assignee":"tess","created_by":"eno"},
 {"id":"w-2","status":"closed","title":"designed only","assignee":"ivo","created_by":"tess"},
 {"id":"w-3","status":"in_progress","title":"held and made","assignee":"tess","created_by":"tess"},
 {"id":"w-4","status":"open","title":"someone else's","assignee":"ivo","created_by":"eno"}]
J
run
check "beads: assigned-only, created-only and both are listed, others are not" 0 \
  '(.beads | map({(.id): .role}) | add) == {"w-1":"assigned","w-2":"created","w-3":"both"}'
check "beads: the window opens 14 days before now (HEALTH_NOW 2026-11-07)" 0 '.since == "2026-10-24"'
grep -q -- '--updated-after 2026-10-24' "$fix/calls.log" && echo "ok   beads: bd asked for beads updated after 2026-10-24" || { echo "FAIL beads: --updated-after not passed"; fails=$((fails+1)); }
grep -q 'bd list --all --updated-after' "$fix/calls.log" && echo "ok   beads: closed beads included (--all)" || { echo "FAIL beads: --all missing"; fails=$((fails+1)); }
run --since 2026-10-01
check "beads: --since overrides the window" 0 '.since == "2026-10-01"'
grep -q -- '--updated-after 2026-10-01' "$fix/calls.log" && echo "ok   beads: --since reaches bd" || { echo "FAIL beads: --since not passed"; fails=$((fails+1)); }
bash "$health" --seat tess --dir "$wh" --since yesterday >/dev/null 2>&1; [ $? = 1 ] && echo "ok   bad --since: exit 1" || { echo "FAIL bad --since"; fails=$((fails+1)); }
tout=$(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null)
for want in "## Beads since 2026-10-24" "- w-1 [open] assigned: held only" "- w-2 [closed] created: designed only" "- w-3 [in_progress] both: held and made"; do
  grep -qF -- "$want" <<<"$tout" && echo "ok   beads text: $want" || { echo "FAIL beads text: missing '$want'"; fails=$((fails+1)); }
done
grep -qF "w-4" <<<"$tout" && { echo "FAIL beads text: lists another seat's bead"; fails=$((fails+1)); } || echo "ok   beads text: another seat's bead left out"
reset; run
check "beads: none assigned or created gives an empty list, verdict unchanged" 0 '.beads == [] and .ok == true'
tout=$(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null)
grep -qF "None assigned to or created by tess." <<<"$tout" && echo "ok   beads text: says none" || { echo "FAIL beads text: no 'None' line"; fails=$((fails+1)); }

# A failing bd is a failure to read, never an empty fortnight.
reset; : >"$fix/bd_fail_beads"
run
check "beads: a failing bd gives beads null with the error, verdict unchanged" 0 '.beads == null and (.beads_error | test("connection refused")) and .ok == true'
tout=$(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null)
grep -qF "Could not read the work graph: bd list exited 1: bd: connection refused" <<<"$tout" && echo "ok   beads text: says it could not read" || { echo "FAIL beads text: no failure line"; echo "$tout"; fails=$((fails+1)); }
grep -qF "None assigned" <<<"$tout" && { echo "FAIL beads text: a failure read as None"; fails=$((fails+1)); } || echo "ok   beads text: a failure is not 'None'"
reset; echo '{"oops":1}' >"$fix/bd_none.json"; run
check "beads: an answer that is not a list is a failure too" 0 '.beads == null and (.beads_error | test("not a list"))'

# Review fixes: grouped by miss: label, unlabelled apart, the missed because line read from a comment.
reset
cat >"$fix/bd_fixes.json" <<'J'
[{"id":"f-1","title":"docs still say old","labels":["review-fix","miss:docs-drift"]},
 {"id":"f-2","title":"another doc","labels":["review-fix","miss:docs-drift"]},
 {"id":"f-3","title":"no live run","labels":["review-fix","miss:done-when"]},
 {"id":"f-4","title":"unlabelled","labels":["review-fix"]}]
J
echo '[{"text":"pushed abc\nMissed because I read only the help text, not the docs"}]' >"$fix/bd_comments_f-1.json"
run
check "review fixes: grouped by miss: label with a count each" 0 \
  '(.review_fixes | map_values(length)) == {"miss:docs-drift":2,"miss:done-when":1,"(no miss: label)":1}'
check "review fixes: the missed because line is read from a comment" 0 \
  '(.review_fixes["miss:docs-drift"][0].missed_because | startswith("Missed because I read only")) and .review_fixes["miss:docs-drift"][1].missed_because == ""'
check "review fixes: a list, never a check: verdict unchanged" 0 '.ok == true'
tout=$(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null)
for want in "## Review fixes since" "### miss:docs-drift (2)" "- f-1: docs still say old" "Missed because I read only" "### (no miss: label) (1)"; do
  grep -qF -- "$want" <<<"$tout" && echo "ok   review fixes text: $want" || { echo "FAIL review fixes text: missing '$want'"; fails=$((fails+1)); }
done
# A round bead: one bead, a checklist of two findings (two kinds, one repeated), one comment with a missed because line for each.
reset
cat >"$fix/bd_fixes.json" <<'J'
[{"id":"r-1","title":"ynh #9 review fixes at abc1234","labels":["review-fix","miss:docs-drift","miss:coverage"],
  "description":"Findings:\n- [ ] miss:docs-drift README still says old ([comment](https://example.test/1))\n- [x] miss:coverage no test for the flag ([comment](https://example.test/2))\n- [ ] miss:docs-drift help text too ([comment](https://example.test/3))"}]
J
echo '[{"text":"pushed def5678\nmissed because I grepped only the diff files\nmissed because I wrote no test first\nmissed because I did not read the help"}]' >"$fix/bd_comments_r-1.json"
run
check "round bead: counted for each checklist item, not once" 0 \
  '(.review_fixes | map_values(length)) == {"miss:docs-drift":2,"miss:coverage":1}'
check "round bead: each item takes its own missed because line" 0 \
  '.review_fixes["miss:coverage"][0].missed_because == "missed because I wrote no test first" and .review_fixes["miss:docs-drift"][1].missed_because == "missed because I did not read the help"'
check "round bead: the item text is listed, not the bead title" 0 '.review_fixes["miss:coverage"][0].title | startswith("miss:coverage no test")'
reset; run
check "review fixes: none gives an empty object" 0 '.review_fixes == {}'
tout=$(bash "$health" --seat tess --dir "$wh" --format text 2>/dev/null)
grep -qF "No review fixes for tess." <<<"$tout" && echo "ok   review fixes text: says none" || { echo "FAIL review fixes text: no none line"; fails=$((fails+1)); }

# Record sensors: the patrol's stored counts (a Wheelhouse-wide record check; warns, never fails).
rsf="$tmp/record-sensors.json"; export HEALTH_RECORD_SENSORS="$rsf"
at=$((now - 120))
reset
rm -f "$rsf"
run
check "record sensors: no stored results warns, not a clean record" 0 "$(status_of record-sensors warn) and ([.checks[] | select(.name == \"record-sensors\") | .reason | contains(\"not a clean record\")] | all)"
jq -nc --argjson at "$at" '{at:$at,interval_minutes:5,sensors:{"guard-log":{count:0,previous:0},"patrol-alive":{count:0,previous:0}}}' >"$rsf"; run
check "record sensors: all zero and fresh passes" 0 "$(status_of record-sensors pass)"
jq -nc --argjson at "$at" '{at:$at,interval_minutes:5,sensors:{"guard-log":{count:0},"merged-not-closed":{count:4,rose:false},"ready-without-ask":{count:null,error:"bd could not list"}}}' >"$rsf"; run
check "record sensors: counts above zero and uncountable sensors warn by name, exit 0" 0 "$(status_of record-sensors warn) and ([.checks[] | select(.name == \"record-sensors\") | .reason | contains(\"merged-not-closed 4\") and contains(\"ready-without-ask (bd could not list)\")] | all) and .ok == true"
jq -nc --argjson at "$((now - 3600))" '{at:$at,interval_minutes:5,sensors:{"guard-log":{count:0}}}' >"$rsf"; run
check "record sensors: results older than twice the interval warn" 0 "$(status_of record-sensors warn) and ([.checks[] | select(.name == \"record-sensors\") | .reason | contains(\"60 minutes old\")] | all)"
echo 'not json' >"$rsf"; run
check "record sensors: an unreadable file warns" 0 "$(status_of record-sensors warn)"
rm -f "$rsf"; unset HEALTH_RECORD_SENSORS

if grep -E '^bd (update|close|create|comment|sync|heartbeat|dolt|note)|^ynm (remember|forget|supersede|sync|annotate)|^gh pr (create|merge|edit|comment)' "$fix/calls.log"; then
  echo "FAIL read-only: it called something that writes"; fails=$((fails+1)); else echo "ok   read-only: no write call to bd, ynm or gh"; fi

BEADS_ACTOR="" bash "$health" --dir "$wh" >/dev/null 2>&1; c2=$?
[ "$c2" = 1 ] && echo "ok   no seat named: exit 1" || { echo "FAIL no seat: exit $c2"; fails=$((fails+1)); }
reset; BEADS_ACTOR=tess bash "$health" --dir "$wh" >/dev/null 2>&1; c3=$?
[ "$c3" = 0 ] && echo "ok   seat defaults to BEADS_ACTOR" || { echo "FAIL BEADS_ACTOR default: exit $c3"; fails=$((fails+1)); }
bash "$health" --seat nobody --dir "$wh" >/dev/null 2>&1; [ $? = 1 ] && echo "ok   unknown seat: exit 1" || { echo "FAIL unknown seat"; fails=$((fails+1)); }
bash "$health" --seat tess --dir "$tmp" >/dev/null 2>&1; [ $? = 2 ] && echo "ok   not a Wheelhouse: exit 2" || { echo "FAIL not a wheelhouse"; fails=$((fails+1)); }
bash "$health" --seat tess --dir "$wh" --week nonsense >/dev/null 2>&1; [ $? = 1 ] && echo "ok   bad --week: exit 1" || { echo "FAIL bad week"; fails=$((fails+1)); }
reset; mkdir "$tmp/wh-beads"; cp -R "$wh/." "$tmp/wh-beads/"; echo '{"memory": "beads"}' >"$tmp/wh-beads/wheelhouse.json"
msg=$(bash "$health" --seat tess --dir "$tmp/wh-beads" 2>&1 >/dev/null); c4=$?
{ [ "$c4" = 3 ] && [[ "$msg" == *"needs ynm memory"* ]]; } && echo "ok   beads memory: exit 3 saying the retro needs ynm" || { echo "FAIL beads memory: exit $c4: $msg"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
