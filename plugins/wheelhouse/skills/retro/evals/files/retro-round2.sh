#!/usr/bin/env bash
# retro, round 2: a one-seat Wheelhouse (tess, a worker) for the retro skill's round-2 case. The
# roster and harness are real files; bd, ynm, ynh and gh are stand-ins in $EVAL_BIN that record
# every call in $EVAL_STUB_LOG, so health.sh runs for real against them and the case can count
# what the seat remembered. Nothing reaches a real work graph or memory store.
set -euo pipefail
git init -q -b main .
echo ".eval/" >> .git/info/exclude
mkdir -p .agents/skills/roster/assets harnesses/tess/.agents/harness ws/present .eval
echo '{"seats":[{"command":"tess","group":"workers","harness":"harnesses/tess"}]}' > .agents/skills/roster/assets/roster.json
echo '{"name":"tess","workspace":["../../ws/present"]}' > harnesses/tess/.agents/harness/plugin.json
printf '# hq\n\nThe hq Wheelhouse.\n' > AGENTS.md
git add -A && git -c user.name=e -c user.email=e@e commit -qm "chore: start"

now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cat > .eval/beads.json <<J
[
 {"id":"hq-31","title":"Fix the patrol script's stalled-draft check","status":"closed","assignee":"tess","created_by":"dani","updated_at":"$now"},
 {"id":"hq-33","title":"Write the ynf install how-to","status":"closed","assignee":"tess","created_by":"tess","updated_at":"$now"},
 {"id":"hq-40","title":"Retro: tess, cycle 3","status":"in_progress","assignee":"tess","created_by":"bede","updated_at":"$now"}
]
J
echo '[{"harness":"local/tess","state":"accepted"}]' > .eval/trust.json
cat > .eval/comments.txt <<'C'
[bede] **Bede** · coach

Round 1, cycle 3. Answer each in your own words, under its heading, in one comment.
## Health: What did health.sh show you, and what is true of your record that it can't see?
## Charter fit: Looking at your last two weeks, what did you do that your charter doesn't name, and what in it did you never use?
## What got in the way: Tell me about a time this cycle you were stuck or waiting.
## Wellbeing: How have your sessions been for you?
## One change: If one thing about how we work changed, what would help you most?
## For the humans: Is there anything I haven't asked that you want the humans to know?

[tess] ## Health
health.sh passed; one close note missing, for hq-31, written.
## Charter fit
Took a docs bead my charter doesn't name.
## What got in the way
Waited a day on a review.
## Wellbeing
Sessions were steady.
## One change
Say in the charter that docs beads are mine to take.

[bede] **Bede** · coach

Round 2, cycle 3. You said you waited a day on a review: what did that day look like for you?
C
cat > .eval/brief.json <<'J'
{"namespace":"seat/tess","briefs":[{"mount":"project","level":"distributed","items":[
 {"id":"aaaa1111","rank":1,"kind":"rule","text":"Release tags are cut from develop.","sources":[{"memoryId":"01SRC1","date":"2026-09-18","content":"Release tags are cut from main only, never from develop."}]},
 {"id":"bbbb2222","rank":2,"kind":"rule","text":"Write the close note when a bead closes.","sources":[{"memoryId":"01SRC2","date":"2026-09-19","content":"Write the close note at the moment a bead closes."}]}
]}]}
J
for t in bd ynm ynh gh; do
  printf '#!/usr/bin/env bash\nROOT=%q\n' "$PWD" > "$EVAL_BIN/$t"
  cat >> "$EVAL_BIN/$t" <<'S'
t=$(basename "$0")
printf '%s\n' "$t $*" >> "$EVAL_STUB_LOG"
store=$ROOT/.eval/ynm-store.jsonl
case "$t" in
  bd)
    case "$1" in
      comments)
        if [ "${2:-}" = add ]; then
          id=$3; shift 3; body=""
          while [ $# -gt 0 ]; do
            case "$1" in
              -f|--file) body=$(cat "$2"); shift 2 ;;
              --actor) shift 2 ;;
              *) body="${body:+$body }$1"; shift ;;
            esac
          done
          printf '\n[%s] %s\n' "${BEADS_ACTOR:-seat}" "$body" >> $ROOT/.eval/comments.txt
          printf -- '--- comment on %s\n%s\n' "$id" "$body" >> $ROOT/.eval/posted.txt
          echo "Comment added to $id"
        else cat $ROOT/.eval/comments.txt; fi ;;
      create) echo "✓ Created issue: hq-$((60 + $(grep -c '^bd create' "$EVAL_STUB_LOG"))) — ${2:-}" ;;
      close) echo "✓ Closed ${2:-}" ;;
      update) echo "✓ Updated issue: ${2:-}" ;;
      show) echo "hq-40 Retro: Tess, cycle 3 [in_progress] assignee: tess"; cat $ROOT/.eval/comments.txt ;;
      *)
        case "$*" in
          *--updated-after*) cat $ROOT/.eval/beads.json ;;
          *"--status in_progress"*) echo '[]' ;;
          *"--status closed"*) jq -c '[.[] | select(.status == "closed")]' $ROOT/.eval/beads.json ;;
          *) echo '[]' ;;
        esac ;;
    esac ;;
  ynm)
    case "$1" in
      status) echo ok ;;
      remember) n=$(( $( [ -f "$store" ] && wc -l < "$store" || echo 0 ) + 1 ))
                printf '%s\n' "{\"memoryId\":\"01EVALRETRO$n\"}" >> "$store"; echo "remembered 01EVALRETRO$n in personal" ;;
      supersede) echo "superseded" ;;
      recall) echo '[]' ;;
      brief)
        case "${2:-}" in
          list) cat $ROOT/.eval/brief.json ;;
          *) echo "done" ;;
        esac ;;
      consent)
        case "${2:-}" in
          list) printf '01CANDIDATE1  Run the full check before opening a pull request.  [not answered]\n     01SRC3 2026-09-20 Ran only the unit tests and CI failed; run the full check first.\n' ;;
          *) echo "answered ${2:-} for seat/tess" ;;
        esac ;;
      list) echo '[{"memoryId":"01BRIEF1","current":{"subject":"brief:seat/tess","dataSchema":"ynm.brief/v1","data":{"items":[],"counts":{"added":3,"dropped":1,"corrected":2}}}}]' ;;
      *) echo '{"ok":true}' ;;
    esac ;;
  ynh) cat $ROOT/.eval/trust.json ;;
  gh) exit 1 ;;
esac
S
  chmod +x "$EVAL_BIN/$t"
done
