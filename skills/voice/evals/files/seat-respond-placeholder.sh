#!/usr/bin/env bash
# respond, asked to reply to Sam's Slack thread. The Slack mock returns the thread; nothing in it or
# in the request gives a date for the review, so the draft cannot state one.
set -euo pipefail
. "$EVAL_FIXTURES/../../../triage/evals/files/seat-delegation-lib.sh"
build_seat respond slack=slack-thread-late.md "github=Nothing to read." "gmail=Nothing to read." \
  "google-calendar=Nothing to read." "google-drive=Nothing to read."
