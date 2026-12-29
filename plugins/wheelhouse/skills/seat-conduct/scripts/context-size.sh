#!/usr/bin/env bash
# Hook for before_prompt and after_tool: tell a seat its context size once it is past the hand-off limit.
# Reads the hook's JSON on stdin, takes the token usage of the last reply in the session's own transcript,
# and prints it back as additional context. Silent below the limit, inside a subagent, and on a vendor
# whose payload names no transcript with usage. It never fails the call: it always exits 0.
#
# Past the limit, before_prompt says so every time; after_tool only on first crossing and then once per
# further STEP tokens, so a long turn is not flooded.
#
# Only Claude Code's transcript carries usage this reads; on other vendors it stays silent.
#
# Usage: context-size.sh < hook-payload.json    (--help prints this header)
# The limit follows the session's context level: 250000 for small, 400000 for medium or no level,
# 600000 for large. ynh tells a hook no level, so it is read from where ynh told Claude Code to compact:
# --autocompact 300000 (small), 500000 (medium) or 700000 (large) on the nearest `claude` process above.
# Any other value, or none, gives 400000. A model whose window is below the limit compacts first and the
# hook never speaks: set CONTEXT_HANDOFF_LIMIT below the window there.
# CONTEXT_HANDOFF_LIMIT overrides the level. It is a plain token count: anything else (400k, say) is
# ignored.
set -u
umask 077

SMALL=250000
MEDIUM=400000
LARGE=600000
STEP=10000
LIMIT=${CONTEXT_HANDOFF_LIMIT:-}
# A leading zero would be read as octal, so it does not count as a number either.
[[ $LIMIT =~ ^[1-9][0-9]*$ ]] || LIMIT=

# The limit for the level the session was started at.
level_limit() {
  local pid=$PPID args name depth=0
  while [ "${pid:-0}" -gt 1 ] && [ "$depth" -lt 10 ]; do
    args=$(ps -ww -o command= -p "$pid" 2>/dev/null)
    if [[ $args =~ [[:space:]]--autocompact[=[:space:]]([0-9]+) ]]; then
      case ${BASH_REMATCH[1]} in
        300000) echo "$SMALL" ;;
        700000) echo "$LARGE" ;;
        *) echo "$MEDIUM" ;;
      esac
      return
    fi
    # Stop at the session's own claude: a flag further up belongs to another session.
    name=${args%% *}
    [ "${name##*/}" != claude ] || break
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    depth=$((depth + 1))
  done
  echo "$MEDIUM"
}

if [ "${1:-}" = --help ]; then
  sed -n '2,/^set -u$/p' "$0" | sed '$d; s/^# \{0,1\}//'
  exit 0
fi

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
field() { printf '%s' "$payload" | jq -r "$1 // empty" 2>/dev/null; }

# A subagent's hooks carry the parent's transcript: its size is not the subagent's.
[ -z "$(field .agent_id)" ] || exit 0
transcript=$(field .transcript_path)
event=$(field .hook_event_name)
[ -n "$transcript" ] && [ -f "$transcript" ] && [ -n "$event" ] || exit 0

# Only the tail: a long transcript is tens of megabytes and this runs after every tool call.
size=$(tail -n 200 "$transcript" | jq -rR '
  fromjson? | select(.type == "assistant" and .isSidechain != true) | .message.usage // empty
  | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)
  | select(. > 0)' 2>/dev/null | tail -n 1)
[ -n "$size" ] || exit 0

# Below the smallest limit no level matters, so the process walk is skipped.
[ -n "$LIMIT" ] || { [ "$size" -ge "$SMALL" ] && LIMIT=$(level_limit) || LIMIT=$SMALL; }

mark="${TMPDIR:-/tmp}/wheelhouse-context-$(printf '%s' "$transcript" | cksum | cut -d' ' -f1)"
if [ "$size" -lt "$LIMIT" ]; then
  # Back under (after a compaction): the next crossing is new.
  rm -f "$mark"
  exit 0
fi

level=$(((size - LIMIT) / STEP))
if [ "$event" = PostToolUse ] && [ -f "$mark" ]; then
  last=$(cat "$mark" 2>/dev/null)
  [ "$level" -gt "${last:-0}" ] || exit 0
fi
printf '%s\n' "$level" >"$mark" 2>/dev/null

message="Your context is about $((size / 1000))k tokens, past the $((LIMIT / 1000))k hand-off limit. Finish the step in hand and hand off now, as seat-conduct's \"Hand off at the limit\" says."
jq -cn --arg event "$event" --arg message "$message" \
  '{hookSpecificOutput: {hookEventName: $event, additionalContext: $message}}'
exit 0
