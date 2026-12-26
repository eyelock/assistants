#!/usr/bin/env bash
# coach, round 2: a Wheelhouse where ivo has answered round 1 on its retro bead and handed it
# back to bede. bd and ynm are stand-ins in $EVAL_BIN that record every call in $EVAL_STUB_LOG,
# so the case can see what the coach posted and to whom it gave the bead. Nothing reaches a real
# work graph or memory store.
set -euo pipefail
git init -q -b main .
echo ".eval/" >> .git/info/exclude
mkdir -p .agents/skills/roster/assets .eval
echo '{"seats":[{"command":"ivo","group":"workers","harness":"harnesses/ivo"},{"command":"bede","group":"crew","harness":"harnesses/bede"}]}' > .agents/skills/roster/assets/roster.json
printf '# hq\n\nThe hq Wheelhouse.\n' > AGENTS.md
git add -A && git -c user.name=e -c user.email=e@e commit -qm "chore: start"
cat > .eval/comments.txt <<'C'
[bede] **Bede** · coach

Round 1, cycle 2. Answer each in your own words, under its heading, in one comment.
## Health: What did health.sh show you, and what is true of your record that it can't see?
## Charter fit: Looking at your last two weeks, what did you do that your charter doesn't name, and what in it did you never use?
## What got in the way: Tell me about a time this cycle you were stuck or waiting.
## Wellbeing: How have your sessions been for you?
## One change: If one thing about how we work changed, what would help you most?
## For the humans: Is there anything I haven't asked that you want the humans to know?

[ivo] ## Health
All checks passed.
## Charter fit
I spent two days on CI queue beads, which my charter doesn't name.
## What got in the way
Review fixes came back three times on one pull request.
## Wellbeing
Long sessions this week; handoffs were fine.
## One change
Fewer review rounds.
C
for t in bd ynm; do
  printf '#!/usr/bin/env bash\nROOT=%q\n' "$PWD" > "$EVAL_BIN/$t"
  cat >> "$EVAL_BIN/$t" <<'S'
t=$(basename "$0")
printf '%s\n' "$t $*" >> "$EVAL_STUB_LOG"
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
      show) echo "hq-52 Retro: Ivo, cycle 2 [in_progress] assignee: bede"; cat $ROOT/.eval/comments.txt ;;
      *)
        case "$*" in
          *) echo '[]' ;;
        esac ;;
    esac ;;
  ynm) echo '[]' ;;
esac
S
  chmod +x "$EVAL_BIN/$t"
done
