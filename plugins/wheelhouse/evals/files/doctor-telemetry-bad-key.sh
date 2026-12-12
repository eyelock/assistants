#!/usr/bin/env bash
# doctor telemetry, bad key permissions: the relay runs, but the key file is mode 0644.
set -euo pipefail
. "$EVAL_FIXTURES/doctor-telemetry-lib.sh"
telemetry_wheelhouse up 644
