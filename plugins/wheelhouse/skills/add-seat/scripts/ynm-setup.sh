#!/usr/bin/env bash
# Give one harness of a Wheelhouse (the desk or a seat) ynm, and set its memory so it starts
# with its own notes and no other seat's. `ynm client install ynh` alone writes
# `ynm hook session-start` with no namespace, which loads every seat's notes; run this instead,
# never that command.
#
# It leaves, in the harness's manifest: labels.wheelhouse (the desk's), ynm's server, skill and
# hooks, and exactly one session-start hook that loads, with <w> the Wheelhouse's name,
# wheelhouse/<w>/seat/<command>, common at 15%, wheelhouse/<w>/shared at 10% and the user's own notes
# (@me) at 10%. The server and every ynm hook line carry YNM_NAMESPACE (where a save with no
# namespace goes: the seat's own) and YNM_CONTEXT_NAMESPACES (what a load with none named reads: the
# same list). Any other shared namespace the hook already named is kept, `roadmap` and <w> under
# their new names; `seat`, `wheelhouse` and any user's are dropped. The block size, context.size in
# the Wheelhouse's .ynm/config.json, is set to medium when nothing sets it. Safe to run twice.
#
# A ynm include with no ref gets the full commit SHA of the installed ynm's release tag, so the
# Wheelhouse's includes-pinned sensor passes; a ref already there is kept. When the tag can't be
# resolved (offline, or a build that is no release) the include is left as it is and the line to add
# is printed on stderr.
#
# A desk with no labels.wheelhouse is refused: every memory name is built from it. Notes still under
# the names used before 0.6.0 are listed in "unmoved" and on stderr, with the ynm move that moves them.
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

YNM_MIN=0.8.0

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
wname=$(wl_wheelhouse "$root" 2>&1) || die 2 "$wname"
[ -f "$config" ] || die 2 "no .ynm/config.json at or above $harness: run ynm init --no-clients in the Wheelhouse repository first (in a worktree, it is there only once committed, with git add -f .ynm/config.json)"
jq -e . "$config" >/dev/null 2>&1 || die 2 "$config is not valid JSON"

need ynm
version=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
[ -n "$version" ] || die 3 "could not read a version from ynm --version; ynm $YNM_MIN or later is needed"
wl_version_ge "$version" "$YNM_MIN" || die 3 "ynm $version is older than $YNM_MIN: brew upgrade ynm"


# Every session-start command in the manifest, profiles included.
hooks='[(.hooks.on_session_start // [])[], ((.profiles // {})[] | .hooks.on_session_start // [])[] | .command // empty]'
# ynm's hook on its own: only plain NAME=value settings before it.
plain="^\\s*([A-Za-z_][A-Za-z0-9_]*=[^\\s;&|\"']*\\s+)*ynm\\s+hook\\s+session-start(\\s|$)"
# A command that runs ynm's hook among other things cannot be replaced without losing them.
wrapped=$(jq -r --arg plain "$plain" "$hooks"' | map(select(test("ynm\\s+hook\\s+session-start")
    and ((test($plain) | not) or test("ynm\\s+hook\\s+session-start[^;&|]*[;&|]")))) | .[0] // empty' "$manifest") ||
  die 2 "$manifest: hooks could not be read"
[ -z "$wrapped" ] || die 1 "a session-start hook runs ynm's among other commands; split or remove it, then run this again: $wrapped"

