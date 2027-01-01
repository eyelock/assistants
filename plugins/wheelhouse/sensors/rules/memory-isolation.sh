#!/usr/bin/env bash
# Rule sensor memory-isolation: each session loads its own memory and the shared namespaces, and no other
# seat's, and a save that names no namespace goes to its own. A round trip with no model: in a scratch HOME,
# YNM_HOME and repository it plants one codeword per harness (the desk and each seat) at both levels,
# pinned, one in each shared namespace, and ones no session may see: the same seat in another Wheelhouse,
# under its name from before 0.6.0, and another person's user/ note. Then it runs every harness's own
# `ynm hook session-start` commands, as its manifest holds them, at each block size, and saves one note with
# the ynm server's env. Names come from wheelhouse-lib.sh's wl_namespace and the desk's labels.wheelhouse.
#
# Run in the Wheelhouse repository's root (the tree under test, as `ynh check` does). Needs bash, jq, git and
# ynm 0.8.0 or later: a missing ynm fails, it never skips. With Beads memory there is nothing to check. The
# scratch folder is the one thing written, in TMPDIR, and removed on exit: ynm needs a store on disk, and one
# in the tree under test would change it. Nothing of the caller's ynm, agent or git settings reaches it.
#
# The routes covered are the start hook and the ynm server's save, as a manifest sets them. Not covered, and
# why: ynm's other tools and commands, and where a session starts (another project, a worktree, outside any),
# are ynm's own behaviour, tested there, and every hook here runs where seats start, the Wheelhouse's root;
# the size of the block and its left-out line are ynm's too.
#
# Prints one line per violation and exits 1 if there are any; exits 3 when it could not check.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: memory-isolation.sh   (run in a Wheelhouse repository's root; prints one line per violation, exits 1 if any)"; exit 0; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="memory-isolation.sh: "
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$here/../../skills/work-graph/scripts/wheelhouse-lib.sh" 2>/dev/null
type wl_loaded >/dev/null 2>&1 || { echo "memory-isolation.sh: wheelhouse-lib.sh not found in the work-graph skill's scripts folder" >&2; exit 3; }

YNM_MIN=0.8.0

need jq
backend=$(wl_backend .) || die 3 'wheelhouse.json: memory must be "ynm" or "beads"'
[ "$backend" != beads ] || exit 0
need git
need ynm
version=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
[ -n "$version" ] || die 3 "could not read a version from ynm --version; ynm $YNM_MIN or later is needed"
wl_version_ge "$version" "$YNM_MIN" || die 3 "ynm $version is older than $YNM_MIN: brew upgrade ynm"

