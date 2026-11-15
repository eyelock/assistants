#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${2:-.}"
SCRIPT="$PROJECT_ROOT/skills/publish-mix/scripts/publish-mix.sh"

TEST_TMPDIR=$(mktemp -d)
trap 'rm -rf "$TEST_TMPDIR"' EXIT

mkdir -p "$TEST_TMPDIR/site" "$TEST_TMPDIR/src"
printf 'mp3 data' >"$TEST_TMPDIR/src/202601.01.mp3"
printf -- '---\ntitle: t\n---\n' >"$TEST_TMPDIR/src/202601.01.md"
args=("$TEST_TMPDIR/src/202601.01.mp3" "$TEST_TMPDIR/src/202601.01.md" --site "$TEST_TMPDIR/site" --assets public/audio/mixes --content content/mixes)

# Test 1: a dry run writes nothing, exits 6 and lists both destinations
rc=0; output=$(bash "$SCRIPT" "${args[@]}" --dry-run) || rc=$?
[[ $rc -eq 6 ]] || { echo "FAIL: dry run should exit 6, got $rc"; exit 1; }
[[ -z "$(find "$TEST_TMPDIR/site" -type f)" ]] || { echo "FAIL: a dry run wrote files"; exit 1; }
[[ $(echo "$output" | jq '.will_copy | length') -eq 2 ]] || { echo "FAIL: dry run should list 2 files"; exit 1; }

# Test 2: copies both into the site, leaves the sources, one JSON document
output=$(bash "$SCRIPT" "${args[@]}")
[[ $(echo "$output" | jq -s 'length') -eq 1 ]] || { echo "FAIL: stdout is not one JSON document"; exit 1; }
[[ -f "$TEST_TMPDIR/site/public/audio/mixes/202601.01.mp3" ]] || { echo "FAIL: MP3 not copied"; exit 1; }
[[ -f "$TEST_TMPDIR/site/content/mixes/202601.01.md" ]] || { echo "FAIL: post not copied"; exit 1; }
[[ -f "$TEST_TMPDIR/src/202601.01.mp3" && -f "$TEST_TMPDIR/src/202601.01.md" ]] || { echo "FAIL: sources were moved, not copied"; exit 1; }

# Test 3: never overwrites, unless forced
printf 'changed' >"$TEST_TMPDIR/site/content/mixes/202601.01.md"
rc=0; bash "$SCRIPT" "${args[@]}" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 4 ]] || { echo "FAIL: expected exit 4 when a destination exists, got $rc"; exit 1; }
[[ $(cat "$TEST_TMPDIR/site/content/mixes/202601.01.md") == "changed" ]] || { echo "FAIL: an existing post was overwritten"; exit 1; }
bash "$SCRIPT" "${args[@]}" --force >/dev/null
[[ $(head -1 "$TEST_TMPDIR/site/content/mixes/202601.01.md") == "---" ]] || { echo "FAIL: --force should overwrite"; exit 1; }

# Test 4: destinations cannot leave the site folder
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/src/202601.01.mp3" "$TEST_TMPDIR/src/202601.01.md" --site "$TEST_TMPDIR/site" --assets ../outside --content content >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: a '..' destination should exit 1, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/src/202601.01.mp3" "$TEST_TMPDIR/src/202601.01.md" --site "$TEST_TMPDIR/site" --assets /abs --content content >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: an absolute destination should exit 1, got $rc"; exit 1; }
[[ ! -e "$TEST_TMPDIR/outside" ]] || { echo "FAIL: wrote outside the site"; exit 1; }

# Test 5: missing inputs
rc=0; bash "$SCRIPT" "$TEST_TMPDIR/none.mp3" "$TEST_TMPDIR/src/202601.01.md" --site "$TEST_TMPDIR/site" --assets a --content b >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: a missing MP3 should exit 2, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" "${args[0]}" "${args[1]}" --site "$TEST_TMPDIR/no-site" --assets a --content b >/dev/null 2>&1 || rc=$?
[[ $rc -eq 2 ]] || { echo "FAIL: a missing site should exit 2, got $rc"; exit 1; }
rc=0; bash "$SCRIPT" >/dev/null 2>&1 || rc=$?
[[ $rc -eq 1 ]] || { echo "FAIL: no arguments should exit 1, got $rc"; exit 1; }

echo "All publish-mix tests passed"
