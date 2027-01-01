#!/usr/bin/env bash
# The doctor's checks of what each harness loads from ynm at session start and where it saves: the
# desk's, every seat's in the roster and every trial seat's. Every memory name is built by wl_namespace from
# the Wheelhouse's name, the desk's labels.wheelhouse, which every harness must carry too (the desk
# manifest's "name" is the desk's seat name). ynm's hook with no --namespace loads every seat's notes, so
# each such hook is an error, even beside a correct one. The checks cover the load list (the seat's own
# namespace, no other seat's, the shared ones and the user's own as @me), the save and load settings on the
# ynm server and hook lines and that they name the same list as the hook flags, the block size, and notes still under the names used before 0.6.0. The first
# read only the harness manifests, the roster and the Wheelhouse's .ynm config; the last asks ynm, and
# changes nothing.
#
#   ynm-hook-checks.sh [--dir <wheelhouse repo>]
#
# Output: a JSON array of {name, ok, level, detail, fix}. Read-only.
# Exit codes: 0 the checks ran (read each "ok"), 1 bad args, 2 directory not found, 3 jq, the library or ynm-hook-checks.jq is missing.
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
[ -f "$here/ynm-hook-checks.jq" ] || { echo "no ynm-hook-checks.jq beside $0: reinstall the seat (ynh update)" >&2; exit 3; }
[ -d "$dir" ] || { echo "not a directory: $dir" >&2; exit 2; }
dir=$(cd "$dir" && pwd)

checks="[]"
add() {
  checks=$(jq -c --arg n "$1" --argjson ok "$2" --arg l "$3" --arg d "$4" --arg f "${5:-}" \
    '. + [{name: $n, ok: $ok, level: $l, detail: $d, fix: (if $f == "" then null else $f end)}]' <<<"$checks")
}

desk_manifest="$dir/.agents/harness/plugin.json"
desk=$(jq -r '.name // empty' "$desk_manifest" 2>/dev/null)
label() { jq -r '(.labels.wheelhouse)? // empty | strings' "$1" 2>/dev/null; }
wname=$(wl_wheelhouse "$dir" 2>/dev/null) || wname=""

# The Wheelhouse's own block size. A size in the user's ~/.ynm does not count: it stays on that machine.
# ynm replaces a top-level key whole, so config.local.json's "context" wins over config.json's.
config_size=""
for f in "$dir/.ynm/config.json" "$dir/.ynm/config.local.json"; do
  [ -f "$f" ] && jq -e 'has("context")' "$f" >/dev/null 2>&1 && config_size=$(jq -r '.context.size // empty' "$f" 2>/dev/null)
done

