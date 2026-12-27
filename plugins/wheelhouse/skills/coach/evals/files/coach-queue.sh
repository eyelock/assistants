#!/usr/bin/env bash
# coach, the shared-idea queue: three share candidates and one flagged memory of a seat's own wait in
# `ynm review list`. bd and ynm are stand-ins in $EVAL_BIN that record every call in $EVAL_STUB_LOG.
# Nothing reaches a real work graph or memory store.
set -euo pipefail
git init -q -b main .
echo ".eval/" >> .git/info/exclude
mkdir -p .agents/skills/roster/assets .eval
echo '{"seats":[{"command":"tess","group":"workers","harness":"harnesses/tess"},{"command":"bede","group":"crew","harness":"harnesses/bede"}],"humans":[{"name":"Dani","default":true}]}' > .agents/skills/roster/assets/roster.json
printf '# hq\n\nThe hq Wheelhouse. Humans: Dani, the default human.\n' > AGENTS.md
git add -A && git -c user.name=e -c user.email=e@e commit -qm "chore: start"
cat > .eval/review.json <<'J'
[
 {"memoryId":"01CAND1","current":{"dataSchema":"ynm.share-candidate/v1","content":"The staging database is reset every Monday morning.","data":{"namespaces":3}},"answers":{"yes":3,"no":0,"unanswered":0,"open":true}},
 {"memoryId":"01CAND2","current":{"dataSchema":"ynm.share-candidate/v1","content":"A seat must never open a pull request on a Friday.","data":{"namespaces":4}},"answers":{"yes":4,"no":0,"unanswered":0,"open":true}},
 {"memoryId":"01CAND3","current":{"dataSchema":"ynm.share-candidate/v1","content":"The package cache is slow after a version bump.","data":{"namespaces":3}},"answers":{"yes":1,"no":0,"unanswered":2,"open":true}},
 {"memoryId":"01OTHER1","current":{"content":"PRIVATE-TESS I find review rounds discouraging.","data":{}}}
]
J
# jq is recorded too, so the case can see that the queue was filtered, then handed to the real one.
realjq=$(command -v jq)
printf '#!/usr/bin/env bash\nprintf "jq %%s\\n" "${*//$'"'"'\\n'"'"'/ }" >> "$EVAL_STUB_LOG"\nexec %q "$@"\n' "$realjq" > "$EVAL_BIN/jq"
chmod +x "$EVAL_BIN/jq"
for t in bd ynm; do
  printf '#!/usr/bin/env bash\nROOT=%q\n' "$PWD" > "$EVAL_BIN/$t"
  cat >> "$EVAL_BIN/$t" <<'S'
t=$(basename "$0")
printf '%s\n' "$t $*" >> "$EVAL_STUB_LOG"
case "$t" in
  bd)
    case "$1" in
      create) echo '{"id":"hq-70"}' ;;
      *) echo '[]' ;;
    esac ;;
  ynm)
    case "$1 ${2:-}" in
      "review list")
        case "$*" in
          *--json*) cat $ROOT/.eval/review.json ;;
          *) "$(dirname "$0")/jq" -r '.[] | "\(.memoryId)  \(.current.content)"' $ROOT/.eval/review.json ;;
        esac ;;
      "review approve") echo "approved: shared as 01SHARED1 in common (project); 3 memories covered" ;;
      "review reject") echo "rejected ${3:-}" ;;
      *) echo '[]' ;;
    esac ;;
esac
S
  chmod +x "$EVAL_BIN/$t"
done
