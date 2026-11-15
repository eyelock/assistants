#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/import-mix/scripts/set-mix-grouping.sh"

TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT

# Stubs: no real Apple Music is ever touched. STUB_COUNT is how many tracks
# "match"; set/get use a file so the read-back is real; STUB_NO_STORE makes a
# set that silently does not take.
stubs="$TEST_TMPDIR/bin"
mkdir -p "$stubs"
cat >"$stubs/osascript" <<'STUB'
#!/usr/bin/env bash
script="$2"
echo "$script" >>"$STUB_LOG"
case "$script" in
  *"count ("*) echo "${STUB_COUNT:-1}" ;;
  *"set grouping"*) [[ -n "${STUB_NO_STORE:-}" ]] || printf '%s' "$script" | sed -E 's/.* to "(.*)"$/\1/' >"$STUB_STATE" ;;
  *"grouping of"*) cat "$STUB_STATE" 2>/dev/null || true ;;
esac
STUB
cat >"$stubs/pgrep" <<'STUB'
#!/usr/bin/env bash
[[ -z "${STUB_NO_MUSIC:-}" ]]
STUB
chmod +x "$stubs/osascript" "$stubs/pgrep"
export STUB_LOG="$TEST_TMPDIR/calls.log" STUB_STATE="$TEST_TMPDIR/state"
: >"$STUB_LOG"
run() { PATH="$stubs:$PATH" bash "$SCRIPT" "$@"; }

# Test 1: sets and reads back, one JSON document
output=$(run 202601.01 "Test Album" "Test Group" 2>/dev/null)
[[ $(echo "$output" | jq -s 'length') -eq 1 ]] || { echo "FAIL: stdout is not one JSON document"; exit 1; }
[[ $(echo "$output" | jq -r '.grouping') == "Test Group" && $(echo "$output" | jq '.set') == "true" ]] || { echo "FAIL: not reported as set"; echo "$output"; exit 1; }
grep -q 'whose name is "202601.01" and album is "Test Album"' "$STUB_LOG" || { echo "FAIL: the track was not selected by name and album"; exit 1; }

# Test 2: zero or several matches change nothing (exit 3)
: >"$STUB_LOG"; rm -f "$STUB_STATE"
for n in 0 2; do
  rc=0; STUB_COUNT=$n PATH="$stubs:$PATH" bash "$SCRIPT" 202601.01 "Test Album" G >/dev/null 2>&1 || rc=$?
  [[ $rc -eq 3 ]] || { echo "FAIL: $n matches should exit 3, got $rc"; exit 1; }
done
! grep -q 'set grouping' "$STUB_LOG" || { echo "FAIL: it set a grouping despite a bad match count"; exit 1; }

# Test 3: Apple Music not running is exit 2 and it is never asked
: >"$STUB_LOG"
rc=0; STUB_NO_MUSIC=1 PATH="$stubs:$PATH" bash "$SCRIPT" 202601.01 "Test Album" G >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: Music not running should exit 2, got $rc"; exit 1; }
[[ ! -s "$STUB_LOG" ]] || { echo "FAIL: it talked to Music although it is not running"; exit 1; }

# Test 4: a value that did not take is exit 5
rc=0; STUB_NO_STORE=1 PATH="$stubs:$PATH" bash "$SCRIPT" 202601.01 "Test Album" "Other" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 5 ]] || { echo "FAIL: a value that did not take should exit 5, got $rc"; exit 1; }

# Test 5: unsafe or missing arguments are exit 1 and never reach AppleScript
: >"$STUB_LOG"
rc=0; run 'bad"id' "Test Album" G >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a quote in the id should exit 1, got $rc"; exit 1; }
rc=0; run 202601.01 'Al"bum' G >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a quote in the album should exit 1, got $rc"; exit 1; }
rc=0; run 202601.01 "Test Album" 'G\x' >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a backslash in the grouping should exit 1, got $rc"; exit 1; }
rc=0; run >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: no arguments should exit 1, got $rc"; exit 1; }
[[ ! -s "$STUB_LOG" ]] || { echo "FAIL: bad arguments reached AppleScript"; exit 1; }

echo "All set-mix-grouping tests passed"
