#!/usr/bin/env bash
# Tests for plugins/wheelhouse/skills/patrol-watch/scripts/ready-for-review.sh with stand-ins for bd and gh.
# Run: bash plugins/wheelhouse/skills/patrol-watch/scripts/ready-for-review.test.sh   (CI runs it too, through evals/ready-for-review.test.mjs)
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rr="$here/ready-for-review.sh"
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 3; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2] want [$3]"; fails=$((fails+1)); fi; }

mkdir -p "$tmp/bin" "$tmp/wh/.beads"
cat >"$tmp/bin/bd" <<'S'
#!/usr/bin/env bash
[ "$BD_FAIL" = 1 ] && { echo boom >&2; exit 1; }
cat "$BEADS_JSON"
S
cat >"$tmp/bin/gh" <<'S'
#!/usr/bin/env bash
# gh pr view <n> -R <repo> --json ...: the head and state come from $HEADS (lines "n head state")
n=$3
line=$(grep "^$n " "$HEADS") || exit 1
set -- $line
echo "{\"headRefOid\":\"$2\",\"state\":\"$3\"}"
S
chmod +x "$tmp/bin/bd" "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH" BEADS_JSON="$tmp/beads.json" HEADS="$tmp/heads" BD_FAIL=0

cat >"$BEADS_JSON" <<'J'
[
 {"id":"w-1","title":"Build a thing","status":"in_progress","issue_type":"task","labels":["repo:ynh"],"notes":"PR: https://github.com/eyelock/ynh/pull/10"},
 {"id":"w-2","title":"No PR yet","status":"in_progress","issue_type":"task","labels":["repo:ynh"],"notes":""},
 {"id":"f-1","title":"ynh #5 review fix: x","status":"in_progress","issue_type":"task","labels":["repo:ynh","review-fix"],"external_ref":"https://github.com/eyelock/ynh/pull/5"},
 {"id":"a-1","title":"An ask","status":"open","issue_type":"task","labels":["ask","ask:report"],"notes":"PR: https://github.com/eyelock/ynh/pull/10"},
 {"id":"m-1","title":"Merged one","status":"in_progress","issue_type":"task","labels":["repo:ynh"],"notes":"PR: https://github.com/eyelock/ynh/pull/7"},
 {"id":"c-1","title":"Closed","status":"closed","issue_type":"task","labels":[],"notes":"PR: https://github.com/eyelock/ynh/pull/8"}
]
J
printf '10 aaa OPEN\n5 f1 OPEN\n7 mmm MERGED\n8 ccc OPEN\n' >"$HEADS"

out=$(bash "$rr" --dir "$tmp/wh"); check "first run prints nothing" "$out" ""
out=$(bash "$rr" --dir "$tmp/wh"); check "unchanged heads print nothing" "$out" ""
check "state holds the open pairs only" "$(jq -c . "$tmp/wh/.wheelhouse/ready-for-review.json")" '["f-1@f1","w-1@aaa"]'

# a worker opens a PR on w-2; a review fix's head moves
jq '(.[1].notes) = "PR: https://github.com/eyelock/ynh/pull/11"' "$BEADS_JSON" >"$tmp/b2" && mv "$tmp/b2" "$BEADS_JSON"
printf '10 aaa OPEN\n11 bbb OPEN\n5 f2 OPEN\n7 mmm MERGED\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh")
check "two lines" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 2
check "work bead's PR opened" "$(printf '%s\n' "$out" | jq -r 'select(.bead=="w-2") | "\(.kind) \(.head) \(.review_fix) \(.repo)"')" "ready-for-review bbb false ynh"
check "review fix head moved" "$(printf '%s\n' "$out" | jq -r 'select(.bead=="f-1") | "\(.head) \(.review_fix) \(.beads|join(","))"')" "f2 true f-1"
out=$(bash "$rr" --dir "$tmp/wh"); check "said once" "$out" ""

