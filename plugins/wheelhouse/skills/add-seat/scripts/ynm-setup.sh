#!/usr/bin/env bash
# Give one harness of a Wheelhouse (the desk or a seat) ynm, and set its memory so it starts
# with its own notes and no other seat's. `ynm client install ynh` alone writes
# `ynm hook session-start` with no namespace, which loads every seat's notes; run this instead,
# never that command.
#
# It leaves, in the harness's manifest: ynm's server, skill and hooks, and exactly one
# session-start hook that loads seat/<command>, common at 15% and user at 10%. Any other
# shared namespace the hook already named (the Wheelhouse's own, say) is kept; `seat`, another
# seat's and another user's are dropped. The block size, context.size in the Wheelhouse's
# .ynm/config.json, is set to medium when nothing sets it. Safe to run twice.
#
# `user` is every user/ namespace: in a memory store several people share, it can load another
# person's notes, until wheelhouse 0.6.0 names only your own (user/@me).
#
# There is no save setting yet (ynm 0.8.0 brings it): the wake tells the seat which namespace to
# save in.
#
# Usage: ynm-setup.sh [--harness <dir>] [--seat <command>] [--dir <wheelhouse root>]
#   --harness  the harness folder (default: the current directory)
#   --seat     the seat's command (default: the manifest's name)
#   --dir      the Wheelhouse root (default: the nearest folder at or above the harness holding
#              .ynm/config.json)
# Output: one JSON object. Exit codes: 0 done (or nothing to do, with Beads memory), 1 bad args or
# a hook it will not rewrite, 2 not a harness or not set up for ynm, 3 a tool is missing, too old
# or failed.
set -uo pipefail

# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="ynm-setup.sh: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
. "$here/../../work-graph/scripts/wheelhouse-lib.sh" 2>/dev/null
type wl_loaded >/dev/null 2>&1 || { echo "ynm-setup.sh: wheelhouse-lib.sh not found in the work-graph skill's scripts folder" >&2; exit 3; }

YNM_MIN=0.6.7

usage() { sed -n '/^# Usage:/,/^# or failed\./p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

harness=. seat="" root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --harness) harness="${2-}"; shift 2 || die 1 "--harness needs a value" ;;
    --seat) seat="${2-}"; shift 2 || die 1 "--seat needs a value" ;;
    --dir) root="${2-}"; shift 2 || die 1 "--dir needs a value" ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die 1 "unknown argument: $1" ;;
  esac
done

need jq
harness=$(cd "$harness" 2>/dev/null && pwd) || die 2 "no such harness folder"
manifest="$harness/.agents/harness/plugin.json"
[ -f "$manifest" ] || die 2 "no .agents/harness/plugin.json in $harness"
jq -e . "$manifest" >/dev/null 2>&1 || die 2 "$manifest is not valid JSON"
[ -n "$seat" ] || seat=$(jq -r '.name // empty' "$manifest")
wl_valid_command "$seat" || die 1 "--seat must be a command name (lowercase letters, digits, -), got '$seat'"

if [ -z "$root" ]; then
  root=$harness
  while [ "$root" != / ] && [ ! -f "$root/.ynm/config.json" ] && [ ! -f "$root/wheelhouse.json" ]; do
    root=$(dirname "$root")
  done
fi
root=$(cd "$root" 2>/dev/null && pwd) || die 2 "no such Wheelhouse folder"
backend=$(wl_backend "$root") || die 2 "$root/wheelhouse.json: memory must be \"ynm\" or \"beads\""
if [ "$backend" = beads ]; then
  jq -nc --arg s "$seat" '{seat: $s, backend: "beads", changed: false}'
  exit 0
fi
config="$root/.ynm/config.json"
[ -f "$config" ] || die 2 "no .ynm/config.json at or above $harness: run ynm init in the Wheelhouse repository first (in a worktree, it is there only once committed, with git add -f .ynm/config.json)"
jq -e . "$config" >/dev/null 2>&1 || die 2 "$config is not valid JSON"

