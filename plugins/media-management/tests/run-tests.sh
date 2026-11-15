#!/usr/bin/env bash
# Run all test scripts and report pass/fail summary.
# Usage: run-tests.sh [--scripts-only] [--hooks-only] [--generate-fixtures]

set -euo pipefail

# Tests never read the user's real configuration: no MEDIA_MGMT_* path from
# the shell, and a config.json path that does not exist.
unset MEDIA_MGMT_DOWNLOADS MEDIA_MGMT_LIBRARY_IMPORT MEDIA_MGMT_LIBRARY_STORAGE \
  MEDIA_MGMT_ARCHIVE_WORKDIR MEDIA_MGMT_PROCESSED MEDIA_MGMT_REKORDBOX_MCP_PATH \
  MEDIA_MGMT_MIX_RECORDINGS MEDIA_MGMT_MIX_ARTIST MEDIA_MGMT_MIX_ALBUM MEDIA_MGMT_MIX_GENRE \
  MEDIA_MGMT_MIX_GROUPING MEDIA_MGMT_MIX_TITLE_PREFIX MEDIA_MGMT_MIX_POST_TAGS \
  MEDIA_MGMT_MIX_POST_INTRO MEDIA_MGMT_SITE_ROOT MEDIA_MGMT_SITE_ASSETS_FOLDER \
  MEDIA_MGMT_SITE_CONTENT_FOLDER MEDIA_MGMT_SITE_DEPLOY_COMMAND
export MEDIA_MGMT_CONFIG_PATH=/nonexistent/media-management/config.json

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PASS=0
FAIL=0
SKIP=0
FAILED_TESTS=()

SCRIPTS_ONLY=false
HOOKS_ONLY=false
GENERATE_FIXTURES=false

for arg in "$@"; do
  case "$arg" in
    --scripts-only) SCRIPTS_ONLY=true ;;
    --hooks-only) HOOKS_ONLY=true ;;
    --generate-fixtures) GENERATE_FIXTURES=true ;;
  esac
done

# Generate fixtures if requested or if they don't exist
if [[ "$GENERATE_FIXTURES" == true ]] || [[ ! -f "$SCRIPT_DIR/fixtures/track1.mp3" ]]; then
  echo "=== Generating test fixtures ==="
  bash "$SCRIPT_DIR/fixtures/generate-fixtures.sh" "$SCRIPT_DIR/fixtures"
  echo ""
fi

run_test() {
  local test_file="$1"
  local name
  name=$(basename "$test_file")
  printf "  %-45s " "$name"

  local rc=0
  bash "$test_file" "$SCRIPT_DIR/fixtures" "$PROJECT_ROOT" > /tmp/test-output-$$ 2>&1 || rc=$?
  if [[ $rc -eq 0 ]]; then
    echo "PASS"
    ((PASS++)) || true
  elif [[ $rc -eq 77 ]]; then
    echo "SKIP"
    ((SKIP++)) || true
    sed 's/^/    | /' /tmp/test-output-$$
  else
    echo "FAIL"
    ((FAIL++)) || true
    FAILED_TESTS+=("$test_file")
    # Show failure output indented
    sed 's/^/    | /' /tmp/test-output-$$
  fi
  rm -f /tmp/test-output-$$
}

if [[ "$HOOKS_ONLY" != true ]]; then
  echo "=== Script Tests ==="
  for test_file in "$SCRIPT_DIR"/scripts/test-*.sh; do
    [[ -f "$test_file" ]] || continue
    run_test "$test_file"
  done
  echo ""
fi

if [[ "$SCRIPTS_ONLY" != true ]]; then
  echo "=== Hook Tests ==="
  for test_file in "$SCRIPT_DIR"/hooks/test-*.sh; do
    [[ -f "$test_file" ]] || continue
    run_test "$test_file"
  done
  echo ""
fi

echo "=== Results ==="
echo "  Passed: $PASS"
echo "  Failed: $FAIL"
echo "  Skipped: $SKIP"

if [[ ${#FAILED_TESTS[@]} -gt 0 ]]; then
  echo ""
  echo "  Failed tests:"
  for t in "${FAILED_TESTS[@]}"; do
    echo "    - $t"
  done
fi

exit $((FAIL > 0 ? 1 : 0))
