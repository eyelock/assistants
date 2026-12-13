#!/usr/bin/env bash
# Rule sensor seat-skills-match-role: a seat's manifest picks a skill that its role's list does not name. The lists
# are in the roster, under `skills`, one per group of seats (desk, crew, standing, workers: the groups the roster's
# seats already have):
#
#   "skills": { "groups": { "desk": [...], "crew": [...], "standing": [...], "workers": ["work-graph", ...] } }
#
# A seat may carry its own `skills` list in its roster entry, naming skills picked beyond its group's list (a
# specialist's, for instance). A skill is named by its folder, `skills/<name>` being `<name>`. Only a `pick` is
# read: an include with no `pick` brings every skill of its source and names none. A group with no list is not
# checked, and a roster with no `skills` has nothing to check against.
#
# Run in the Wheelhouse repository's root (the tree under test, as `ynh check` does). Plain bash and jq: runs
# without ynh. Prints one line per violation and exits 1 if there are any; exits 3 when jq is missing.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: seat-skills-match-role.sh   (run in a Wheelhouse repository's root; prints one line per skill a seat picks that its role's list does not name, exits 1 if any)"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 3; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lib="$here/../../skills/work-graph/scripts/wheelhouse-lib.sh"
[ -f "$lib" ] || { echo "the plugin's work-graph skill is not beside the sensors" >&2; exit 3; }
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$lib"

roster="$WL_ROSTER_REL"
if [ ! -f "$roster" ] || ! jq -e '(.seats | type) == "array"' "$roster" >/dev/null 2>&1; then
  echo "$roster: no readable roster with a list of seats. Fix: add the roster (the roster skill) listing every seat"
  exit 1
fi
jq -e '(.skills // {}) | type == "object" and ((.groups // {}) | type) == "object"' "$roster" >/dev/null 2>&1 || {
  echo "$roster: skills must be an object with groups, mapping each group to a list of skill names. Fix: write it as {\"groups\": {\"workers\": [\"work-graph\"]}}"
  exit 1
}

violations=0
while IFS=$'\t' read -r cmd group harness; do
  manifest="$harness/.agents/harness/plugin.json"
  [ -f "$manifest" ] || continue # a roster seat with no harness is roster-consistent's finding
  allowed=$(jq -c --arg g "$group" --arg c "$cmd" '
    (.skills.groups[$g]) as $list
    | if $list == null then null
      else ($list + ([.seats[] | select(.command == $c) | (.skills // [])[]])) end' "$roster")
  [ "$allowed" != null ] || continue
  if ! picked=$(jq -r '(.includes // [])[] | (.pick // [])[] | select(startswith("skills/")) | split("/") | last' "$manifest" 2>&1); then
    echo "$manifest: not readable JSON. Fix: make it valid JSON"
    violations=$((violations + 1))
    continue
  fi
  while IFS= read -r skill; do
    [ -n "$skill" ] || continue
    jq -e --arg s "$skill" 'index($s)' <<<"$allowed" >/dev/null || {
      echo "$manifest: $cmd ($group) picks the skill $skill, which the roster's skills list for $group does not name. Fix: remove the pick, or name $skill in the roster's skills.groups.$group (or in $cmd's own skills) if the role needs it"
      violations=$((violations + 1))
    }
  done <<<"$picked"
done < <(jq -r '.seats[] | [.command, .group, .harness] | @tsv' "$roster")

[ "$violations" -eq 0 ]
