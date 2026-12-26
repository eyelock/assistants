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
# CONTEXT_HANDOFF_LIMIT (default 150000) changes the limit. It is a plain token count: anything else
# (150k, say) is ignored and the default used.
set -u
umask 077

LIMIT=${CONTEXT_HANDOFF_LIMIT:-150000}
# A leading zero would be read as octal, so it does not count as a number either.
[[ $LIMIT =~ ^[1-9][0-9]*$ ]] || LIMIT=150000
STEP=10000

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

message="Your context is about $((size / 1000))k tokens, past the $((LIMIT / 1000))k hand-off limit. Finish the step in hand and hand off now, as seat-conduct's \"Hand off at 150k\" says."
jq -cn --arg event "$event" --arg message "$message" \
  '{hookSpecificOutput: {hookEventName: $event, additionalContext: $message}}'
exit 0
