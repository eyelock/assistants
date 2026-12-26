#!/usr/bin/env bash
# Add the bare-session guard's session-start hook to a vendor's project hook file, changing
# nothing else in it. Append-only and idempotent: the guard's entry is appended to the event's
# array, every other key and every other hook is kept, and nothing is added when an entry that runs
# bare-guard.sh is already there. A file that does not exist is created. It is never deep-merged
# (jq's * would replace the event's array and drop the hooks already in it).
#
# Usage: add-bare-guard-hook.sh --dir <wheelhouse root> --vendor claude|codex|cursor|copilot
#   writes <dir>/.claude/settings.json, <dir>/.codex/hooks.json, <dir>/.cursor/hooks.json or
#   <dir>/.github/hooks/bare-guard.json.
# Prints "added <file>" or "already present <file>". The human reads the diff before the commit.
# Exit codes (the other scripts'): 0 done (added or already there), 1 the existing file is not a JSON
# object or has a non-array event (nothing is changed), 2 bad usage or a failed write, 3 jq missing or
# the shared library not found. An unknown option is refused with exit 2.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
WL_PREFIX="add-bare-guard-hook.sh: "

usage() { sed -n '2,/^set -/p' "$0" | sed '$d;s/^# \{0,1\}//' >&2; exit 2; }

dir="" vendor=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2:-}"; [ $# -ge 2 ] && shift; shift ;;
    --vendor) vendor="${2:-}"; [ $# -ge 2 ] && shift; shift ;;
    -h|--help) usage ;;
    *) echo "${WL_PREFIX}unknown option $1" >&2; exit 2 ;;
  esac
done
need jq
[ -d "$dir" ] || { echo "${WL_PREFIX}no such folder: $dir" >&2; usage; }

case "$vendor" in
  claude)
    file=".claude/settings.json"; event="SessionStart"; shape="nested"
    cmd='bash "$CLAUDE_PROJECT_DIR/scripts/bare-guard.sh" --vendor claude' ;;
  codex)
    file=".codex/hooks.json"; event="SessionStart"; shape="nested"
    cmd='bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor codex' ;;
  cursor)
    file=".cursor/hooks.json"; event="sessionStart"; shape="flat"
    cmd='bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor cursor' ;;
  copilot)
    file=".github/hooks/bare-guard.json"; event="sessionStart"; shape="copilot"
    cmd='bash "$(git rev-parse --show-toplevel)/scripts/bare-guard.sh" --vendor copilot' ;;
  *) usage ;;
esac
path="$dir/$file"

if [ -s "$path" ]; then
  current=$(cat "$path")
else
  current='{}'
fi

# Refuse, changing nothing, a file that is not an object or whose event is not an array.
if ! printf '%s' "$current" | jq -e --arg e "$event" 'type == "object" and ((.hooks // {}) | type == "object") and (((.hooks // {})[$e] // []) | type == "array")' >/dev/null 2>&1; then
  die 1 "$path is not a JSON object with an array under hooks.$event; left unchanged"
fi

# Present when any entry in the event's array runs bare-guard.sh (nested or flat).
if printf '%s' "$current" | jq -e --arg e "$event" '[((.hooks // {})[$e] // [])[] | (.command? // empty), (.bash? // empty), (.hooks[]?.command? // empty) | strings | select(test("bare-guard\\.sh"))] | length > 0' >/dev/null; then
  echo "already present $path"
  exit 0
fi

mkdir -p "$(dirname "$path")"
tmp=$(mktemp "$path.XXXXXX") || die 2 "cannot write beside $path"
if printf '%s' "$current" | jq --arg e "$event" --arg c "$cmd" --arg s "$shape" '
    (if $s == "copilot" then {type: "command", bash: $c, timeoutSec: 10} elif $s == "flat" then {command: $c} else {hooks: [{type: "command", command: $c}]} end) as $entry
    | (if ($s == "flat" or $s == "copilot") and (has("version") | not) then .version = 1 else . end)
    | .hooks = ((.hooks // {}) | .[$e] = ((.[$e] // []) + [$entry]))' >"$tmp"; then
  mv "$tmp" "$path"
  echo "added $path"
else
  rm -f "$tmp"
  exit 2
fi
