#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/import-mix/scripts/find-mixes.sh"

command -v ffmpeg >/dev/null 2>&1 || { echo "SKIP: ffmpeg not installed"; exit 77; }
TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT

rec="$TEST_TMPDIR/rec/Test Artist/Test Album"
mkdir -p "$rec"
ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=440:duration=1" "$rec/01 202601.01.wav"
printf 'TITLE "202601.01"\nPERFORMER "Test Artist"\n  TRACK 01 AUDIO\n    TITLE "A"\n    INDEX 01 00:00:01\n  TRACK 02 AUDIO\n    TITLE "B"\n    INDEX 01 00:00:30\n' >"$rec/01 202601.01.cue"
# A recording with no CUE: the id comes from the file name
ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=330:duration=1" "$TEST_TMPDIR/rec/02 202601.02.wav"
touch -t 202601010000 "$rec/01 202601.01.wav"

# Test 1: finds both, newest first, single JSON document
output=$(bash "$SCRIPT" "$TEST_TMPDIR/rec")
[[ $(echo "$output" | jq -s 'length') -eq 1 ]] || { echo "FAIL: stdout is not one JSON document"; exit 1; }
[[ $(echo "$output" | jq '.count') -eq 2 ]] || { echo "FAIL: expected 2 recordings"; echo "$output"; exit 1; }
[[ $(echo "$output" | jq -r '.mixes[0].id') == "202601.02" ]] || { echo "FAIL: newest recording should be first"; exit 1; }

# Test 2: id and track count come from the CUE sheet
[[ $(echo "$output" | jq -r '.mixes[1].id') == "202601.01" ]] || { echo "FAIL: id not read from CUE"; exit 1; }
[[ $(echo "$output" | jq '.mixes[1].tracks') -eq 2 ]] || { echo "FAIL: expected 2 tracks"; exit 1; }

# Test 3: no CUE means null cue and tracks, id from the file name with its track number removed
[[ $(echo "$output" | jq '.mixes[0].cue') == "null" ]] || { echo "FAIL: cue should be null"; exit 1; }
[[ $(echo "$output" | jq '.mixes[0].tracks') == "null" ]] || { echo "FAIL: tracks should be null"; exit 1; }

# Test 4: an empty folder is success with count 0
mkdir "$TEST_TMPDIR/empty"
[[ $(bash "$SCRIPT" "$TEST_TMPDIR/empty" | jq '.count') -eq 0 ]] || { echo "FAIL: empty folder should give count 0"; exit 1; }

# Test 5: a missing folder is exit 2, no argument is exit 1
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/missing" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: expected exit 2 for a missing folder, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: expected exit 1 with no argument, got $rc"; exit 1; }

echo "All find-mixes tests passed"
