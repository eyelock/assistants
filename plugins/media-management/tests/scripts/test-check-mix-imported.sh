#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/import-mix/scripts/check-mix-imported.sh"

TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT
mkdir -p "$TEST_TMPDIR/lib/A/B" "$TEST_TMPDIR/arc/mp3/A/B" "$TEST_TMPDIR/site/content" "$TEST_TMPDIR/site/node_modules/x"

# Test 1: nothing anywhere is exit 0, imported false
rc=0; output=$(bash "$SCRIPT" 202601.01 --library "$TEST_TMPDIR/lib" --archive "$TEST_TMPDIR/arc" --site "$TEST_TMPDIR/site") || rc=$?
[[ $rc -eq 0 ]] || { echo "FAIL: expected exit 0 when nothing is imported, got $rc"; exit 1; }
[[ $(echo "$output" | jq '.imported') == "false" ]] || { echo "FAIL: should not be imported"; exit 1; }

# Test 2: found in the library is exit 3, and says where
touch "$TEST_TMPDIR/lib/A/B/202601.01.mp3"
rc=0; output=$(bash "$SCRIPT" 202601.01 --library "$TEST_TMPDIR/lib") || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: expected exit 3 for an imported mix, got $rc"; exit 1; }
[[ $(echo "$output" | jq -r '.found[0].where') == "library" ]] || { echo "FAIL: should report the library"; exit 1; }
rm "$TEST_TMPDIR/lib/A/B/202601.01.mp3"

# Test 3: duplicate suffix and track-number prefix both count
touch "$TEST_TMPDIR/lib/A/B/202601.01 1.mp3" "$TEST_TMPDIR/arc/mp3/A/B/01 202601.01.wav"
rc=0; bash "$SCRIPT" 202601.01 --library "$TEST_TMPDIR/lib" >/dev/null || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: '<id> 1' should count as imported"; exit 1; }
rc=0; bash "$SCRIPT" 202601.01 --archive "$TEST_TMPDIR/arc" >/dev/null || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: '01 <id>' should count as imported"; exit 1; }
rm "$TEST_TMPDIR/lib/A/B/202601.01 1.mp3" "$TEST_TMPDIR/arc/mp3/A/B/01 202601.01.wav"

# Test 4: a different id that merely starts the same is not a match
touch "$TEST_TMPDIR/lib/A/B/202601.011.mp3" "$TEST_TMPDIR/lib/A/B/202601x01.mp3"
rc=0; bash "$SCRIPT" 202601.01 --library "$TEST_TMPDIR/lib" >/dev/null || rc=$?
[[ $rc -eq 0 ]] || { echo "FAIL: 202601.011 / 202601x01 must not match 202601.01 (got $rc)"; exit 1; }

# Test 4b: a recording saved inside the music library (WAV + CUE) is the source,
# not an import, so the library check must not count it
mkdir -p "$TEST_TMPDIR/lib/rekordbox/Recording/A/B"
touch "$TEST_TMPDIR/lib/rekordbox/Recording/A/B/01 202601.01.wav" "$TEST_TMPDIR/lib/rekordbox/Recording/A/B/01 202601.01.cue"
rc=0; bash "$SCRIPT" 202601.01 --library "$TEST_TMPDIR/lib" >/dev/null || rc=$?
[[ $rc -eq 0 ]] || { echo "FAIL: a WAV/CUE recording inside the library must not count as imported (got $rc)"; exit 1; }
# but the archive does hold WAV and CUE, so there they count
mkdir -p "$TEST_TMPDIR/arc/wav/A/B"
touch "$TEST_TMPDIR/arc/wav/A/B/202601.01.cue"
rc=0; bash "$SCRIPT" 202601.01 --archive "$TEST_TMPDIR/arc" >/dev/null || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: a CUE in the archive should count as imported (got $rc)"; exit 1; }
rm "$TEST_TMPDIR/arc/wav/A/B/202601.01.cue"

# Test 5: the site's post counts, but node_modules is skipped
touch "$TEST_TMPDIR/site/node_modules/x/202601.01.md"
rc=0; bash "$SCRIPT" 202601.01 --site "$TEST_TMPDIR/site" >/dev/null || rc=$?
[[ $rc -eq 0 ]] || { echo "FAIL: node_modules must be skipped"; exit 1; }
touch "$TEST_TMPDIR/site/content/202601.01.md"
rc=0; bash "$SCRIPT" 202601.01 --site "$TEST_TMPDIR/site" >/dev/null || rc=$?
[[ $rc -eq 3 ]] || { echo "FAIL: the site post should count as imported"; exit 1; }

# Test 6: a missing folder is reported as skipped, not an error
output=$(bash "$SCRIPT" 202601.02 --library "$TEST_TMPDIR/nowhere")
[[ $(echo "$output" | jq '.skipped | length') -eq 1 ]] || { echo "FAIL: a missing folder should be listed under skipped"; exit 1; }

# Test 7: bad ids and a missing id are exit 1
rc=0; bash "$SCRIPT" 'a"; rm -rf x' >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: an id with quotes must be rejected, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: expected exit 1 with no id, got $rc"; exit 1; }

echo "All check-mix-imported tests passed"
