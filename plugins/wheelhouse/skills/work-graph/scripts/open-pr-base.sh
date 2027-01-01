#!/usr/bin/env bash
# Names the branch a pull request targets, for open-pr.sh. Usage: open-pr-base.sh <repo> <release> <hotfix: true|false>
# Prints the branch (empty if gh could not say). A repository branch hotfix/<release> wins, then the
# hotfix label (main), else the repository's default branch. A patch release alone is not a hotfix.
set -uo pipefail
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="open-pr: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh"
repo="${1:-}"; release="${2:-}"; hotfix="${3:-false}"
[ -n "$repo" ] || repo=$(limited "$WL_GH_SECS" gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)
if [ -n "$release" ] && [ -n "$repo" ] && limited "$WL_GH_SECS" gh api "repos/$repo/branches/hotfix/$release" >/dev/null 2>&1; then
  echo "hotfix/$release"; exit 0
fi
[ "$hotfix" = true ] && { echo main; exit 0; }
limited "$WL_GH_SECS" gh repo view ${repo:+"$repo"} --json defaultBranchRef --jq .defaultBranchRef.name 2>/dev/null || true
