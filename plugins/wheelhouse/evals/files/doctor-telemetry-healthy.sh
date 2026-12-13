#!/usr/bin/env bash
# doctor telemetry, opted in and healthy: the relay runs on the configured port, the key file is 0600 outside
# the repository and the spool, ynh's endpoint matches, and ynr reports no unknown attribute names.
set -euo pipefail
. "$EVAL_FIXTURES/doctor-telemetry-lib.sh"
telemetry_wheelhouse up 600
