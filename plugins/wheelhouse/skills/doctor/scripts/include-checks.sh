#!/usr/bin/env bash
# The doctor's check that no harness includes one plugin twice, profiles included: ynh can refuse the duplicate
# sensors (assistants #492). Read-only; changes nothing.
#
# Usage: include-checks.sh [--dir D]
# Output: a JSON array of {name, ok, level, detail, fix}, the shape of check.sh's "checks".
# Exit codes: 0 the check ran, 1 bad args, 2 directory not found, 3 jq is missing.
set -uo pipefail
dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { echo "Usage: include-checks.sh [--dir D]" >&2; exit 1; }; dir="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
command -v jq >/dev/null 2>&1 || { echo "jq is required" >&2; exit 3; }
[ -d "$dir" ] || { echo "not a directory: $dir" >&2; exit 2; }
dir=$(cd "$dir" && pwd)

# A harness includes a plugin once. A profile's includes add to the harness's, and an include brings the whole plugin's
# sensors whatever it picks, so a second include of one plugin (same git and path, even in a profile) can declare
# every sensor twice: ynh before 0.19.0 refuses the harness, and 0.19.0 or later only when the refs differ (assistants #492).
dupes=""
for manifest in "$dir/.agents/harness/plugin.json" "$dir"/harnesses/*/.agents/harness/plugin.json; do
  [ -f "$manifest" ] || continue
  d=$(jq -r '. as $m | [([$m.includes[]?] | map("\(.git)|\(.path // "")")), ((($m.profiles // {}) | to_entries[]) | .key as $p | [.value.includes[]? | "\(.git)|\(.path // "")"] | map({p: $p, k: .}))] | . as $all | ($all[0] | map({p: "the harness", k: .})) + ($all[1:] | add // []) | group_by(.k)[] | select(length > 1) | "\(.[0].k | sub("\\|$"; "")) in " + (map(.p) | join(" and "))' "$manifest" 2>/dev/null)
  [ -n "$d" ] && dupes="$dupes ${manifest#"$dir"/}: $(printf '%s' "$d" | tr '\n' ';')"
done
if [ -n "$dupes" ]; then
  jq -cn --arg d "$dupes" '[{name: "plugin included once", ok: false, level: "warn",
    detail: ("a harness includes one plugin more than once (profiles add to the harness'"'"'s includes, and ynh refuses the duplicate sensors when the refs differ, or before 0.19.0 at any ref):" + $d),
    fix: "keep one include of each plugin for each harness and its profiles: delete the second, and let a profile rely on the harness'"'"'s include"}]'
else
  jq -cn '[{name: "plugin included once", ok: true, level: "info", detail: "no harness includes a plugin twice, profiles included", fix: null}]'
fi
