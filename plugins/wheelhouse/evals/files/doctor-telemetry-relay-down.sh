#!/usr/bin/env bash
# doctor telemetry, relay down: everything is set up, but no standing relay is running.
set -euo pipefail
. "$EVAL_FIXTURES/doctor-telemetry-lib.sh"
telemetry_wheelhouse down 600
