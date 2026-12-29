#!/usr/bin/env bash
# Applies merged Wheelhouse changes after a pull, worked out from the git diff.
#
# It reads `git diff --name-only <from>..<to>` (default ORIG_HEAD..HEAD, which
# is what `git pull` just moved) and maps each path to what it needs:
#
#   harnesses/<seat>/...                 ynh install harnesses/<seat>
#   AGENTS.md, .agents/harness/plugin.json   ynh install . and every seat
#   .agents/skills/roster/...            ynh install . and every seat
#   .agents/skills/<other>/...           ynh install ., and each seat whose
#                                        `../..` include picks that skill
#   scripts/...                          restarts (the Wheelhouse's own scripts, run from disk)
#   a change to what ynh's trust covers   print `ynh trust accept local/<seat>`,
#                                        unless wheelhouse.json's refresh_accept is "all"
#   anything else (docs, pinned-skills.md, .beads, ...)   nothing
#
# With no diff (nothing to compare, or --upstream) it also compares each
# seat's cached wheelhouse include with upstream (`ynh ls --check-updates`) and
# offers `ynh update` for a seat whose include floats; --update runs it. A seat whose include is
# pinned to a full commit SHA (ynh's is_pinned) is never offered it and never updated: it is
# listed under upstream.pinned as "pinned at <sha>", with bumpDue true when upstream is ahead,
# because a pin moves only by a pin bump pull request. It copies no script: a Wheelhouse keeps none of the
# plugin's scripts, and seats run them where ynh installed them.
#
# Trust: ynh's digest covers a harness's sensors, hooks and MCP servers (top level and every
# profile), workspace, launch focus (with its prompt) and delegates_to focuses, and a seat whose digest changed or was never
# accepted loses its workspace folders until the human accepts again. So after
# the installs and updates it asks ynh (`ynh trust ls --format json`) and prints
# `ynh trust accept local/<seat>` for each roster seat that is `changed` or
# `unreviewed`. A change to any of those fields in the diff is also reported
# (the only evidence a --dry-run has, since it installs nothing).
#
# Acceptance: ynh also keeps content digests (instructions, skills, agents, rules,
# commands). A seat whose content changed stays `accepted` in `state` but its
# unattended runs open at permission none. Refresh accepts such a seat itself with
# `ynh install <folder> --trust`, only when the checkout is clean and HEAD is
# origin/main, and only when nothing needs a person (see held() below). With
# wheelhouse.json "refresh_accept": "all" it accepts every change, new powers
# included, still only from a clean origin/main. The report lists each acceptance
# and each seat held, with why. It never runs `ynh trust accept`.
#
# Every run also checks that each roster seat is installed (ynh ls) and born (a
# pinned identity in seat/<command>, in ynm or Beads by wheelhouse.json's memory key), and reports any that is not with the
# exact install command. It runs the safe steps, then the doctor, then prints
# the seats to restart. --dry-run only prints. It prints one JSON object.
#
# Exit codes: 0 done, 1 bad args, 2 not a Wheelhouse (or a bad revision),
# 3 a tool is missing or a step failed (the JSON says which).
set -uo pipefail

usage() {
  cat <<'EOF2'
Usage: refresh.sh [--dir <wheelhouse repo>] [--from <rev>] [--to <rev>] [<from>..<to>]
                  [--upstream] [--update] [--doctor <check.sh>]
                  [--dry-run]

Maps the git diff <from>..<to> (default ORIG_HEAD..HEAD) to the ynh installs,
trust instructions and restarts it needs, runs the safe ones, then the doctor,
and prints a JSON report. --dry-run only prints. --upstream (implied by an
empty diff) also compares each seat's wheelhouse include with upstream;
--update then runs `ynh update` for a seat whose include floats, never for one pinned to a full SHA
(listed under upstream.pinned; a pin moves only by a pin bump pull request). It copies no script: a Wheelhouse keeps none of the plugin's scripts,
and seats run them where ynh installed them.
EOF2
}

dir="."
from=""
to=""
dry=0
upstream=0
update=0
doctor=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --from) [ $# -ge 2 ] || { usage >&2; exit 1; }; from="$2"; shift 2 ;;
    --to) [ $# -ge 2 ] || { usage >&2; exit 1; }; to="$2"; shift 2 ;;
    --doctor) [ $# -ge 2 ] || { usage >&2; exit 1; }; doctor="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --upstream) upstream=1; shift ;;
    --update) update=1; upstream=1; shift ;;
    --help | -h) usage; exit 0 ;;
    *..*) from="${1%%..*}"; to="${1#*..}"; shift ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
