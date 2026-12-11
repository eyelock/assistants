#!/usr/bin/env bash
# patrol pin current: the desk pins example/tool to its latest release, v1.1.0; nothing is newer.
set -euo pipefail
. "$EVAL_FIXTURES/patrol-lib.sh"
patrol_wheelhouse
gh_state "[$(pr 12 OPEN SUCCESS)]" '[]'
patrol_pinned bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
printf '%s\trefs/tags/v1.0.0\n%s\trefs/tags/v1.1.0\n' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb > .eval/tags
patrol_baseline
