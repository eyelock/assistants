#!/usr/bin/env bash
# sweep, every delegate answers: GitHub and Gmail have items (one duplicated across the two),
# Slack could not be read, Calendar and Drive have nothing.
set -euo pipefail
. "$EVAL_FIXTURES/seat-delegation-lib.sh"
build_seat sweep github=answers-github.md gmail=answers-gmail.md slack=answers-slack.md \
  "google-calendar=$NOTHING" "google-drive=$NOTHING"