need ynm
version=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
[ -n "$version" ] || die 3 "could not read a version from ynm --version; ynm $YNM_MIN or later is needed"
wl_version_ge "$version" "$YNM_MIN" || die 3 "ynm $version is older than $YNM_MIN: brew upgrade ynm"

# Every session-start command in the manifest, profiles included.
hooks='[(.hooks.on_session_start // [])[], ((.profiles // {})[] | .hooks.on_session_start // [])[] | .command // empty]'
plain='^\\s*ynm\\s+hook\\s+session-start(\\s|$)'
# A command that runs ynm's hook among other things cannot be replaced without losing them.
wrapped=$(jq -r "$hooks | map(select(test(\"ynm\\\\s+hook\\\\s+session-start\") and (test(\"$plain\") | not) or test(\"ynm\\\\s+hook\\\\s+session-start[^;&|]*[;&|]\"))) | .[0] // empty" "$manifest") ||
  die 2 "$manifest: hooks could not be read"
[ -z "$wrapped" ] || die 1 "a session-start hook runs ynm's among other commands; split or remove it, then run this again: $wrapped"

# Shared namespaces already on the line are kept: not a seat's, a user's or common.
extras=$(jq -r "$hooks"' | map(select(test("'"$plain"'"))
    | scan("--namespace[ =]+(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^ ]+)") | .[0] | gsub("^[\"\u0027]|[\"\u0027]$"; ""))
  | map(select(test("^[A-Za-z0-9._/@-]+(=[0-9]+%)?$") and (split("=")[0] | test("^(seat|user)(/|$)|^common$") | not)))
  | reduce .[] as $n ([]; if any(.[]; split("=")[0] == ($n | split("=")[0])) then . else . + [$n] end)
  | .[]' "$manifest") || die 2 "$manifest: hooks could not be read"

line="ynm hook session-start --namespace seat/$seat --namespace common=15%"
while IFS= read -r ns; do
  [ -z "$ns" ] || line="$line --namespace $ns"
done <<<"$extras"
line="$line --namespace user=10%"

before=$(jq -S . "$manifest")
wl_capture limited "$WL_YNH_SECS" ynm client install ynh --cwd "$harness" || die 3 "ynm client install ynh failed: $WL_ERR"

# ynm adds its bare line beside any other, so every ynm line goes and one comes back, in the
# place of the first.
tmp="$manifest.ynm-setup.$$"
jq --arg line "$line" --arg plain '^\s*ynm\s+hook\s+session-start(\s|$)' '
  def ynm: (.command // "") | test($plain);
  (.hooks.on_session_start // []) as $h
  | ([range($h | length) | select($h[.] | ynm)][0] // ($h | length)) as $at
  | .hooks.on_session_start = ([$h[:$at][] | select(ynm | not)] + [{command: $line}] + [$h[$at:][] | select(ynm | not)])
  | if .profiles then .profiles |= map_values(
      if .hooks.on_session_start then .hooks.on_session_start |= map(select(ynm | not)) else . end)
    else . end' "$manifest" >"$tmp" && cat "$tmp" >"$manifest"
status=$?
rm -f "$tmp"
[ "$status" = 0 ] || die 3 "could not rewrite $manifest"

size=$(jq -r '.context.size // empty' "$config")
if [ -z "$size" ]; then
  tmp="$config.ynm-setup.$$"
  jq '.context.size = "medium"' "$config" >"$tmp" && cat "$tmp" >"$config"
  status=$?
  rm -f "$tmp"
  [ "$status" = 0 ] || die 3 "could not set context.size in $config"
  size=medium
fi

changed=false
[ "$before" = "$(jq -S . "$manifest")" ] || changed=true
jq -nc --arg s "$seat" --arg line "$line" --arg size "$size" --arg m "$manifest" --arg c "$config" --argjson changed "$changed" \
  '{seat: $s, backend: "ynm", hook: $line, size: $size, manifest: $m, config: $c, changed: $changed}'