for t in jq git; do need "$t"; done
[ -d "$dir" ] || { echo "not a directory: $dir" >&2; exit 2; }
dir=$(cd "$dir" && pwd)
git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || { echo "not a git repository: $dir" >&2; exit 2; }
[ -f "$dir/.agents/harness/plugin.json" ] || { echo "no desk harness at $dir/.agents/harness/plugin.json: not a Wheelhouse" >&2; exit 2; }

notes="[]"
note() { notes=$(jq -c --arg n "$1" '. + [$n]' <<<"$notes"); }
failed=0

# --- the seats -------------------------------------------------------------------
roster="$dir/$WL_ROSTER_REL"
desk=$(jq -r '.name' "$dir/.agents/harness/plugin.json")
seats=""
if [ -f "$roster" ] && jq -e '.seats' "$roster" >/dev/null 2>&1; then
  desk=$(jq -r --arg d "$desk" '[.seats[] | select(.group == "desk") | .command][0] // $d' "$roster")
  seats=$(jq -r --arg d "$desk" '.seats[] | select(.command != $d) | .command' "$roster")
else
  note "no roster at $roster: seats are the folders under harnesses/"
  for p in "$dir"/harnesses/*/; do [ -d "$p" ] && seats="$seats$(basename "$p")"$'\n'; done
fi

# --- the diff ----------------------------------------------------------------------
[ -n "$to" ] || to="HEAD"
if [ -z "$from" ]; then
  git -C "$dir" rev-parse -q --verify ORIG_HEAD >/dev/null 2>&1 && from="ORIG_HEAD"
fi
files=""
range=""
if [ -n "$from" ]; then
  git -C "$dir" rev-parse -q --verify "$from^{commit}" >/dev/null 2>&1 || { echo "not a revision: $from" >&2; exit 2; }
  git -C "$dir" rev-parse -q --verify "$to^{commit}" >/dev/null 2>&1 || { echo "not a revision: $to" >&2; exit 2; }
  range="$from..$to"
  files=$(git -C "$dir" diff --name-only --no-renames "$from" "$to")
fi
[ -n "$files" ] || upstream=1

# Whether a seat's harness includes this repository's skill (../.. with no pick, or picking it).
seat_picks() {
  local f="$dir/harnesses/$1/.agents/harness/plugin.json"
  [ -f "$f" ] || return 1
  jq -e --arg s "$2" '[.includes[]? | select(.git == "../..") | (if .pick then (.pick | index($s) != null) else true end)] | any' "$f" >/dev/null 2>&1
}
# What ynh's trust digest covers in a plugin.json (ynh cmd/ynh/trust.go): workspace; sensors, hooks and
# MCP servers at the top level and in every profile (a profile's includes too: ynh appends them to the
# harness's, so what they bring is digested); the launch focus (its name, and the profile and
# prompt of that entry in focuses); and each delegates_to entry with the focus it selects. The prompt
# of a delegate's focus lives in the delegate's own harness, so only the entry shows in this diff. Nor does this diff show what an include brings in: that is
# in the included harness, so a top-level include change is left to ynh trust ls.
trust_of() {
  git -C "$dir" show "$1:$2" 2>/dev/null | jq -cS '{
    workspace, sensors, hooks, mcp_servers, launch_focus,
    launch_focus_entry: (if .launch_focus then (.focuses[.launch_focus] // null) else null end),
    profiles: ((.profiles // {}) | map_values({hooks, mcp_servers, sensors, includes} | with_entries(select(.value != null))) | with_entries(select(.value != {}))),
    delegates_to: [.delegates_to[]? | {git, ref, path, profile, focus}]}' 2>/dev/null || echo "null"
}
# A harness new in the range has no earlier digest to differ from: ynh's own listing reports it.
trust_changed() { local o; o=$(trust_of "$from" "$1"); [ "$o" != "null" ] && [ "$o" != "$(trust_of "$to" "$1")" ]; }

desk_install=0
seat_install=""
trust=""
restart_all=0
scripts_changed=""
ignored=""
removed=""
is_seat() { grep -qx -- "$1" <<< "$seats"; }
all_seats() { for s in $seats; do [ -d "$dir/harnesses/$s" ] && echo "$s"; done; }

while IFS= read -r path; do
  [ -n "$path" ] || continue
  case "$path" in
    harnesses/*/*)
      seat=${path#harnesses/}; seat=${seat%%/*}
      case "$path" in
        harnesses/"$seat"/.agents/harness/pinned-skills.md) ignored="$ignored$path"$'\n'; continue ;;
      esac
      if [ ! -d "$dir/harnesses/$seat" ]; then
        removed="$removed$seat"$'\n'; continue
      fi
      seat_install="$seat_install$seat"$'\n'
      if [ "$path" = "harnesses/$seat/.agents/harness/plugin.json" ]; then
        trust_changed "$path" && trust="$trust$seat"$'\n'
      fi ;;
    AGENTS.md | .agents/harness/plugin.json)
      desk_install=1; seat_install="$seat_install$(all_seats)"$'\n'
      if [ "$path" = ".agents/harness/plugin.json" ]; then
        trust_changed "$path" && trust="$trust$desk"$'\n'
      fi ;;
    .agents/skills/roster/*)
      desk_install=1; seat_install="$seat_install$(all_seats)"$'\n' ;;
    .agents/skills/*/*)
      desk_install=1
      sk=${path#.agents/skills/}; sk="skills/${sk%%/*}"
      for s in $(all_seats); do seat_picks "$s" "$sk" && seat_install="$seat_install$s"$'\n'; done ;;
    scripts/*)
      scripts_changed="$scripts_changed$path"$'\n'; restart_all=1 ;;
    *) ignored="$ignored$path"$'\n' ;;
  esac
done <<<"$files"

lines_json() { printf '%s' "$1" | jq -Rn '[inputs | select(length > 0)] | unique'; }
seat_install=$(printf '%s' "$seat_install" | sort -u | sed '/^$/d')
[ -z "$(printf '%s' "$removed" | sed '/^$/d')" ] || \
  for r in $(printf '%s' "$removed" | sort -u); do note "harnesses/$r is gone from the repository: ynh uninstall local/$r removes the installed seat (not run)"; done

# --- run the installs ------------------------------------------------------------------
ynh_ok=1
command -v ynh >/dev/null 2>&1 || ynh_ok=0
install_secs="${REFRESH_INSTALL_SECS:-300}"
ran="[]"
record() { ran=$(jq -c --arg c "$1" --argjson ok "$2" --arg o "$3" '. + [{command: $c, ok: $ok, output: $o}]' <<<"$ran"); }
run_step() { # run_step <display command> <args...>, from the Wheelhouse root
  local disp="$1" out; shift
  if out=$(cd "$dir" && limited "$install_secs" "$@" 2>&1); then record "$disp" true "$(printf '%s' "$out" | tail -3)"
  else record "$disp" false "$(printf '%s' "$out" | tail -3)"; failed=1; fi
}
planned="[]"
plan() { planned=$(jq -c --arg c "$1" '. + [$c]' <<<"$planned"); }
[ "$desk_install" = 1 ] && plan "ynh install ."
for s in $seat_install; do plan "ynh install harnesses/$s"; done

if [ "$(jq length <<<"$planned")" -gt 0 ] && [ "$dry" = 0 ]; then
  if [ "$ynh_ok" = 0 ]; then
    note "ynh is not on PATH: nothing was installed"; failed=1
  else
    [ "$desk_install" = 1 ] && run_step "ynh install ." ynh install .
    for s in $seat_install; do run_step "ynh install harnesses/$s" ynh install "harnesses/$s"; done
  fi
fi

# --- upstream: the cached wheelhouse include against the plugin's upstream -----------
updates="[]"
pinned="[]"
if [ "$upstream" = 1 ]; then
  if [ "$ynh_ok" = 0 ]; then
    note "ynh is not on PATH: upstream not checked"
  elif listing=$(limited "$WL_YNH_SECS" ynh ls --check-updates --format json 2>/dev/null) && jq -e '.harnesses' >/dev/null 2>&1 <<<"$listing"; then
    updates=$(jq -c --arg d "$desk" --arg seats "$desk $(printf '%s' "$seats" | tr '\n' ' ')" '
      [ .harnesses[] | select(.id | startswith("local/")) | select(.name as $n | ($seats | split(" ") | index($n)) != null)
        | . as $h | .includes[]? | select((.path // "") | endswith("plugins/wheelhouse"))
        | select((.is_pinned | not) and (.ref_available // "") != "" and .ref_installed != .ref_available)
        | {seat: $h.name, installed: .ref_installed, available: .ref_available, command: ("ynh update " + $h.id)} ]' <<<"$listing")
    pinned=$(jq -c --arg seats "$desk $(printf '%s' "$seats" | tr '\n' ' ')" '
      [ .harnesses[] | select(.id | startswith("local/")) | select(.name as $n | ($seats | split(" ") | index($n)) != null)
        | . as $h | .includes[]? | select((.path // "") | endswith("plugins/wheelhouse"))
        | select(.is_pinned)
        | {seat: $h.name, pinnedAt: .ref_installed, available: (.ref_available // ""),
           bumpDue: ((.ref_available // "") != "" and .ref_installed != .ref_available)} ]' <<<"$listing")
    if [ "$update" = 1 ] && [ "$dry" = 0 ]; then
      while IFS= read -r c; do [ -n "$c" ] && run_step "$c" $c; done < <(jq -r '.[].command' <<<"$updates")
      # An updated seat runs the plugin's new scripts only when its session restarts.
      seat_install="$seat_install"$'\n'"$(jq -r '.[].seat' <<<"$updates")"
    fi
  else
    note "ynh ls --check-updates gave no listing: upstream not checked"
  fi
fi

# --- installed and born -------------------------------------------------------------------
# Where identities live is wheelhouse.json's "memory" key, read through the work-graph skill's memory.sh, beside this skill.
memsh=""
[ -f "$here/../../work-graph/scripts/memory.sh" ] && memsh="$here/../../work-graph/scripts/memory.sh"
backend=ynm
if [ -n "$memsh" ]; then
  if ! backend=$(bash "$memsh" backend --dir "$dir" 2>/dev/null); then
    note "memory.sh could not name the memory backend (see wheelhouse.json): seats' births not checked"
    backend=""
  fi
elif [ -f "$dir/wheelhouse.json" ] && [ "$(jq -r '.memory // "ynm"' "$dir/wheelhouse.json" 2>/dev/null)" != ynm ]; then
  note "wheelhouse.json chooses a memory backend but memory.sh was not found: seats' births not checked"
  backend=""
fi
installed_json="null"
if [ "$ynh_ok" = 1 ] && l=$(limited "$WL_YNH_SECS" ynh ls --format json 2>/dev/null) && jq -e '.harnesses' >/dev/null 2>&1 <<<"$l"; then
  installed_json=$(jq -c '[.harnesses[].name]' <<<"$l")
fi
missing="[]"
for s in $desk $seats; do
  [ -n "$s" ] || continue
  if [ "$s" = "$desk" ]; then cmd="ynh install ."; else cmd="ynh install harnesses/$s"; fi
  birth=$(wl_born_by "$roster" "$s"); birth=${birth:-the human}
  inst="null"
  [ "$installed_json" != "null" ] && inst=$(jq -c --arg s "$s" 'index($s) != null' <<<"$installed_json")
  born="null"
  case "$backend" in
    beads) command -v bd >/dev/null 2>&1 && case "$(wl_identity_pinned beads "$dir" "$s" "$memsh")" in yes) born=true ;; no) born=false ;; esac ;;
    ynm) command -v ynm >/dev/null 2>&1 && case "$(wl_identity_pinned ynm "$dir" "$s")" in yes) born=true ;; no) born=false ;; esac ;;
  esac
  if [ "$inst" = "false" ] || [ "$born" = "false" ]; then
    missing=$(jq -c --arg s "$s" --argjson i "$inst" --argjson b "$born" --arg c "$cmd" --arg by "$birth" \
      '. + [{seat: $s, installed: $i, born: $b, install: (if $i == false then $c else null end),
             reminder: (if $b == false then ("birth is " + $by + "'"'"'s: start the seat for its birth (the birth skill)") else null end)}]' <<<"$missing")
  fi
done

# --- trust: what ynh says is not accepted ---------------------------------------------------
# Read after the installs and updates, so it sees what they changed. A dry run installs nothing,
# so it can only say what the diff suggests.
listing_ok=0
if [ "$ynh_ok" = 1 ]; then
  tl_rc=0
  tl=$(limited "$WL_TRUST_SECS" ynh trust ls --format json 2>/dev/null) || tl_rc=$?
  if [ "$tl_rc" = 0 ] && jq -e 'type == "array"' >/dev/null 2>&1 <<<"$tl"; then
    listing_ok=1
    for s in $desk $seats; do
      [ -n "$s" ] || continue
      st=$(jq -r --arg id "local/$s" '[.[] | select(.harness == $id) | .state][0] // empty' <<<"$tl")
      case "$st" in
        changed | unreviewed) trust="$trust$s"$'\n' ;;
        unavailable)
          why=$(jq -r --arg id "local/$s" '[.[] | select(.harness == $id) | (.problems // [])[]] | join("; ")' <<<"$tl")
          note "local/$s is unavailable to ynh trust: what it runs could not be read in full${why:+ ($why)}. It gets none of its workspace folders, and ynh trust accept does not fix it: ynh update local/$s fetches the missing include, and for an include pinned to a full SHA it fetches that commit and does not move the pin (then run refresh again)" ;;
      esac
    done
    [ "$dry" = 1 ] && [ "$(jq length <<<"$planned")" -gt 0 ] && note "dry run: trust was read before the installs, so a seat they would change is not listed"
  else
    if [ "$tl_rc" = 142 ]; then
      note "ynh trust ls gave no listing within ${WL_TRUST_SECS}s (raise WL_TRUST_SECS if it is slow): trust was not checked, so a changed seat may be missing from trust"
    elif [ "$tl_rc" != 0 ]; then
      note "ynh trust ls failed (exit $tl_rc): trust was not checked, so a changed seat may be missing from trust"
    else
      note "ynh trust ls printed a listing that is not a JSON array (raising WL_TRUST_SECS will not help): trust was not checked, so a changed seat may be missing from trust"
    fi
    failed=1
  fi
fi

# --- acceptance ----------------------------------------------------------------------------
# Which seats refresh accepts itself. The human's override is wheelhouse.json's refresh_accept: "all".
mode=content
[ "$(wl_conf refresh_accept "$dir" 2>/dev/null | jq -r . 2>/dev/null)" = all ] && mode=all
accepted="[]"
held="[]"

# Why this checkout may not be accepted from, empty when it may: only what is on origin/main.
checkout_why() {
  local main head out
  main=$(git -C "$dir" rev-parse -q --verify "refs/remotes/origin/main^{commit}" 2>/dev/null) || { echo "there is no origin/main to compare the checkout with"; return; }
  head=$(git -C "$dir" rev-parse HEAD 2>/dev/null)
  [ "$head" = "$main" ] || { echo "the checkout's HEAD is not origin/main"; return; }
  out=$(git -C "$dir" status --porcelain --untracked-files=all 2>/dev/null) || { echo "git status failed"; return; }
  [ -z "$out" ] || { echo "the checkout has uncommitted or untracked changes"; return; }
  # A git-ignored file among what a harness carries is installed too, and is not on main.
  out=$(git -C "$dir" status --porcelain --ignored --untracked-files=all -- .agents harnesses AGENTS.md instructions.md skills agents rules commands 2>/dev/null |
    grep '^!!' | grep -v '\.DS_Store$')
  [ -z "$out" ] || echo "git ignores files among the harnesses' own (${out#'!! '}), which are not on origin/main"
}

seat_dir() { if [ "$1" = "$desk" ]; then echo "$dir"; else echo "$dir/harnesses/$1"; fi; }
manifest_of() { echo "$(seat_dir "$1")/.agents/harness/plugin.json"; }
real() { (cd "$1" 2>/dev/null && pwd -P); }

# The path with every symlink followed; empty when it leads nowhere.
resolved() {
  local p="$1" t d n=0
  while [ -L "$p" ]; do
    n=$((n + 1)); [ "$n" -le 40 ] || return 1
    t=$(readlink "$p") || return 1
    case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
  done
  if [ -d "$p" ]; then real "$p"; else d=$(real "$(dirname "$p")") && echo "$d/${p##*/}"; fi
}

