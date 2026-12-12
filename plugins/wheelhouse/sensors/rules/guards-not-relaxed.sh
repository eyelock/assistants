#!/usr/bin/env bash
# Rule sensor guards-not-relaxed: a guard is in `log` mode, so it lets the command run and writes a line
# instead of refusing it. `guards.mode` is "log" for every guard, or `guards.overrides` sets one guard to "log"
# (wheelhouse.json). A Wheelhouse starts its guards in log mode while it watches the log, so this sensor
# ships advisory: it reports the relaxation and does not block.
#
# Run in the Wheelhouse repository's root (the tree under test, as `ynh check` does). Plain bash and jq: runs
# without ynh. Prints one line per relaxed guard and exits 1 if there are any; exits 3 when jq is missing.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: guards-not-relaxed.sh   (run in a Wheelhouse repository's root; prints one line per guard in log mode, exits 1 if any)"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 3; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lib="$here/../../skills/work-graph/scripts/wheelhouse-lib.sh"
[ -f "$lib" ] || { echo "the plugin's work-graph skill is not beside the sensors" >&2; exit 3; }
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$lib"

guards=$(wl_conf guards .) || { echo "wheelhouse.json: not a JSON object. Fix: make it a JSON object such as {\"memory\": \"ynm\"}"; exit 1; }
out=$(jq -r '
  (if .mode == "log" then "wheelhouse.json: guards.mode is \"log\", so every guard lets its command run. Fix: set it to \"block\" (or remove it)" else empty end),
  (.overrides // {} | to_entries[] | select(.value == "log")
    | "wheelhouse.json: the \(.key) guard is in log mode (guards.overrides). Fix: remove the override so it blocks")' <<<"$guards")
[ -z "$out" ] || printf '%s\n' "$out"
[ -z "$out" ]
