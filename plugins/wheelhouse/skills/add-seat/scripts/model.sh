#!/usr/bin/env bash
# Resolves the model a seat starts with, from the roster. Read-only.
#
# A roster seat names a tier ("model": "fast", "balanced" or "deep") and may override it per
# vendor ("models": {"claude": "haiku"}). A seat with no tier takes its group's default from the
# roster's models.groups. The roster holds the tier word only: ynh resolves a tier word to the
# vendor's model (the vendor adapter's row, the harness's model_tiers, the user's config). A per-vendor
# override is a direct model value and is passed as it is.
#
# Usage: model.sh --seat <command> [--dir <wheelhouse repo>] [--vendor <vendor>] [--format value|flag|json]
#   value (default)  what to pass as the model: the seat's tier word (balanced), or its per-vendor
#                    override (haiku); ynh resolves a tier word
#   flag             the launcher flag, such as --model=balanced
#   json             {seat, vendor, tier, model, resolved}: resolved is the model ynh info --format json
#                    gives the seat's harness (null when ynh, or the harness, cannot say)
# Exit codes: 0 resolved, 1 bad args, 2 no roster, 3 jq missing, 4 the seat is unknown or has
# no model for the vendor.
set -uo pipefail

usage() {
  echo "Usage: model.sh --seat <command> [--dir <wheelhouse repo>] [--vendor <vendor>] [--format value|flag|json]"
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
dir="."
seat=""
vendor="claude"
format="value"
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --seat) [ $# -ge 2 ] || { usage >&2; exit 1; }; seat="$2"; shift 2 ;;
    --vendor) [ $# -ge 2 ] || { usage >&2; exit 1; }; vendor="$2"; shift 2 ;;
    --format) [ $# -ge 2 ] || { usage >&2; exit 1; }; format="$2"; shift 2 ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done
[ -n "$seat" ] || { usage >&2; exit 1; }
case "$format" in value | flag | json) ;; *) usage >&2; exit 1 ;; esac
need jq
roster="$dir/$WL_ROSTER_REL"
[ -f "$roster" ] || { echo "no roster at $roster" >&2; exit 2; }

out=$(jq -c --arg seat "$seat" --arg vendor "$vendor" "$WL_JQ_MODELS"'wl_model($vendor) | select(.seat == $seat)' "$roster" 2>/dev/null)
model=$(jq -r '.model // empty' <<<"$out" 2>/dev/null)
if [ -z "$out" ] || [ -z "$model" ]; then
  echo "no model for seat '$seat' on vendor '$vendor': give the seat a model tier, or its group a default in the roster's models.groups" >&2
  exit 4
fi
case "$format" in
  value) echo "$model" ;;
  flag) echo "--model=$model" ;;
  json)
    # The resolved model is ynh's: the harness's default_model, carried with its tier when it was a tier word.
    resolved=null
    harness=$(jq -r '.harness // empty' <<<"$out")
    if [ -n "$harness" ] && command -v ynh >/dev/null 2>&1; then
      info=$(limited "${WL_YNH_SECS:-20}" ynh info "$dir/$harness" --format json 2>/dev/null) || info=""
      resolved=$(jq -c '.harness | {model: (.default_model // null), tier: (.default_model_tier // null)}' <<<"$info" 2>/dev/null) || resolved=null
      [ -n "$resolved" ] || resolved=null
    fi
    jq -c --argjson r "$resolved" '. + {resolved: $r}' <<<"$out" ;;
esac
