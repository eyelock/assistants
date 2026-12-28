#!/usr/bin/env bash
# The doctor's checks of the prepared brief: for each seat that wakes with ynm's brief (wheelhouse.json's
# "wake" or "seat_wake", with ynm memory), its session-start hook names its own namespace and the shared one,
# and ynm's config shows the latest handoff and the Kudos since the last start and lets lessons and human
# feedback make a rule alone. Reads only configuration files and `ynm --version`; nothing of ynm's internals.
#
#   brief-checks.sh [--dir <wheelhouse repo>]
#
# Output: a JSON array of {name, ok, level, detail, fix}; empty when no seat has the brief on. Read-only.
# Exit codes: 0 the checks ran, 1 bad args, 3 jq or the library is missing.
set -uo pipefail
dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2-}"; shift 2 || exit 1 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
need jq

# The shared namespace: where ynm puts what is written without one, as memory.sh writes shared facts.
shared=common
share=15% # 1,500 of large's 10,000 characters (the default size); medium gives 900, small 450
ynm_min=0.6.7

checks="[]"
add() {
  checks=$(jq -c --arg n "$1" --argjson ok "$2" --arg l "$3" --arg d "$4" --arg f "${5:-}" \
    '. + [{name: $n, ok: $ok, level: $l, detail: $d, fix: (if $f == "" then null else $f end)}]' <<<"$checks")
}

roster="$dir/$WL_ROSTER_REL"
brief=()
if [ -f "$roster" ]; then
  while IFS=$'\t' read -r cmd harness; do
    [ "$(wl_wake_mode "$cmd" "$dir")" = brief ] && brief+=("$cmd"$'\t'"$harness")
  done < <(jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
fi
if [ "${#brief[@]}" = 0 ]; then echo "$checks"; exit 0; fi

nons="" noshared=""
for entry in "${brief[@]}"; do
  cmd="${entry%%$'\t'*}" manifest="$dir/${entry#*$'\t'}/.agents/harness/plugin.json"
  hooks=$(jq -r '.hooks.on_session_start[]?.command | select(test("ynm hook session-start"))' "$manifest" 2>/dev/null)
  grep -qE -- "--namespace[= ]seat/$cmd([ =;]|$)" <<<"$hooks" || { nons="$nons $cmd"; continue; }
  grep -qE -- "--namespace[= ]$shared([ =;]|$)" <<<"$hooks" || noshared="$noshared $cmd"
done
fix="set each such harness's on_session_start ynm hook to: ynm hook session-start --namespace seat/<command> --namespace $shared=$share, then ynh update; or set the seat's seat_wake to \"full\" in $dir/wheelhouse.json"
if [ -n "$nons" ]; then
  add "brief namespace" false error "seats with the brief on whose session-start hook loads no namespace of their own (ynm hook session-start --namespace seat/<command>), so they wake without their memory:$nons" "$fix"
else
  add "brief namespace" true info "every seat with the brief on loads its own namespace"
fi
if [ -n "$noshared" ]; then
  add "brief shared namespace" false warn "seats with the brief on that do not load the shared namespace $shared:$noshared" "$fix"
fi

# ynm layers its config files and replaces a top-level key whole; a committed dream block merges by key.
layers=()
for f in "${YNM_HOME:-$HOME/.ynm}/config.json" "$dir/.ynm/config.json" "$dir/.ynm/config.local.json"; do
  [ -f "$f" ] && jq -e 'type == "object"' "$f" >/dev/null 2>&1 && layers+=("$f")
done
cfg='{}'
[ "${#layers[@]}" = 0 ] || cfg=$(jq -sc 'reduce .[] as $l ({}; . + ($l | del(.dream)) + {dream: ((.dream // {}) + ($l.dream // {}))})' "${layers[@]}" 2>/dev/null) || cfg='{}'
missing=$(jq -r '
  (.context.tags // []) as $t | (.dream.brief.qualifyTags // []) as $q
  | [ (if ($t | any(.tag == "handoff" and .limit == 1)) then empty else "the latest handoff (context.tags handoff, limit 1)" end),
      (if ($t | any(.tag == "kudos" and .limit == "since-start")) then empty else "the Kudos since the last start (context.tags kudos, limit since-start)" end),
      (if ($q | index("lesson") and index("feedback")) then empty else "lessons and human feedback qualifying alone (dream.brief.qualifyTags lesson, feedback)" end) ]
  | join("; ")' <<<"$cfg")
if [ -n "$missing" ]; then
  add "brief config" false error "ynm's config does not give the brief: $missing" \
    'add "context": {"tags": [{"tag": "handoff", "limit": 1}, {"tag": "kudos", "limit": "since-start"}]} and "dream": {"brief": {"qualifyTags": ["lesson", "feedback"]}} to '"$dir/.ynm/config.json"' (git add -f, as .ynm/ is excluded)'
else
  add "brief config" true info "ynm shows the latest handoff and new Kudos, and lessons and feedback qualify alone"
fi

ynmver=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | sed -n 's|^@ynm/cli/\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*|\1|p')
if [ -z "$ynmver" ]; then
  add "brief ynm version" false warn "ynm's version could not be read, so it cannot be compared with $ynm_min" "run ynm --version; the brief needs $ynm_min or later"
elif wl_version_ge "$ynmver" "$ynm_min"; then
  add "brief ynm version" true info "$ynmver ($ynm_min or later)"
else
  add "brief ynm version" false error "ynm $ynmver is older than $ynm_min, the first that prints briefs at session start and takes a since-start limit" "brew upgrade ynm ($ynm_min or later)"
fi
echo "$checks"
