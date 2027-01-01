#!/usr/bin/env bash
# The doctor's checks of what each harness loads from ynm at session start: the desk's, every seat's in the
# roster and every trial seat's. ynm's hook with no --namespace loads every seat's notes, so each such hook is
# an error, even beside a correct one. The checks also cover the load list (the seat's own namespace and no
# other seat's), the block size, and that the Wheelhouse has a name: the desk's labels.wheelhouse, which every
# harness must carry too (the desk manifest's "name" is the desk's seat name). They read only the harness manifests,
# the roster and the Wheelhouse's .ynm config, and do not depend on the wake mode. The namespace a seat saves
# in is not checked: ynm has no setting for it before 0.8.0.
#
#   ynm-hook-checks.sh [--dir <wheelhouse repo>]
#
# Output: a JSON array of {name, ok, level, detail, fix}. Read-only.
# Exit codes: 0 the checks ran (read each "ok"), 1 bad args, 2 directory not found, 3 jq or the library is missing.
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
wname=$(label "$desk_manifest")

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

# One object for a harness: its ynm session-start invocations (profiles' too), each with the namespaces it
# names (their shares cut off) and its --memory size. A command is split at ; & | so that a chained
# invocation does not borrow another's flags. The invocation ends at anything that is not part of the word,
# so one wrapped in $( ), ( ), quotes or backticks, or followed by a redirect, is found.
# shellcheck disable=SC2016  # jq source, not shell
parse='
def calls: [.[]?.command // empty | splits("[;&|\n]+") | select(test("ynm\\s+hook\\s+session-start(?![A-Za-z0-9_-])"))
  | { ns: [scan("--namespace(?:\\s+|=)(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027`()<>]+)") | .[0]
             | gsub("^[\"\u0027]|[\"\u0027]$"; "") | sub("=[0-9]+%$"; "")],
      size: ([scan("--memory(?:\\s+|=)[\"\u0027]?([A-Za-z0-9_-]+)") | .[0]] | last) }];
(.hooks.on_session_start | calls) as $base
| ($base + [(.profiles // {})[] | .hooks.on_session_start | calls | .[]]) as $all
| ([$base[].ns[]] | unique) as $load
| { hooks: ($base | length),
    bare: ($all | any(.ns == [])),
    own: ($load | any(. == "seat/" + $cmd)),
    others: ([$all[].ns[] | select((. == "seat" or startswith("seat/")) and . != "seat/" + $cmd
               and (startswith("seat/" + $cmd + "/") | not))] | unique),
    common: ($load | any(. == "common")),
    user: ($load | any(. == "user" or startswith("user/"))),
    nosize: ($base | any(.size == null)),
    badsize: ([$all[].size | select(. != null and (IN("small", "medium", "large") | not))] | unique) }'

bare="" noown="" others="" noshared="" twice="" nosize="" badsize="" unread="" unnamed="" seen=0
while IFS=$'\t' read -r cmd harness; do
  [ -n "$cmd" ] || continue
  manifest="$dir/$harness/.agents/harness/plugin.json"
  # A seat with no manifest is "seats wired"'s to report.
  [ -f "$manifest" ] || continue
  if ! h=$(jq -c --arg cmd "$cmd" "$parse" "$manifest" 2>/dev/null) || [ -z "$h" ]; then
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
  # A hook with no namespace loads the seat's own notes too, so only the error above applies to it.
  is '.own or .bare' || noown="$noown $cmd"
  is '.others == []' || others="$others $cmd (loads $(jq -r '.others | join(", ")' <<<"$h"))"
  is '.bare or (.own | not) or (.common and .user)' || noshared="$noshared $cmd"
  is '.hooks < 2' || twice="$twice $cmd"
  if [ -z "$config_size" ] && is .nosize; then nosize="$nosize $cmd"; fi
  is '.badsize == []' || badsize="$badsize $cmd ($(jq -r '.badsize | join(", ")' <<<"$h"))"
done <<<"$harnesses"
case "$config_size" in
  "" | small | medium | large) ;;
  *) badsize="$badsize .ynm config's context.size ($config_size)" ;;
esac

if [ -z "$wname" ]; then
  add "wheelhouse name" false error "the Wheelhouse has no name: its desk's manifest, $desk_manifest, is missing, unreadable or has no labels.wheelhouse" \
    "add \"labels\": {\"wheelhouse\": \"<name>\"} to the desk's and every seat's .agents/harness/plugin.json, then ynh update"
elif [ -n "$unnamed" ]; then
  add "wheelhouse name" false error "harnesses whose labels.wheelhouse is not the desk's, $wname:$unnamed" \
    "set \"labels\": {\"wheelhouse\": \"$wname\"} in each one's .agents/harness/plugin.json, then ynh update"
else
  add "wheelhouse name" true info "$wname"
fi

line="ynm hook session-start --namespace seat/<command> --namespace common=15% --namespace user=10%"
fix="in each such harness's .agents/harness/plugin.json leave one on_session_start ynm hook, in the profiles none: $line; then ynh update"
sizefix="set \"context\": {\"size\": \"medium\"} in $dir/.ynm/config.json and commit it with git add -f .ynm/config.json (ynm excludes .ynm/ from git)"
# The add-seat skill's setup script, where this plugin has it, does both.
if [ -f "$here/../../add-seat/scripts/ynm-setup.sh" ]; then
  setup="bash $(cd "$here/../../add-seat/scripts" && pwd)/ynm-setup.sh --harness <folder> --seat <command> --dir $dir, for each such harness"
  fix="$setup; it leaves one hook ($line); then ynh update"
  sizefix="$setup; or $sizefix"
fi

[ -z "$unread" ] || add "memory hooks readable" false error "harness manifests that could not be read, so what they load is unknown:$unread" \
  "run jq . on each one's .agents/harness/plugin.json and mend it"
if [ -n "$bare" ]; then
  add "memory hook namespace" false error "harnesses with a ynm session-start hook that names no namespace, which loads every seat's notes (a correct hook beside it does not stop that):$bare" "$fix"
else
  add "memory hook namespace" true info "every ynm session-start hook in $seen harness(es) names a namespace"
fi
if [ -n "$noown$others$bare" ]; then
  detail=""
  [ -z "$bare" ] || detail="harnesses that load every seat's notes, through a hook with no namespace:$bare"
  [ -z "$noown" ] || detail="${detail:+$detail; }harnesses whose session start does not load the seat's own namespace, seat/<command>:$noown"
  [ -z "$others" ] || detail="${detail:+$detail; }harnesses that load another seat's notes:$others"
  add "memory load list" false error "$detail" "$fix"
elif [ -n "$noshared$twice" ]; then
  detail=""
  [ -z "$noshared" ] || detail="harnesses that do not load both common and the user's own notes:$noshared"
  [ -z "$twice" ] || detail="${detail:+$detail; }harnesses with more than one ynm session-start hook, which loads a block for each:$twice"
  add "memory load list" false warn "$detail" "$fix"
else
  add "memory load list" true info "no harness loads another seat's notes, and each hook that names a namespace loads its own, common and the user's"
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