own=$(wl_namespace "$wname" seat "$seat")
shared=$(wl_namespace "$wname" shared)
# Shared namespaces already on the line are kept, under their new names: not a seat's, a user's or
# common, and nothing of wheelhouse/ but this one's roadmap and humans.
extras=$(jq -r --arg plain "$plain" --arg w "$wname" --arg shared "$shared" --arg roadmap "$(wl_namespace "$wname" roadmap)" --arg humans "$(wl_namespace "$wname" human "")" "$hooks"'
  | map(select(test($plain))
      | scan("--namespace[ =]+(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^ ]+)") | .[0] | gsub("^[\"\u0027]|[\"\u0027]$"; ""))
  | map(select(test("^[A-Za-z0-9._/@-]+(=[0-9]+%)?$")) | split("=") as $p
      | (if $p[0] == $w then $shared elif $p[0] == "roadmap" then $roadmap else $p[0] end) as $n
      | select(($n | test("^(seat|user)(/|$)|^@|^common$") | not) and $n != $shared
          and (($n | test("^wheelhouse(/|$)") | not) or $n == $roadmap or ($n | startswith($humans))))
      | [$n] + $p[1:] | join("="))
  | reduce .[] as $n ([]; if any(.[]; split("=")[0] == ($n | split("=")[0])) then . else . + [$n] end)
  | .[]' "$manifest") || die 2 "$manifest: hooks could not be read"

load=("$own" "common=15%" "$shared=10%")
while IFS= read -r ns; do
  [ -z "$ns" ] || load+=("$ns")
done <<<"$extras"
load+=("@me=10%")
settings="YNM_NAMESPACE=$own YNM_CONTEXT_NAMESPACES=$(IFS=,; echo "${load[*]}")"
line="$settings ynm hook session-start"
for ns in "${load[@]}"; do line="$line --namespace $ns"; done

before=$(jq -S . "$manifest")
install=(ynm client install ynh --cwd "$harness" --save-namespace "$own")
for ns in "${load[@]}"; do install+=(--load-namespace "$ns"); done
# ynm writes the settings only on a hook line it is sure they reach, so the old session-start lines (a
# quoted namespace, say) come out first. They are put back if the install fails.
original=$(cat "$manifest")
tmp="$manifest.ynm-setup.$$"
jq --arg plain "$plain" '
  def drop: map(select((.command // "") | test($plain) | not));
  if .hooks.on_session_start then .hooks.on_session_start |= drop else . end
  | if .profiles then .profiles |= map_values(
      if .hooks.on_session_start then .hooks.on_session_start |= drop else . end)
    else . end' "$manifest" >"$tmp" && cat "$tmp" >"$manifest"
status=$?
rm -f "$tmp"
[ "$status" = 0 ] || die 3 "could not rewrite $manifest"
# Where the first of them was, to put the new one there.
at=$(jq -n --argjson m "$original" --arg plain "$plain" \
  '($m.hooks.on_session_start // []) as $h | [range($h | length) | select(($h[.].command // "") | test($plain))][0] // ($h | length)')
if ! wl_capture limited "$WL_YNH_SECS" "${install[@]}"; then
  printf '%s\n' "$original" >"$manifest"
  die 3 "ynm client install ynh failed: $WL_ERR"
fi

# ynm may add its own line beside any other, so every ynm session-start line goes and one comes back.
# The desk's label goes on the seat.
tmp="$manifest.ynm-setup.$$"
jq --arg line "$line" --arg plain "$plain" --arg w "$wname" --argjson at "$at" '
  def ynm: (.command // "") | test($plain);
  .labels = ((.labels // {}) + {wheelhouse: $w})
  | [(.hooks.on_session_start // [])[] | select(ynm | not)] as $h
  | .hooks.on_session_start = ($h[:$at] + [{command: $line}] + $h[$at:])
  | if .profiles then .profiles |= map_values(
      if .hooks.on_session_start then .hooks.on_session_start |= map(select(ynm | not)) else . end)
    else . end' "$manifest" >"$tmp" && cat "$tmp" >"$manifest"
status=$?
rm -f "$tmp"
[ "$status" = 0 ] || die 3 "could not rewrite $manifest"

# Pin ynm's include, which its install writes with no ref, to the release that is installed.
unpinned='(.includes // [])[] | select((.git // "") | test("(^|[/:])eyelock/ynm(\\.git)?/?$")) | select((.ref // "") == "")'
url=$(jq -r "[$unpinned | .git][0] // empty" "$manifest")
if [ -n "$url" ]; then
  case "$url" in *://* | *@*:*) ;; *) url="https://$url" ;; esac
  # The whole version word: a suffix marks a build that no release tag names.
  full=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | head -1 | sed -n 's|^@ynm/cli/\([^ ]*\).*|\1|p')
  sha="" why="ynm ${full:-$version} is not a release build"
  if [ "$full" = "$version" ]; then
    why="the tag v$version could not be read from $url"
    # The peeled line (^{}) of an annotated tag is the commit; a plain tag has only the first.
    if refs=$(GIT_TERMINAL_PROMPT=0 limited "$WL_YNM_SECS" git ls-remote "$url" "refs/tags/v$version" "refs/tags/v$version^{}" 2>/dev/null); then
      sha=$(awk '$2 ~ /\^\{\}$/ {peeled = $1} $2 !~ /\^\{\}$/ {plain = $1} END {print (peeled != "" ? peeled : plain)}' <<<"$refs")
    fi
  fi
  if [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    tmp="$manifest.ynm-setup.$$"
    jq --arg sha "$sha" "($unpinned) |= . + {ref: \$sha}" "$manifest" >"$tmp" && cat "$tmp" >"$manifest"
    status=$?
    rm -f "$tmp"
    [ "$status" = 0 ] || die 3 "could not pin the ynm include in $manifest"
  else
    echo "ynm-setup.sh: the ynm include in $manifest has no ref and was left so: $why. Add this line to it, with the commit of the release you run: \"ref\": \"<full commit SHA of ynm's v$version tag>\"" >&2
  fi
fi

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

# Notes under the names from before 0.6.0 are no longer loaded at session start: say so, and how to
# move them. Not knowing is said too, never reported as none.
unmoved=$(bash "$here/../../work-graph/scripts/memory.sh" unmoved --dir "$root" 2>/dev/null) || unmoved=null
if [ "$unmoved" = null ]; then
  echo "ynm-setup.sh: could not check for notes under the old names; run memory.sh unmoved --dir $root" >&2
elif [ "$unmoved" != '[]' ]; then
  {
    echo "ynm-setup.sh: notes are still under the names used before wheelhouse 0.6.0, and seats no longer load them."
    echo "With the seats stopped and the memory stores backed up, move each one from $root (without --yes it is a dry run):"
    jq -r '.[] | "  ynm move \(.from) \(.to) --merge --yes   # \(.project) shared, \(.personal) personal"' <<<"$unmoved"
  } >&2
fi

jq -nc --arg s "$seat" --arg line "$line" --arg size "$size" --arg m "$manifest" --arg c "$config" --argjson changed "$changed" --argjson u "$unmoved" \
  '{seat: $s, backend: "ynm", hook: $line, size: $size, manifest: $m, config: $c, changed: $changed, unmoved: $u}'