# a review fix filed on an unchanged head is quiet; a later push is one line naming every bead on the PR
jq '. + [{"id":"f-2","title":"ynh #10 review fix: y","status":"open","issue_type":"task","labels":["repo:ynh","review-fix"],"external_ref":"https://github.com/eyelock/ynh/pull/10"},
         {"id":"f-3","title":"ynh #10 review fix: z","status":"open","issue_type":"task","labels":["repo:ynh","review-fix"],"external_ref":"https://github.com/eyelock/ynh/pull/10"}]' "$BEADS_JSON" >"$tmp/b3" && mv "$tmp/b3" "$BEADS_JSON"
out=$(bash "$rr" --dir "$tmp/wh"); check "review fixes filed at the reviewed head print nothing" "$out" ""
printf '10 ddd OPEN\n11 bbb OPEN\n5 f2 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh")
check "one push, one line" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 1
check "the line names the work bead and both fixes" "$(printf '%s\n' "$out" | jq -r '"\(.bead) \(.beads|join(",")) \(.head) \(.review_fix)"')" "w-1 w-1,f-2,f-3 ddd false"
out=$(bash "$rr" --dir "$tmp/wh"); check "push said once" "$out" ""
printf '10 eee OPEN\n11 bbb OPEN\n5 f2 OPEN\n' >"$HEADS"
jq 'map(select(.id != "w-1"))' "$BEADS_JSON" >"$tmp/b4" && mv "$tmp/b4" "$BEADS_JSON"
out=$(bash "$rr" --dir "$tmp/wh"); check "fixes alone: one line, review_fix true" "$(printf '%s\n' "$out" | jq -r '"\(.beads|join(",")) \(.review_fix)"')" "f-2,f-3 true"

# a PR gh cannot read keeps its pair; it is not reported again when it comes back
printf '11 bbb OPEN\n5 f2 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh"); check "unreadable PR is quiet" "$out" ""
printf '10 eee OPEN\n11 bbb OPEN\n5 f2 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh"); check "unreadable PR back, same head, quiet" "$out" ""

# --no-save does not remember
printf '10 zzz OPEN\n11 bbb OPEN\n5 f2 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh" --no-save); n1=$(printf '%s\n' "$out" | grep -c ready-for-review)
out=$(bash "$rr" --dir "$tmp/wh" --no-save); n2=$(printf '%s\n' "$out" | grep -c ready-for-review)
check "--no-save reports again" "$n1$n2" 11

# a CI bead on a pull request is quiet when filed, and its fix's push is news
jq '. + [{"id":"ci-1","title":"CI: tests fail","status":"open","issue_type":"task","labels":["repo:ynh","source:ci"],"external_ref":"https://github.com/eyelock/ynh/pull/12"}]' "$BEADS_JSON" >"$tmp/b5" && mv "$tmp/b5" "$BEADS_JSON"
printf '10 zzz OPEN\n11 bbb OPEN\n5 f2 OPEN\n12 g1 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh"); check "a new CI bead prints nothing for its PR" "$(printf '%s\n' "$out" | grep -c ci-1)" 0
printf '10 zzz OPEN\n11 bbb OPEN\n5 f2 OPEN\n12 g2 OPEN\n' >"$HEADS"
out=$(bash "$rr" --dir "$tmp/wh"); check "a pushed CI fix is news" "$(printf '%s\n' "$out" | jq -r '"\(.bead) \(.head) \(.review_fix)"')" "ci-1 g2 true"

bash "$rr" --bogus >/dev/null 2>&1; check "unknown argument exits 1" "$?" 1
BD_FAIL=1 bash "$rr" --dir "$tmp/wh" >/dev/null 2>&1; check "bd failure exits 3" "$?" 3
bash "$rr" --dir "$tmp" >/dev/null 2>&1; check "not a Wheelhouse exits 2" "$?" 2

[ "$fails" = 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