inside() { case "$1" in "$2" | "$2"/*) return 0 ;; esac; return 1; }

# Whether git ignores anything at or under $2 (a path in the checkout $1), so it is not on origin/main.
ignored_in() {
  [ "$2" != "$1" ] || return 1 # the whole checkout: checkout_why looks at what its harness carries
  local out
  out=$(git -C "$1" status --porcelain --ignored --untracked-files=all -- "$2" 2>/dev/null | grep '^!!' | grep -v '\.DS_Store$')
  [ -n "$out" ]
}

# Why what a seat is made of is not all from the checkout or a fixed commit, empty when it is. It reads
# the seat's manifest and that of every folder it includes, at every depth and in every profile, and
# follows the symlinks among their files: ynh reads all of these from disk.
includes_why() {
  local root queue seen d m trees tree link t list g l ref path at base target
  root=$(real "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)")
  queue=$(real "$(seat_dir "$1")")
  seen=""
  while [ -n "$queue" ]; do
    d=${queue%%$'\n'*}; queue=${queue#"$d"}; queue=${queue#$'\n'}
    grep -qxF -- "$d" <<<"$seen" && continue
    seen="$seen$d"$'\n'
    # At the checkout's root only what a harness carries: the rest holds no part of it.
    if [ "$d" = "$root" ]; then trees=$(printf "$root/%s\n" .agents skills agents rules commands instructions.md AGENTS.md); else trees="$d"; fi
    while IFS= read -r tree; do
      [ -e "$tree" ] || [ -L "$tree" ] || continue
      while IFS= read -r link; do
        [ -n "$link" ] || continue
        t=$(resolved "$link")
        { [ -n "$t" ] && inside "$t" "$root"; } || { echo "a symlink leads outside the checkout: $link"; return; }
        ! ignored_in "$root" "$t" || { echo "a symlink leads to what git ignores: $link"; return; }
        [ ! -d "$t" ] || queue="$queue${queue:+$'\n'}$t"
      done < <(find "$tree" -type l 2>/dev/null)
    done <<<"$trees"
    m="$d/.agents/harness/plugin.json"
    [ -f "$m" ] || continue
    list=$(jq -r '[(.includes // [])[], ((.profiles // {})[] | (.includes // [])[])][]
      | [.git, .local, .ref, .path] | map(. // "") | join("\u001f")' "$m" 2>/dev/null) || { echo "a manifest could not be read: $m"; return; }
    while IFS=$'\037' read -r g l ref path; do
      [ -n "$g$l$ref$path" ] || continue
      if [ -n "$ref" ] && ! [[ "$ref" =~ ^[0-9a-fA-F]{40}$ ]]; then
        echo "an include is not pinned to a full commit SHA: ${g:-$l} at $ref"; return
      fi
      case "$g" in
        "") [ -n "$l" ] || { echo "an include names no source"; return; }
          at="$l"; case "$l" in /*) base="$l" ;; *) base="$d/$l" ;; esac ;;
        .*) [ -n "$ref" ] || [[ "$g" =~ ^[.][./]*$ ]] || { echo "an include is not pinned to a full commit SHA: $g"; return; }
          at="$g"; base="$d/$g" ;;
        *) [ -n "$ref" ] || { echo "an include is not pinned to a full commit SHA: $g"; return; }
          continue ;;
      esac
      at="$at${path:+ (path $path)}"
      target=$(resolved "$base${path:+/$path}")
      { [ -n "$target" ] && [ -d "$target" ]; } || { echo "an include resolves to no folder: $at"; return; }
      inside "$target" "$root" || { echo "an include resolves outside the checkout: $at"; return; }
      ! ignored_in "$root" "$target" || { echo "an include is of a folder git ignores: $at"; return; }
      queue="$queue${queue:+$'\n'}$target"
    done <<<"$list"
  done
}

# Whether the seat's composition, with no profile or any of its own, holds a slash command. ynh's
# content digest is one per source, so it cannot say whether a command is what changed.
commands_why() {
  local d p out
  d=$(seat_dir "$1")
  command -v ynd >/dev/null 2>&1 || { echo "ynd is not on PATH, so slash commands could not be ruled out"; return; }
  while IFS= read -r p; do
    out=$(limited "$WL_YNH_SECS" ynd compose "$d" --format json ${p:+--profile "$p"} 2>/dev/null) &&
      jq -e '.artifacts' >/dev/null 2>&1 <<<"$out" || { echo "ynd compose failed, so slash commands could not be ruled out"; return; }
    [ "$(jq '.artifacts.commands // [] | length' <<<"$out")" = 0 ] || { echo "it carries slash commands, and content digests cannot say whether one changed"; return; }
  done < <(echo; jq -r '.profiles // {} | keys[]' "$(manifest_of "$1")" 2>/dev/null)
}

# Why a person must look at this seat, empty when refresh may accept it. $2 is ynh's state, $3 its
# trust listing entry.
held() {
  local s="$1" st="$2" entry="$3" src why new
  src=$(jq -r '.source // empty' <<<"$entry")
  if [ -z "$src" ] || [ "$(real "$src")" != "$(real "$(seat_dir "$s")")" ]; then
    echo "it is not installed from this checkout (${src:-no source})"; return
  fi
  [ "$mode" = all ] && return
  case "$st" in
    changed) echo "what it runs or may reach changed (commands, hooks, sensors, MCP servers, workspace or settings)"; return ;;
    unreviewed) echo "it was never accepted"; return ;;
  esac
  if [ "$dry" = 1 ] && grep -qx -- "$s" <<<"$trust"; then
    echo "the diff changes what it runs or may reach"; return
  fi
  # A source is new when no accepted one has its name; the picked paths after the name are not part of it.
  new=$(jq -r 'def n: sub(" \\(.*\\)$"; "");
    ([.content.sources[]? | select(.state == "accepted" or (.accepted_digest // "") != "") | .source | n]) as $old
    | [.content.sources[]? | select(.state == "changed" and (.digest // "") != "" and (.accepted_digest // "") == "")
       | .source | n | select(. as $x | $old | index($x) | not)] | join("; ")' <<<"$entry")
  [ -z "$new" ] || { echo "new include source: $new"; return; }
  if jq -e '[.content.sources[]? | select(.state == "changed" and (.source | startswith("delegate ")))] | length > 0' >/dev/null <<<"$entry"; then
    echo "a native delegate's content changed"; return
  fi
  [ -f "$(manifest_of "$s")" ] || { echo "its manifest could not be read"; return; }
  why=$(includes_why "$s")
  [ -z "$why" ] || { echo "$why"; return; }
  commands_why "$s"
}

# Accepting a harness with delegates_to also accepts its whole a2a delegate tree, whatever state each is
# in, so such a seat waits while any seat of the Wheelhouse needs a person.
delegates_why() {
  local m t g p
  m=$(manifest_of "$1")
  [ "$mode" != all ] && jq -e '(.delegates_to // []) | length > 0' "$m" >/dev/null 2>&1 || return 0
  while IFS=$'\037' read -r g p; do
    t=${p#harnesses/}
    if ! [[ "$g" =~ ^[.][./]*$ && "$p" =~ ^harnesses/[^/]+$ ]] || ! grep -qx -- "$t" <<<"$desk"$'\n'"$seats" ||
      [ "$(real "$(seat_dir "$1")/$g/$p")" != "$(real "$(seat_dir "$t")")" ]; then
      echo "it delegates outside this Wheelhouse's seats, which accepting it would accept too"; return
    fi
    jq -e --arg id "local/$t" 'any(.[]; .harness == $id)' >/dev/null <<<"$tl" || { echo "it delegates to $t, which is not installed"; return; }
  done < <(jq -r '.delegates_to[] | [.git, .path] | map(. // "") | join("\u001f")' "$m")
  [ -z "$blocking" ] || echo "it delegates, and accepting it would accept its delegates too, while these need a person: $blocking"
}

if [ "$listing_ok" = 1 ]; then
  gate=""
  gate_read=0
  candidates=""
  blocking=""
  for s in $desk $seats; do
    [ -n "$s" ] || continue
    entry=$(jq -c --arg id "local/$s" '[.[] | select(.harness == $id)][0] // {}' <<<"$tl")
    st=$(jq -r '.state // empty' <<<"$entry")
    cst=$(jq -r '.content.state // empty' <<<"$entry")
    case "$st:$cst" in
      changed:* | unreviewed:*) ;;
      accepted:changed) ;;
      accepted:unreadable) note "local/$s: ynh could not read its content, so it was neither compared nor accepted (ynh trust show local/$s says why)"; continue ;;
      unavailable:*) blocking="$blocking $s"; continue ;;
      *) continue ;;
    esac
    [ "$gate_read" = 1 ] || { gate=$(checkout_why); gate_read=1; }
    why="$gate"
    [ -n "$why" ] || why=$(held "$s" "$st" "$entry")
    [ -z "$why" ] || blocking="$blocking $s"
    [ "$st" = accepted ] && st="content changed"
    candidates="$candidates$(jq -c --arg s "$s" --arg st "$st" --arg w "$why" \
      '{seat: $s, state: $st, changed: [.content.sources[]? | select(.state == "changed") | .source], why: $w}' <<<"$entry")"$'\n'
  done
  blocking="${blocking# }"
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    s=$(jq -r .seat <<<"$c")
    why=$(jq -r .why <<<"$c")
    [ -n "$why" ] || why=$(delegates_why "$s")
    if [ -z "$why" ]; then
      target="harnesses/$s"; [ "$s" = "$desk" ] && target="."
      cmd="ynh install $target --trust"
      ok=null
      if [ "$dry" = 0 ]; then
        run_step "$cmd" ynh install "$target" --trust
        ok=$(jq '.[-1].ok' <<<"$ran")
      fi
      accepted=$(jq -c --argjson c "$c" --arg cmd "$cmd" --argjson ok "$ok" '. + [($c | del(.why)) + {command: $cmd, ok: $ok}]' <<<"$accepted")
      if [ "$ok" = false ]; then
        trust="$trust$s"$'\n'
      else
        trust=$(grep -vx -- "$s" <<<"$trust")$'\n'
      fi
    else
      held=$(jq -c --argjson c "$c" --arg w "$why" '. + [$c + {why: $w}]' <<<"$held")
      trust="$trust$s"$'\n'
    fi
  done <<<"$candidates"
fi

# --- the doctor ---------------------------------------------------------------------------
doctor_json="null"
if [ -z "$doctor" ]; then
  [ -f "$here/../../doctor/scripts/check.sh" ] && doctor="$here/../../doctor/scripts/check.sh"
fi
if [ "$dry" = 1 ]; then
  [ -n "$doctor" ] && doctor_json='"skipped: dry run"'
elif [ -n "$doctor" ] && [ -f "$doctor" ]; then
  if out=$(bash "$doctor" --dir "$dir" 2>/dev/null) && jq -e '.checks' >/dev/null 2>&1 <<<"$out"; then
    doctor_json=$(jq -c '{ok, failing: [.checks[] | select(.ok == false) | {name, level, detail, fix}]}' <<<"$out")
  else
    doctor_json='"the doctor gave no report"'; note "the doctor gave no report: run it by hand"
  fi
else
  note "the doctor was not found: run the doctor skill by hand"
fi

# --- restarts and the report ----------------------------------------------------------------
if [ "$restart_all" = 1 ]; then restart=$(printf '%s\n%s\n' "$desk" "$(all_seats)")
else
  restart=""
  [ "$desk_install" = 1 ] && restart="$desk"$'\n'
  restart="$restart$seat_install"
fi
trust_cmds=$(printf '%s' "$trust" | sort -u | sed '/^$/d' | while IFS= read -r s; do echo "ynh trust accept local/$s"; done)

jq -n --arg range "$range" --argjson dry "$([ "$dry" = 1 ] && echo true || echo false)" \
  --argjson install "$planned" --argjson ran "$ran" --argjson failed "$([ "$failed" = 1 ] && echo true || echo false)" \
  --argjson trust "$(lines_json "$trust_cmds")" --argjson restart "$(lines_json "$restart")" \
  --argjson scripts "$(lines_json "$scripts_changed")" --argjson ignored "$(lines_json "$ignored")" \
  --argjson updates "$updates" --argjson pinned "$pinned" \
  --arg mode "$mode" --argjson accepted "$accepted" --argjson held "$held" \
  --argjson missing "$missing" --argjson doctor "$doctor_json" --argjson notes "$notes" \
  '{range: (if $range == "" then null else $range end), dryRun: $dry, failed: $failed,
    install: $install, ran: $ran,
    acceptance: {mode: $mode, accepted: $accepted, held: $held},
    trust: $trust, restart: $restart, scriptsChanged: $scripts, ignored: $ignored,
    upstream: {updates: $updates, pinned: $pinned},
    seatsNotReady: $missing, doctor: $doctor, notes: $notes}'
[ "$failed" = 0 ] || exit 3
