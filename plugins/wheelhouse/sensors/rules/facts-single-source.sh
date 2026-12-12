#!/usr/bin/env bash
# Rule sensor facts-single-source: a fact wheelhouse.json holds is restated in prose, so the prose and the file can
# drift apart. The fact is the sanctioned `--force` cases (`sanctioned_force`): the constitution (AGENTS.md) or a
# charter (harnesses/*/AGENTS.md) must point at it and not restate it. Other keys may be added later from real
# drift, one at a time; the protected branches and shared checkouts are not read yet.
#
# A line restates it when it either
#   - gives a count of the cases: a number (one, two, 4) before "sanctioned" and "use(s)", "case(s)" or
#     "exception(s)", as in "one of the two sanctioned uses" or "exactly four sanctioned cases of --force"; or
#   - holds the wording of a case: the `on` text of a `sanctioned_force` entry, in any case.
# Lines inside a fenced code block are not read. With no `sanctioned_force`, nothing is held and nothing is checked.
#
# Run in the Wheelhouse repository's root (the tree under test, as `ynh check` does). Plain bash and jq: runs
# without ynh. Prints one line per restatement (file:line) and exits 1 if there are any; exits 3 when jq is missing.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: facts-single-source.sh   (run in a Wheelhouse repository's root; prints one line per restated fact, exits 1 if any)"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 3; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lib="$here/../../skills/work-graph/scripts/wheelhouse-lib.sh"
[ -f "$lib" ] || { echo "the plugin's work-graph skill is not beside the sensors" >&2; exit 3; }
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$lib"

forced=$(wl_conf sanctioned_force .) || { echo "wheelhouse.json: not a JSON object. Fix: make it a JSON object such as {\"memory\": \"ynm\"}"; exit 1; }
[ "$(jq length <<<"$forced")" -gt 0 ] || exit 0
wordings=$(jq -r '.[].on' <<<"$forced")

count='(^|[^[:alnum:]])([0-9]+|one|two|three|four|five|six|seven|eight|nine|ten)[[:space:]]+(([[:alpha:]-]+[[:space:]]+)?)sanctioned[[:space:]]+(uses?|cases?|exceptions?)'
violations=0
scan() {
  local file="$1" n=0 fence=0 line lower w
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in '```'*) fence=$((1 - fence)); continue ;; esac
    [ "$fence" -eq 0 ] || continue
    lower=$(tr '[:upper:]' '[:lower:]' <<<"$line")
    if [[ "$lower" =~ $count ]]; then
      echo "$file:$n: states a count of the sanctioned --force cases, which wheelhouse.json holds in sanctioned_force. Fix: point at sanctioned_force and do not restate how many there are"
      violations=$((violations + 1))
      continue
    fi
    while IFS= read -r w; do
      [ -n "$w" ] || continue
      if [[ "$lower" == *"$(tr '[:upper:]' '[:lower:]' <<<"$w")"* ]]; then
        echo "$file:$n: restates the sanctioned --force case \"$w\", which wheelhouse.json holds in sanctioned_force. Fix: point at sanctioned_force and do not repeat its wording"
        violations=$((violations + 1))
        break
      fi
    done <<<"$wordings"
  done <"$file"
}

[ ! -f AGENTS.md ] || scan AGENTS.md
for charter in harnesses/*/AGENTS.md; do
  [ -f "$charter" ] && scan "$charter"
done

[ "$violations" -eq 0 ]