# Every harness as "<command>\t<folder>": the desk, the roster's seats, and the harnesses of seats on trial.
roster="$dir/$WL_ROSTER_REL"
harnesses=$({
  if [ -f "$roster" ]; then
    jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null
  fi
  for h in "$dir"/harnesses/*/AGENTS.md; do
    [ -f "$h" ] || continue
    cmd=$(basename "$(dirname "$h")")
    printf '%s\t%s\n' "$cmd" "harnesses/$cmd"
  done
} | awk -F'\t' '!seen[$1]++')
if ! grep -q $'\t\\.$' <<<"$harnesses"; then
  harnesses="${desk:-desk}"$'\t.'"${harnesses:+$'\n'$harnesses}"
fi


bare="" noown="" others="" oldnames="" people="" noshared="" unsaved="" twice="" differs="" nosize="" badsize="" unread="" unnamed="" seen=0
while IFS=$'\t' read -r cmd harness; do
  [ -n "$cmd" ] || continue
  manifest="$dir/$harness/.agents/harness/plugin.json"
  # A seat with no manifest is "seats wired"'s to report.
  [ -f "$manifest" ] || continue
  if ! h=$(jq -c --arg cmd "$cmd" --arg w "$wname" --arg own "$(wl_namespace "$wname" seat "$cmd")" \
    --arg shared "$(wl_namespace "$wname" shared)" --arg roadmap "$(wl_namespace "$wname" roadmap)" \
    --arg humans "$(wl_namespace "$wname" human "")" \
    -f "$here/ynm-hook-checks.jq" "$manifest" 2>/dev/null) || [ -z "$h" ]; then
    unread="$unread $cmd"
    continue
  fi
  seen=$((seen + 1))
  if [ -n "$wname" ]; then
    l=$(label "$manifest")
    [ "$l" = "$wname" ] || unnamed="$unnamed $cmd (${l:-no label})"
  fi
  is() { jq -e "$1" >/dev/null <<<"$h"; }
  is .bare && bare="$bare $cmd"
  # With no name there is no right namespace to compare with: "wheelhouse name" says what to do first.
  if [ -n "$wname" ]; then
    list() { jq -r "$1 | join(\", \")" <<<"$h"; }
    # A hook with no namespace loads the seat's own notes too, so only the error above applies to it.
    is '.own or .bare' || noown="$noown $cmd"
    is '.others == []' || others="$others $cmd (loads $(list .others))"
    is '.oldnames == []' || oldnames="$oldnames $cmd ($(list .oldnames))"
    is '.people == []' || people="$people $cmd ($(list .people))"
    is '.bare or (.own | not) or (.common and .shared and .me)' || noshared="$noshared $cmd"
    is '.unsaved == [] and .inherited == []' ||
      unsaved="$unsaved $cmd ($(list '.unsaved + [.inherited[] | "env_passthrough lists " + .]'))"
  fi
  is '.hooks < 2' || twice="$twice $cmd"
  is '.differs == []' || differs="$differs $cmd ($(jq -r '.differs | join(", ")' <<<"$h"))"
  if [ -z "$config_size" ] && is .nosize; then nosize="$nosize $cmd"; fi
  is '.badsize == []' || badsize="$badsize $cmd ($(jq -r '.badsize | join(", ")' <<<"$h"))"
done <<<"$harnesses"
case "$config_size" in
  "" | small | medium | large) ;;
  *) badsize="$badsize .ynm config's context.size ($config_size)" ;;
esac

if [ -z "$wname" ]; then
  add "wheelhouse name" false error "the Wheelhouse has no name: its desk's manifest, $desk_manifest, is missing, unreadable or has no labels.wheelhouse of lowercase letters, digits, . _ -" \
    "add \"labels\": {\"wheelhouse\": \"<name>\"} to the desk's and every seat's .agents/harness/plugin.json, then ynh update"
elif [ -n "$unnamed" ]; then
  add "wheelhouse name" false error "harnesses whose labels.wheelhouse is not the desk's, $wname:$unnamed" \
    "set \"labels\": {\"wheelhouse\": \"$wname\"} in each one's .agents/harness/plugin.json, then ynh update"
else
  add "wheelhouse name" true info "$wname"
fi

own=$(wl_namespace "${wname:-<name>}" seat '<command>')
shared=$(wl_namespace "${wname:-<name>}" shared)
line="ynm hook session-start --namespace $own --namespace common=15% --namespace $shared=10% --namespace @me=10%"
fix="in each such harness's .agents/harness/plugin.json leave one on_session_start ynm hook, in the profiles none: $line; set YNM_NAMESPACE=$own and YNM_CONTEXT_NAMESPACES on that line and in mcp_servers.ynm.env; then ynh update"
sizefix="set \"context\": {\"size\": \"medium\"} in $dir/.ynm/config.json and commit it with git add -f .ynm/config.json (ynm excludes .ynm/ from git)"
# The add-seat skill's setup script, where this plugin has it, does both.
if [ -f "$here/../../add-seat/scripts/ynm-setup.sh" ]; then
  setup="bash $(cd "$here/../../add-seat/scripts" && pwd)/ynm-setup.sh --harness <folder> --seat <command> --dir $dir, for each such harness"
  fix="$setup; it leaves one hook ($line) and the save and load settings (ynm 0.8.1 or later); then ynh update"
  sizefix="$setup; or $sizefix"
fi

[ -z "$unread" ] || add "memory hooks readable" false error "harness manifests that could not be read, so what they load is unknown:$unread" \
  "run jq . on each one's .agents/harness/plugin.json and mend it"
if [ -n "$bare" ]; then
  add "memory hook namespace" false error "harnesses with a ynm session-start hook that names no namespace, which loads every seat's notes (a correct hook beside it does not stop that):$bare" "$fix"
else
  add "memory hook namespace" true info "every ynm session-start hook in $seen harness(es) names a namespace"
fi
if [ -n "$noown$others$oldnames$bare" ]; then
  detail=""
  [ -z "$bare" ] || detail="harnesses that load every seat's notes, through a hook with no namespace:$bare"
  [ -z "$noown" ] || detail="${detail:+$detail; }harnesses whose session start does not load the seat's own namespace, $own:$noown"
  [ -z "$others" ] || detail="${detail:+$detail; }harnesses that load or save another seat's notes:$others"
  [ -z "$oldnames" ] || detail="${detail:+$detail; }harnesses still naming a namespace from before 0.6.0:$oldnames"
  add "memory load list" false error "$detail" "$fix"
elif [ -n "$noshared$people$twice" ]; then
  detail=""
  [ -z "$noshared" ] || detail="harnesses that do not load common, $shared and the user's own notes (@me):$noshared"
  [ -z "$people" ] || detail="${detail:+$detail; }harnesses that name user namespaces rather than @me, which can load another person's notes:$people"
  [ -z "$twice" ] || detail="${detail:+$detail; }harnesses with more than one ynm session-start hook, which loads a block for each:$twice"
  add "memory load list" false warn "$detail" "$fix"
else
  add "memory load list" true info "no harness loads another seat's notes, and each hook that names a namespace loads its own, common, the shared ones and the user's"
fi
if [ -n "$unsaved" ]; then
  add "memory save namespace" false error "harnesses whose ynm server or hook lines do not set the seat's own namespace to save in and a list to load, so a save or a load with none named goes elsewhere:$unsaved" "$fix"
elif [ -n "$wname" ]; then
  add "memory save namespace" true info "every harness saves in its own namespace"
fi
if [ -n "$differs" ]; then
  add "memory flags and settings" false error "harnesses whose ynm hook --namespace flags and YNM_CONTEXT_NAMESPACES name different lists, so the start block and a recall load different notes; where each differing setting is:$differs" "$fix"
else
  add "memory flags and settings" true info "no harness's hook flags and YNM_CONTEXT_NAMESPACES differ"
fi

# Notes under the names from before 0.6.0, which no seat loads any more. Only ynm memory has them.
memsh="$here/../../work-graph/scripts/memory.sh"
if [ -n "$wname" ] && [ -f "$memsh" ] && [ "$(bash "$memsh" backend --dir "$dir" 2>/dev/null)" = ynm ]; then
  if ! unmoved=$(bash "$memsh" unmoved --dir "$dir" 2>&1); then
    add "memory old names" false warn "could not check for notes under the names used before 0.6.0: $(head -c 200 <<<"$unmoved")" \
      "brew upgrade ynm (0.8.1 or later), then run the work-graph skill's memory.sh unmoved --dir $dir"
  elif [ "$unmoved" = '[]' ]; then
    add "memory old names" true info "no notes are under the names used before 0.6.0"
  else
    add "memory old names" false error "notes that no seat loads at session start, under the names used before 0.6.0: $(jq -r '[.[] | "\(.from) (\(.project) shared, \(.personal) personal)"] | join(", ")' <<<"$unmoved")" \
      "with the seats stopped and the memory stores backed up, in $dir: $(jq -r '[.[] | "ynm move \(.from) \(.to) --merge --yes"] | join("; ")' <<<"$unmoved"). Without --yes each is a dry run. The personal store holds every Wheelhouse's notes: check no other one has a seat of the same name"
  fi
fi
if [ -n "$nosize$badsize" ]; then
  detail=""
  [ -z "$nosize" ] || detail="no block size is set (context.size in the Wheelhouse's .ynm/config.json, or --memory on the hook), so ynm takes its largest, for:$nosize"
  [ -z "$badsize" ] || detail="${detail:+$detail; }sizes ynm does not know (small, medium or large):$badsize"
  add "memory size" false error "$detail" "$sizefix"
else
  add "memory size" true info "${config_size:-set on each hook}"
fi

printf '%s\n' "$checks"