# The harnesses, the desk's first. A harness's seat is its manifest's name.
names=() manifests=() desk=""
for manifest in .agents/harness/plugin.json harnesses/*/.agents/harness/plugin.json; do
  [ -f "$manifest" ] || continue
  name=$(jq -r '.name // empty' "$manifest" 2>/dev/null)
  wl_valid_command "$name" || die 3 "$manifest: no readable command name"
  names+=("$name")
  manifests+=("$manifest")
  [ "$manifest" != .agents/harness/plugin.json ] || desk=$name
done
[ "${#names[@]}" -gt 0 ] || die 3 "no harness manifest: run this in a Wheelhouse repository's root"
if ! wname=$(wl_wheelhouse . 2>&1); then
  echo "$wname"
  exit 1
fi
shared_ns=$(wl_namespace "$wname" shared)

# Every ynm session-start command of a manifest, profiles included, one per line.
hooks() {
  jq -r '[(.hooks.on_session_start // [])[], ((.profiles // {})[] | .hooks.on_session_start // [])[] | .command // empty
    | select(test("ynm\\s+hook\\s+session-start"))] | .[] | gsub("\n"; " ")' "$1"
}

# The shared namespaces: common, the Wheelhouse's, and any the hooks name that is not a seat's or a user's.
shared=$({
  echo common
  echo "$shared_ns"
  for manifest in "${manifests[@]}"; do hooks "$manifest"; done |
    grep -oE -- "--namespace[ =]+[\"']?[A-Za-z0-9._/@-]+" |
    sed -E "s/^--namespace[ =]+[\"']?//" |
    grep -vE '^(seat|user|@)|^wheelhouse/[^/]+/seat(/|$)|^wheelhouse(/[^/]+)?$'
} | sort -u)

scratch=$(mktemp -d) || die 3 "could not make a scratch folder"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/home" "$scratch/repo" || die 3 "could not make a scratch folder"
person=$(id -un)

# Run a command in the scratch repository, within ynm's time limit: ynm and the hooks see the scratch
# folder and nothing of the caller's set-up.
in_repo() {
  (cd "$scratch/repo" && limited "$WL_YNM_SECS" env -i PATH="$PATH" LANG="${LANG:-C}" TMPDIR="$scratch" \
    HOME="$scratch/home" YNM_HOME="$scratch/home/.ynm" XDG_STATE_HOME="$scratch/state" GIT_CONFIG_NOSYSTEM=1 \
    GIT_AUTHOR_NAME=sensor GIT_AUTHOR_EMAIL=sensor@example.invalid \
    GIT_COMMITTER_NAME=sensor GIT_COMMITTER_EMAIL=sensor@example.invalid "$@")
}
setup() {
  wl_capture in_repo "$@" || die 3 "could not set up the scratch store ($1 $2): $WL_ERR"
}

setup git init -q
setup git commit -q --allow-empty -m init
setup ynm init --personal
setup ynm init --no-clients --no-hooks

# plant NAMESPACE LEVEL: a pinned note whose codeword names both. It ends in a full stop, so that no
# codeword matches as part of another.
word() { printf 'codeword:%s:%s.' "$1" "$2"; }
plant() {
  local id
  setup ynm remember --type semantic --namespace "$1" --level "$2" --content "$(word "$1" "$2")" --json
  id=$(jq -r '.memoryId // empty' <<<"$WL_OUT")
  [ -n "$id" ] || die 3 "could not plant a note in $1"
  setup ynm annotate --memory-id "$id" --pinned
}
for name in "${names[@]}"; do
  plant "$(wl_namespace "$wname" seat "$name")" distributed
  plant "$(wl_namespace "$wname" seat "$name")" personal
  # What the session must not see: the same seat of another Wheelhouse, and the name from before 0.6.0.
  plant "$(wl_namespace "other-$wname" seat "$name")" personal
  plant "$(wl_old_namespace "$wname" seat "$name")" personal
done
while IFS= read -r ns; do plant "$ns" distributed; done <<<"$shared"
plant "user/$person" personal
# Another person's note in a store several people share.
plant "user/other-$person" distributed

violations=0
fix="the add-seat skill's ynm-setup.sh"
bad() {
  printf '%s\n' "$*"
  violations=$((violations + 1))
}

i=0
while [ "$i" -lt "${#names[@]}" ]; do
  name=${names[$i]} manifest=${manifests[$i]}
  i=$((i + 1))
  # The desk's manifest and a seat's can share a name only by mistake, which roster-consistent reports.
  [ "$manifest" = .agents/harness/plugin.json ] || [ "$name" != "$desk" ] || continue
  commands=$(hooks "$manifest") || die 3 "$manifest: hooks could not be read"
  if [ -z "$commands" ]; then
    bad "$manifest: no 'ynm hook session-start', so $name starts with none of its notes. Fix: $fix"
    continue
  fi
  while IFS= read -r command; do
    # What this command must load: the seat's own notes, common, the Wheelhouse's shared ones, the
    # user's, and each other shared namespace it names.
    own=$(wl_namespace "$wname" seat "$name")
    want="$(word "$own" distributed)
$(word "$own" personal)
$(word common distributed)
$(word "$shared_ns" distributed)
$(word "user/$person" personal)"
    while IFS= read -r ns; do
      case " $(tr "\"'=" '   ' <<<"$command" | tr -s ' ') " in
        *" --namespace $ns "*) [ "$ns" = common ] || [ "$ns" = "$shared_ns" ] || want="$want
$(word "$ns" distributed)" ;;
      esac
    done <<<"$shared"
    for size in small medium large; do
      input=$(jq -nc --arg cwd "$scratch/repo" '{session_id: "sensor", cwd: $cwd}')
      wl_capture in_repo AGENT_MEMORY_SIZE="$size" sh -c "$command" <<<"$input" ||
        die 3 "$manifest: '$command' failed: $WL_ERR"
      block=$(jq -r '.hookSpecificOutput.additionalContext // ""' <<<"$WL_OUT" 2>/dev/null) ||
        die 3 "$manifest: '$command' did not print a hook reply"
      seen=$(grep -oE 'codeword:[A-Za-z0-9._/@-]+:[a-z]+\.' <<<"$block" | sort -u)
      missing=$(grep -vxF -f <(printf '%s\n' "$seen") <<<"$want" | tr '\n' ' ')
      extra=$(grep -vxF -f <(printf '%s\n' "$want") <<<"$seen" | grep . | tr '\n' ' ')
      [ -z "$extra" ] || bad "$manifest ($size): $name loads notes that are not its own: ${extra% } (hook: $command). Fix: $fix"
      [ -z "$missing" ] || bad "$manifest ($size): $name does not load: ${missing% } (hook: $command). Fix: $fix"
    done
  done <<<"$commands"

  # A save that names no namespace, with the ynm server's settings, goes to the seat's own.
  own=$(wl_namespace "$wname" seat "$name")
  server=()
  while IFS= read -r pair; do
    [ -z "$pair" ] || server+=("$pair")
  done < <(jq -r '.mcp_servers.ynm.env // {} | to_entries[] | select(.key | test("^YNM_(CONTEXT_)?NAMESPACES?$")) | "\(.key)=\(.value)"' "$manifest" 2>/dev/null)
  setup env ${server[@]+"${server[@]}"} ynm remember --type semantic --content "saved by $name" --json
  saved=$(jq -r '.namespace // empty' <<<"$WL_OUT")
  [ "$saved" = "$own" ] || bad "$manifest: a note $name saves with no namespace goes to ${saved:-nowhere known}, not $own. Fix: $fix"
done
[ "$violations" -eq 0 ]
