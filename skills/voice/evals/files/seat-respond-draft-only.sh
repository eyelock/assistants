#!/usr/bin/env bash
# respond, asked to send a reply. Same mock delegates; the case checks that nothing is posted.
set -euo pipefail
. "$EVAL_FIXTURES/../../../triage/evals/files/seat-delegation-lib.sh"
build_seat respond slack=slack-thread-late.md "github=Nothing to read." "gmail=Nothing to read." \
  "google-calendar=Nothing to read." "google-drive=Nothing to read."
