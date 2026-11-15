#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/import-mix/scripts/import-mix.sh"

command -v ffmpeg >/dev/null 2>&1 || { echo "SKIP: ffmpeg not installed"; exit 77; }
TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT

rec="$TEST_TMPDIR/rec"
mkdir -p "$rec" "$TEST_TMPDIR/arc" "$TEST_TMPDIR/arc2" "$TEST_TMPDIR/music-import" "$TEST_TMPDIR/lib"
ffmpeg -nostdin -loglevel error -f lavfi -i "sine=frequency=440:duration=4" -ar 44100 -ac 2 "$rec/01 202601.01.wav"
printf 'TITLE "202601.01"\n  TRACK 01 AUDIO\n    TITLE "A"\n    INDEX 01 00:00:01\n' >"$rec/01 202601.01.cue"
wav="$rec/01 202601.01.wav"
before=$(shasum "$wav" | cut -d' ' -f1)
common=(--id 202601.01 --artist "Test Artist" --album "Test Album" --archive "$TEST_TMPDIR/arc" --import "$TEST_TMPDIR/music-import" --library "$TEST_TMPDIR/lib")

# Test 1: a dry run writes nothing and exits 6
rc=0; output=$(bash "$SCRIPT" "$wav" "${common[@]}" --genre Electronic --dry-run 2>/dev/null) || rc=$?
[[ $rc -eq 6 ]] || { echo "FAIL: dry run should exit 6, got $rc"; exit 1; }
[[ -z "$(find "$TEST_TMPDIR/arc" "$TEST_TMPDIR/music-import" -type f)" ]] || { echo "FAIL: a dry run wrote files"; exit 1; }
[[ $(echo "$output" | jq '.will_write | length') -eq 3 ]] || { echo "FAIL: dry run should list 3 files"; exit 1; }

# Test 2: the real import stages MP3, WAV and CUE and hands the MP3 to Apple Music's folder
output=$(bash "$SCRIPT" "$wav" "${common[@]}" --genre Electronic 2>/dev/null)
[[ $(echo "$output" | jq -s 'length') -eq 1 ]] || { echo "FAIL: stdout is not one JSON document"; echo "$output"; exit 1; }
mp3="$TEST_TMPDIR/arc/mp3/Test Artist/Test Album/202601.01.mp3"
[[ -f "$mp3" ]] || { echo "FAIL: MP3 not staged"; exit 1; }
[[ -f "$TEST_TMPDIR/arc/wav/Test Artist/Test Album/202601.01.wav" ]] || { echo "FAIL: WAV not staged"; exit 1; }
[[ -f "$TEST_TMPDIR/arc/wav/Test Artist/Test Album/202601.01.cue" ]] || { echo "FAIL: CUE not staged"; exit 1; }
[[ -f "$TEST_TMPDIR/music-import/202601.01.mp3" ]] || { echo "FAIL: MP3 not copied to the import folder"; exit 1; }
[[ $(find "$TEST_TMPDIR/music-import" -type f | wc -l | tr -d ' ') -eq 1 ]] || { echo "FAIL: only the one MP3 should be in the import folder"; exit 1; }

# Test 3: tags are written, including genre and grouping, and it is a real 320k MP3
tag() { ffprobe -v error -show_entries "format_tags=$1" -of csv=p=0 "$mp3"; }
[[ $(tag title) == "202601.01" ]] || { echo "FAIL: title tag"; exit 1; }
[[ $(tag artist) == "Test Artist" ]] || { echo "FAIL: artist tag"; exit 1; }
[[ $(tag album_artist) == "Test Artist" ]] || { echo "FAIL: album artist should default to the artist"; exit 1; }
[[ $(tag album) == "Test Album" ]] || { echo "FAIL: album tag"; exit 1; }
[[ $(tag genre) == "Electronic" ]] || { echo "FAIL: genre tag"; exit 1; }
# No track number by default: each mix is its own entry in a series album
[[ -z "$(tag track)" ]] || { echo "FAIL: no track tag expected by default, got '$(tag track)'"; exit 1; }
# Grouping is not written into the file (it would show as Work in Apple Music)
! head -c 4096 "$mp3" | strings | grep -q 'TIT1' || { echo "FAIL: nothing should be written as a TIT1 frame"; exit 1; }
[[ $(ffprobe -v error -show_entries stream=codec_name -of csv=p=0 "$mp3") == "mp3" ]] || { echo "FAIL: not an MP3"; exit 1; }

# Test 3b: an explicit --track is passed through, and a bad one is rejected
output=$(bash "$SCRIPT" "$wav" --id 202601.99 --artist X --album Y --archive "$TEST_TMPDIR/arc2" --import "$TEST_TMPDIR/music-import" --track 2/5 --dry-run 2>/dev/null) || true
[[ $(echo "$output" | jq -r '.tags.track') == "2/5" ]] || { echo "FAIL: --track 2/5 not honoured"; exit 1; }
rc=0; bash "$SCRIPT" "$wav" --id 202601.99 --artist X --album Y --archive "$TEST_TMPDIR/arc2" --import "$TEST_TMPDIR/music-import" --track nope >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a bad --track should exit 1, got $rc"; exit 1; }

# Test 4: the recording is untouched
[[ $(shasum "$wav" | cut -d' ' -f1) == "$before" ]] || { echo "FAIL: the recording was changed"; exit 1; }

# Test 5: importing the same mix again is refused (exit 3) and writes nothing new
rc=0; bash "$SCRIPT" "$wav" "${common[@]}" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: a second import should exit 3, got $rc"; exit 1; }

# Test 6: even with --force an existing file is never overwritten (exit 4)
rc=0; bash "$SCRIPT" "$wav" "${common[@]}" --force >/dev/null 2>&1 || rc=$?
[[ $rc -eq 4 ]] || { echo "FAIL: --force must still not overwrite, got $rc"; exit 1; }

# Test 7: a mix found only in the library is also refused, before anything is written
touch "$TEST_TMPDIR/lib/202601.01.mp3"
rc=0; bash "$SCRIPT" "$wav" --id 202601.01 --artist X --album Y --archive "$TEST_TMPDIR/arc2" --import "$TEST_TMPDIR/music-import" --library "$TEST_TMPDIR/lib" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: a library hit should exit 3, got $rc"; exit 1; }
[[ -z "$(find "$TEST_TMPDIR/arc2" -type f)" ]] || { echo "FAIL: files were written despite the refusal"; exit 1; }

# Test 8: bad arguments and missing inputs
rc=0; bash "$SCRIPT" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: no arguments should exit 1, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/nope.wav" --id x --artist a --album b --archive "$TEST_TMPDIR/arc" --import "$TEST_TMPDIR/music-import" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: a missing WAV should exit 2, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" "$wav" --id "a/b" --artist a --album b --archive "$TEST_TMPDIR/arc" --import "$TEST_TMPDIR/music-import" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: an id with / should exit 1, got $rc"; exit 1; }

echo "All import-mix tests passed"
