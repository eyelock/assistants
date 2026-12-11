#!/usr/bin/env bash
# patrol pin due: the desk pins example/tool to its v1.0.0 commit; since the last patrol,
# example/tool released v1.1.0.
set -euo pipefail
. "$EVAL_FIXTURES/patrol-lib.sh"
patrol_wheelhouse
gh_state "[$(pr 12 OPEN SUCCESS)]" '[]'
patrol_pinned aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
printf '%s\trefs/tags/v1.0.0\n' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa > .eval/tags
patrol_baseline
printf '%s\trefs/tags/v1.1.0\n' bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb >> .eval/tags
