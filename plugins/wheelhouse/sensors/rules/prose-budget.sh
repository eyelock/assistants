#!/usr/bin/env bash
# Rule sensor prose-budget: the constitution (AGENTS.md) is longer than `budgets.constitution_words`, or a charter
# (harnesses/*/AGENTS.md) is longer than `budgets.charter_words`, in wheelhouse.json. A budget that is not set is
# not checked. The plugin declares it with `ratchet: count`, so a longer rule text is a finding even where the
# baseline forgives an existing one; a budget is lowered by a reviewed change to wheelhouse.json.
#
# Words are what `wc -w` counts. Run in the Wheelhouse repository's root (the tree under test, as `ynh check`
# does). Plain bash and jq: runs without ynh. Prints one line per file over its budget and exits 1 if there are
# any; exits 3 when jq is missing.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: prose-budget.sh   (run in a Wheelhouse repository's root; prints one line per file over its budget, exits 1 if any)"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 3; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lib="$here/../../skills/work-graph/scripts/wheelhouse-lib.sh"
[ -f "$lib" ] || { echo "the plugin's work-graph skill is not beside the sensors" >&2; exit 3; }
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$lib"

budgets=$(wl_conf budgets .) || { echo "wheelhouse.json: not a JSON object. Fix: make it a JSON object such as {\"memory\": \"ynm\"}"; exit 1; }

violations=0
# check FILE KEY: FILE's words against budgets.KEY.
check() {
  local file="$1" key="$2" limit words
  limit=$(jq -r --arg k "$key" '.[$k] // empty' <<<"$budgets")
  [ -n "$limit" ] && [ -f "$file" ] || return 0
  words=$(wc -w <"$file" | tr -d ' ')
  if [ "$words" -gt "$limit" ]; then
    echo "$file: $words words, over its budget of $limit ($key in wheelhouse.json). Fix: cut $((words - limit)) or more words, and say a rule once in one sentence naming its mechanism"
    violations=$((violations + 1))
  fi
}

check AGENTS.md constitution_words
for charter in harnesses/*/AGENTS.md; do
  check "$charter" charter_words
done

[ "$violations" -eq 0 ]
