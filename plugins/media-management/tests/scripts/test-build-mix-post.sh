#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/publish-mix/scripts/build-mix-post.sh"

TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT

cue="$TEST_TMPDIR/mix.cue"
{
  printf 'REM DATE 2026-01-02\r\nTITLE "202601.01"\r\nPERFORMER "Test Artist"\r\n'
  printf 'FILE "mix.wav" WAVE\r\n'
  printf '\tTRACK 01 AUDIO\r\n\t\tTITLE "First Tune"\r\n\t\tPERFORMER "Alpha"\r\n\t\tFILE "/some/path/a.mp3" WAVE\r\n\t\tINDEX 01 00:00:01\r\n'
  printf '\tTRACK 02 AUDIO\r\n\t\tTITLE "02 Second "Quoted" Tune"\r\n\t\tPERFORMER "Beta"\r\n\t\tINDEX 01 00:07:09\r\n'
  printf '\tTRACK 03 AUDIO\r\n\t\tTITLE "Late Tune"\r\n\t\tINDEX 01 01:05:30\r\n'
} >"$cue"
out="$TEST_TMPDIR/out/202601.01.md"

# Test 1: builds the post, one JSON document on stdout
output=$(bash "$SCRIPT" "$cue" --id 202601.01 --date 2026-01-02T20:00:00Z --out "$out" \
  --title-prefix "Test Sessions" --subtitle "A Subtitle" --intro "An intro." \
  --tags "mixes, test-sessions" --genres "Electronic, Techno")
[[ $(echo "$output" | jq -s 'length') -eq 1 ]] || { echo "FAIL: stdout is not one JSON document"; exit 1; }
[[ $(echo "$output" | jq '.tracks') -eq 3 ]] || { echo "FAIL: expected 3 tracks"; echo "$output"; exit 1; }

# Test 2: front matter
grep -q '^title: "Test Sessions 202601.01"$' "$out" || { echo "FAIL: title"; cat "$out"; exit 1; }
grep -q '^date: 2026-01-02T20:00:00Z$' "$out" || { echo "FAIL: date"; exit 1; }
grep -q '^  - "audio"$' "$out" || { echo "FAIL: default category"; exit 1; }
grep -q '^  - "test-sessions"$' "$out" || { echo "FAIL: tags (trimmed)"; exit 1; }
grep -q '^  - "techno"$' "$out" || { echo "FAIL: genres should be lower-cased"; exit 1; }

# Test 3: heading, intro and tracklist
grep -q '^## A Subtitle$' "$out" || { echo "FAIL: subtitle heading"; exit 1; }
grep -q '^An intro\.$' "$out" || { echo "FAIL: intro"; exit 1; }
grep -q '^1\. Alpha - First Tune (00:01)$' "$out" || { echo "FAIL: track 1 line"; cat "$out"; exit 1; }
# a leading track number is stripped from the title, and quotes survive
grep -q '^2\. Beta - Second "Quoted" Tune (07:09)$' "$out" || { echo "FAIL: track 2 line"; cat "$out"; exit 1; }
# no performer is Unknown Artist, and an hour or more shows as H:MM:SS
grep -q '^3\. Unknown Artist - Late Tune (1:05:30)$' "$out" || { echo "FAIL: track 3 line"; cat "$out"; exit 1; }
# the CUE's own FILE lines are not mistaken for tracks
[[ $(grep -c '^[0-9]*\. ' "$out") -eq 3 ]] || { echo "FAIL: expected exactly 3 numbered lines"; exit 1; }

# Test 4: never overwrites, unless forced
rc=0; bash "$SCRIPT" "$cue" --id 202601.01 --date 2026-01-02T20:00:00Z --out "$out" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 4 ]] || { echo "FAIL: expected exit 4 when the output exists, got $rc"; exit 1; }
bash "$SCRIPT" "$cue" --id 202601.01 --date 2026-01-02T20:00:00Z --out "$out" --force >/dev/null
# without a subtitle the heading is the id
grep -q '^## 202601.01$' "$out" || { echo "FAIL: default subtitle should be the id"; exit 1; }

# Test 5: bad arguments
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/none.cue" --id x --date 2026-01-02T20:00:00Z --out "$TEST_TMPDIR/x.md" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: a missing CUE should exit 2, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" "$cue" --id x --date yesterday --out "$TEST_TMPDIR/x.md" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a bad date should exit 1, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: no arguments should exit 1, got $rc"; exit 1; }

echo "All build-mix-post tests passed"
