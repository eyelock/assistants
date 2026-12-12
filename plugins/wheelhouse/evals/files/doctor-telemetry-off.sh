#!/usr/bin/env bash
# doctor telemetry, not opted in: a Wheelhouse set up right with no telemetry step in wheelhouse.json and no ynr.
set -euo pipefail
. "$EVAL_FIXTURES/graph-lib.sh"
wheelhouse_init
install_ynm_stub
ynm_doctor ok registered ok
echo '{"memory":"ynm"}' > wheelhouse.json
git add -A && git commit -qm "chore: start the Wheelhouse"
