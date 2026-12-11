#!/usr/bin/env bash
# Checks that a Wheelhouse repository is set up right: ynm installed, healthy,
# with a distributed mount here and registered with ynh; Beads installed, with
# a work graph here and none of its own agent setup; every seat started by its
# own name; exactly one default human, and every open bead assigned to a seat
# or a human in the roster. Read-only: it changes
# nothing, and prints each fix for the caller to run.
#
# Output: JSON on stdout, {"ok": bool, "dir": path, "checks": [{name, ok,
# level, detail, fix}]}. ok is false when any check has level "error".
# Exit codes: 0 the checks ran (read "ok" for the result), 1 bad args,
# 2 directory not found, 3 a tool this script needs (jq) is missing.
set -uo pipefail

usage() {
  cat <<'EOF'
Usage: check.sh [--dir <wheelhouse repo>]

Checks the Wheelhouse repository at --dir (default: the current directory)
and prints a JSON report. Changes nothing.
EOF
}

dir="."
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || { usage >&2; exit 1; }; dir="$2"; shift 2 ;;
    --help | -h) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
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
# add <name> <ok:true|false> <level:info|warn|error> <detail> [fix]
add() {
  checks=$(jq -c --arg n "$1" --argjson ok "$2" --arg l "$3" --arg d "$4" --arg f "${5:-}" \
    '. + [{name: $n, ok: $ok, level: $l, detail: $d, fix: (if $f == "" then null else $f end)}]' <<<"$checks")
}

# --- memory ------------------------------------------------------------------
# ynm or Beads, by wheelhouse.json's "memory" key.
mc="$here/memory-checks.sh"
work_graph_scripts="$here/../../work-graph/scripts"
if ! backend=$(bash "$mc" backend --dir "$dir"); then
  add "memory backend" false error "$backend" "set wheelhouse.json's \"memory\" to \"ynm\" or \"beads\""
  backend=""
fi

# wheelhouse.json's other keys: shared_checkouts, protected_branches, sanctioned_force, budgets and guards
# are read by the plugin's guards and sensors, so a bad or unknown key is an error with the fix on its line.
if [ -f "$dir/wheelhouse.json" ]; then
  if problems=$(wl_conf_problems "$dir"); then
    add "wheelhouse.json keys" true info "every key is known and well formed"
  else
    add "wheelhouse.json keys" false error "$(tr '\n' ';' <<<"$problems" | sed 's/;$//; s/;/; /g')" \
      "$(sed -n 's/.*Fix: //p' <<<"$problems" | head -1), in $dir/wheelhouse.json"
  fi
fi

# The plugin's scripts run where ynh installed them, so a Wheelhouse keeps no copy. The ones every seat
# runs are memory.sh (the wake, the inbox and the skills read and write memory through it) and inbox.sh; the
# library every script sources is the one this script already loaded. A seat without the work-graph skill has none, so these are errors.
for f in memory.sh inbox.sh; do
  if [ -f "$work_graph_scripts/$f" ]; then
    add "plugin script $f" true info "$(cd "$work_graph_scripts" && pwd)/$f"
  else
    add "plugin script $f" false error "no $f beside the doctor's skill, so the seat that runs this check has no work-graph skill and its wake, inbox and memory stop (exit 3)" \
      "add \"skills/work-graph\" to the seat's include of the wheelhouse plugin (pick), then ynh update"
  fi
done

# A copy of a plugin script left in the Wheelhouse's scripts/ is a fork: the plugin's fixes never reach it, and no seat
# runs it unless something still names it. Seats run the plugin's scripts; a Wheelhouse keeps only its own.
copies=""
for f in "$here"/../../*/scripts/*.sh "$here"/../../*/scripts/*.jq; do
  [ -f "$f" ] || continue
  b=$(basename "$f")
  [ -f "$dir/scripts/$b" ] && copies="$copies scripts/$b"
done
if [ -n "$copies" ]; then
  add "plugin script copies" false warn "the Wheelhouse keeps copies of the plugin's scripts, which the plugin's fixes never reach:$copies" \
    "delete them, and point hooks and docs at the installed scripts (the work-graph skill's \"Where the scripts are\"); a script of the Wheelhouse's own with one of these names has to be renamed"
else
  add "plugin script copies" true info "scripts/ holds none of the plugin's scripts"
fi

# --- ynm ---------------------------------------------------------------------
if [ "$backend" != ynm ]; then
  [ -z "$backend" ] || add "memory backend" true info "$backend: ynm is not checked"
elif ! command -v ynm >/dev/null 2>&1; then
  add "ynm installed" false error "ynm is not on PATH" "brew install eyelock/tap/ynm"
else
  add "ynm installed" true info "$(command -v ynm)"
  report=$(cd "$dir" && limited "$WL_YNM_SECS" ynm doctor --json 2>/dev/null)
  if ! jq -e '.checks | type == "array"' >/dev/null 2>&1 <<<"$report"; then
    add "ynm doctor" false error "ynm doctor --json gave no report" "run ynm doctor in $dir and read its output"
  else
    # Every error ynm itself reports, such as a store it cannot read.
    if ! jq -e '[.checks[] | select(.ok == false and .level == "error")] | length > 0' >/dev/null <<<"$report"; then
      add "ynm stores readable" true info "ynm doctor reports no errors"
    fi
    while IFS= read -r c; do
      add "ynm: $(jq -r .name <<<"$c")" false error "$(jq -r .detail <<<"$c")" \
        "see ynm doctor; don't repair or purge a store without the human's say-so"
    done < <(jq -c '.checks[] | select(.ok == false and .level == "error")' <<<"$report")

    # An initialised repository shows as "mount project (git-notes)"; one that
    # isn't shows as "project initialised", failing.
    project=$(jq -c '[.checks[] | select(.name == "mount project (git-notes)" or .name == "project initialised")][0] // empty' <<<"$report")
    if [ -n "$project" ] && [ "$(jq -r .ok <<<"$project")" = "true" ]; then
      add "ynm distributed mount" true info "$(jq -r '.detail | .[0:200]' <<<"$project")"
      projectmount=1
    else
      add "ynm distributed mount" false error \
        "the Wheelhouse repository has no distributed ynm mount, so seats cannot share memory" "ynm init"
    fi

    # bd init points core.hooksPath at .beads/hooks, so ynm init finds Beads'
    # pre-push hook and leaves it alone: pushes then don't share memory.
    hook=$(jq -c '[.checks[] | select(.name == "pre-push hook")][0] // empty' <<<"$report")
    if [ -n "$hook" ] && [ "$(jq -r .ok <<<"$hook")" = "true" ]; then
      add "ynm syncs on push" true info "$(jq -r .detail <<<"$hook")"
    elif [ -n "$hook" ]; then
      level=warn
      grep -q . < <(git -C "$dir" remote) && level=error
      add "ynm syncs on push" false "$level" \
        "the pre-push hook doesn't run ynm sync, so git push won't share the Wheelhouse's memory (an error once the repository has a remote)" \
        "append to the pre-push hook in $(git -C "$dir" rev-parse --path-format=absolute --git-path hooks 2>/dev/null), after any END BEADS INTEGRATION line: [ -n \"\$YNM_SYNC_IN_PROGRESS\" ] || { command -v ynm >/dev/null 2>&1 && ynm sync --quiet || true; }"
    fi

    ynh=$(jq -c '[.checks[] | select(.name == "client ynh")][0] // empty' <<<"$report")
    if [ -z "$ynh" ]; then
      add "ynm registered with ynh" false error "ynm doctor does not report a ynh client; is ynh installed?" \
        "brew install eyelock/tap/ynh, then ynm client install ynh"
    elif jq -e '.detail | test("not registered")' >/dev/null <<<"$ynh"; then
      add "ynm registered with ynh" false error \
        "ynm is not registered with ynh, so seat harnesses don't get ynm's tools or hooks" "ynm client install ynh"
    else
      add "ynm registered with ynh" true info "$(jq -r .detail <<<"$ynh")"
    fi
  fi
fi

# --- Beads -------------------------------------------------------------------
if ! command -v bd >/dev/null 2>&1; then
  add "beads installed" false error "bd is not on PATH" "brew install beads"
else
  bdversion=$(limited "$WL_BD_SECS" bd version 2>/dev/null | head -1)
  bdnumber=$(sed -nE 's/^[^0-9]*([0-9]+(\.[0-9]+)*).*/\1/p' <<<"$bdversion")
  if [ -z "$bdnumber" ]; then
    add "beads installed" true info "$bdversion"
    add "beads version" false warn "could not read a version from \`bd version\` (\"$bdversion\"), so the minimum $WL_BD_MIN is unchecked" \
      "run bd version, and upgrade to $WL_BD_MIN or later if it is older: brew upgrade beads"
  elif wl_version_ge "$bdnumber" "$WL_BD_MIN"; then
    add "beads installed" true info "$bdversion"
    add "beads version" true info "$bdnumber is at least $WL_BD_MIN"
  else
    add "beads installed" true info "$bdversion"
    add "beads version" false error "bd $bdnumber is older than $WL_BD_MIN, the oldest the plugin's scripts work with: claims and session holds rely on bd update --if-assignee and --if-status (exit 13 on a stale guard), which older bd lacks" \
      "brew upgrade beads (needs $WL_BD_MIN or later)"
  fi
  if [ ! -d "$dir/.beads" ]; then
    add "work graph" false error "no .beads/ in the Wheelhouse repository" \
      "bd init --skip-agents --non-interactive --role maintainer --prefix <wheelhouse name> (it commits what it creates, so start from a clean tree)"
  elif ! (cd "$dir" && limited "$WL_BD_SECS" bd ready --json >/dev/null 2>&1); then
    add "work graph" false error ".beads/ exists but bd cannot read it" "cd $dir && bd ready, and read the error"
  else
    add "work graph" true info "$(cd "$dir" && limited "$WL_BD_SECS" bd list --all --json 2>/dev/null | bd_data | jq 'length') beads"
  fi
fi

# Beads' own agent setup tells agents to keep memory in bd remember, which
# splits memory away from ynm. A Wheelhouse uses none of it.
found=""
for f in AGENTS.md CLAUDE.md; do
  grep -q "BEGIN BEADS" "$dir/$f" 2>/dev/null && found="$found $f"
done
for f in .agents/skills/beads .cursor/rules/beads.mdc; do
  [ -e "$dir/$f" ] && found="$found $f"
done
for f in .claude/settings.json .codex/hooks.json .cursor/hooks.json; do
  grep -qE "bd (prime|codex-hook|cursor-hook)" "$dir/$f" 2>/dev/null && found="$found $f"
done
if [ -n "$found" ]; then
  add "no Beads agent setup" false error "Beads' own agent setup is present:$found" \
    "remove the BEGIN BEADS ... END BEADS blocks and the beads skill, rule and bd prime hooks; seats get Beads through the wheelhouse plugin"
else
  add "no Beads agent setup" true info "none found"
fi
[ "$backend" != beads ] || checks=$(jq -c --argjson m "$(bash "$mc" beads --dir "$dir")" '. + $m' <<<"$checks")

# --- seats -------------------------------------------------------------------
# Every seat in the roster but the desk has a harness of its own whose wake hook
# names it, and none passes BEADS_ACTOR through (a seat names itself).
roster="$dir/$WL_ROSTER_REL"
if [ -f "$roster" ]; then
  unwired=""
  while IFS=$'\t' read -r cmd harness; do
    [ "$harness" = "." ] && continue
    manifest="$dir/$harness/.agents/harness/plugin.json"
    if [ ! -f "$manifest" ] || ! jq -e --arg s "--seat $cmd " '[.hooks.on_session_start[]?.command | contains($s)] | any' "$manifest" >/dev/null 2>&1 \
      || jq -e '(.env_passthrough // []) | index("BEADS_ACTOR")' "$manifest" >/dev/null 2>&1; then
      unwired="$unwired $cmd"
    fi
  done < <(jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
  if [ -n "$unwired" ]; then
    add "seats wired" false warn "seats without a harness of their own that wakes them by name:$unwired" \
      "give each its own harnesses/<command>/ whose on_session_start hook runs the installed wake.sh with --seat <command> (the wake skill's "The hook command"), with no BEADS_ACTOR in env_passthrough (the add-seat skill)"
  else
    add "seats wired" true info "$(jq '.seats | length' "$roster") seat(s), each with its own harness"
  fi

  # Every seat, the desk too, pushes what it wrote when its session ends.
  unpushed=""
  while IFS=$'\t' read -r cmd harness; do
    manifest="$dir/$harness/.agents/harness/plugin.json"
    if ! jq -e --arg s "--seat $cmd " '[.hooks.on_session_end[]?.command | contains($s) and contains("--end")] | any' "$manifest" >/dev/null 2>&1; then
      unpushed="$unpushed $cmd"
    fi
  done < <(jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
  if [ -n "$unpushed" ]; then
    add "seats push at end" false warn "seats whose session end leaves their writes on this machine until the next push or wake:$unpushed" \
      "add to each harness's hooks an on_session_end command that runs the installed wake.sh with --seat <command> --end, and \"timeout\": 30 (the wake skill's \"The hook command\"; needs ynh 0.14.0 or later), then ynh update"
  else
    add "seats push at end" true info "every seat's session-end hook pushes memory and work"
  fi

  # Every seat wakes by itself: its launch focus (ynh 0.15.0) opens a session
  # started by its name alone, so it never waits bare for the human to type.
  # And the folders it asks for (workspace) exist, or ynh refuses them.
  bare=""
  missing=""
  while IFS=$'\t' read -r cmd harness; do
    manifest="$dir/$harness/.agents/harness/plugin.json"
    if ! jq -e '.launch_focus as $f | $f != null and (.focuses // {} | has($f))' "$manifest" >/dev/null 2>&1; then
      bare="$bare $cmd"
    fi
    while IFS= read -r want; do
      [ -n "$want" ] || continue
      case "$want" in
        /*) path="$want" ;;
        \~/*) path="$HOME/${want#\~/}" ;;
        *) path="$dir/$harness/$want" ;;
      esac
      [ -d "$path" ] || missing="$missing $cmd:$want"
    done < <(jq -r '.workspace[]? // empty' "$manifest" 2>/dev/null)
  done < <(jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
  if [ -n "$bare" ]; then
    add "seats wake by themselves" false warn "seats that wait bare for the human when started by their name:$bare" \
      "give each a wake focus and \"launch_focus\": \"wake\" (the add-seat skill; needs ynh 0.15.0 or later), then ynh update"
  else
    add "seats wake by themselves" true info "every seat's launch focus starts its session"
  fi
  # Every harness, the desk's too, carries wheelhouse:<this Wheelhouse's name> in its
  # labels, an object {"wheelhouse": "<name>"} (ynh 0.17.0 or later), so ynr query runs --label wheelhouse:<name> picks out this
  # Wheelhouse's records when several share a spool. The name is the desk's.
  wname=$(jq -r '.name // empty' "$dir/.agents/harness/plugin.json" 2>/dev/null)
  if [ -n "$wname" ]; then
    nolabel=""
    wronglabel=""
    while IFS=$'\t' read -r cmd harness; do
      manifest="$dir/$harness/.agents/harness/plugin.json"
      # missing, wrong and right are three separate states, so a harness is reported once
      state=$(jq -r --arg n "$wname" 'if ((.labels | type == "object") and (.labels.wheelhouse != null)) then (if .labels.wheelhouse == $n then "ok" else "wrong" end) else "missing" end' "$manifest" 2>/dev/null)
      case "$state" in
        ok) ;;
        wrong) wronglabel="$wronglabel $cmd" ;;
        *) nolabel="$nolabel $cmd" ;;
      esac
    done < <({ printf 'desk\t.\n'; jq -r '.seats[] | select(.harness != ".") | [.command, .harness] | @tsv' "$roster" 2>/dev/null; })
    if [ -n "$nolabel" ] || [ -n "$wronglabel" ]; then
      detail=""
      [ -n "$nolabel" ] && detail="harnesses without the label wheelhouse:$wname:$nolabel"
      [ -n "$wronglabel" ] && detail="${detail:+$detail; }harnesses carrying another Wheelhouse's label:$wronglabel"
      add "seats labelled" false warn "$detail" \
        "add \"labels\": {\"wheelhouse\": \"$wname\"} to each harness's .agents/harness/plugin.json, replacing any other wheelhouse value (the add-seat skill; needs ynh 0.17.0 or later), then ynh update. ynr query runs --label wheelhouse:$wname then picks out this Wheelhouse's records"
    else
      add "seats labelled" true info "the desk and every seat carry wheelhouse:$wname; ynr query runs --label wheelhouse:$wname picks out this Wheelhouse's records"
    fi
  fi
  # Every wheelhouse script sources scripts/wheelhouse-lib.sh, which ships in the work-graph
  # skill, the one place ynh delivers it to a seat. Only the include of the wheelhouse plugin
  # (path ending plugins/wheelhouse) counts: with no pick it is the whole plugin, as the desk
  # has, and work-graph comes with it; with a pick it must name skills/work-graph or the seat's
  # scripts exit 3. Another plugin included whole proves nothing. A harness with no wheelhouse
  # include has no wheelhouse scripts to run, so it is left alone.
  nolib=""
  while IFS=$'\t' read -r cmd harness; do
    manifest="$dir/$harness/.agents/harness/plugin.json"
    [ -f "$manifest" ] || continue
    if jq -e '[(.includes // [])[] | select((.path // "") | test("(^|/)plugins/wheelhouse/?$"))] as $w
        | ($w | length) > 0 and ($w | any(.pick == null or ((.pick | type) == "array" and any(.pick[]; . == "skills/work-graph" or . == "work-graph"))) | not)' "$manifest" >/dev/null 2>&1; then
      nolib="$nolib $cmd"
    fi
  done < <({ printf 'desk\t.\n'; jq -r '.seats[] | select(.harness != ".") | [.command, .harness] | @tsv' "$roster" 2>/dev/null; })
  if [ -n "$nolib" ]; then
    add "seats pick work-graph" false warn "harnesses whose wheelhouse include picks skills but not skills/work-graph, so their wheelhouse scripts exit 3 for want of wheelhouse-lib.sh:$nolib" \
      "add \"skills/work-graph\" to the pick of each (the add-seat skill), then ynh update"
  else
    add "seats pick work-graph" true info "every harness that includes the wheelhouse plugin gets skills/work-graph, which carries the shared wheelhouse-lib.sh"
  fi
  if [ -n "$missing" ]; then
    add "workspace folders" false warn "seats ask for folders that don't exist, which ynh refuses:$missing" \
      "check where each repository is checked out (the constitution's What it reaches), and fix the seat's workspace paths, which are relative to its own folder"
  else
    add "workspace folders" true info "every folder a seat asks for exists; granting them is the human's (ynh trust accept, or workspace_roots)"
  fi
  # Every seat starts on a model: its own tier, or its group's default, that maps to a model
  # (the same resolution as the add-seat skill's model.sh, for the claude vendor).
  nomodel=$(jq -r "$WL_JQ_MODELS"'[wl_model("claude") | select(.model == null) | .seat] | join(" ")' "$roster" 2>/dev/null)
  if [ -n "$nomodel" ]; then
    add "seat models" false warn "seats with no model, so they start on whatever the launcher defaults to: $nomodel" \
      "give each seat a \"model\" tier (fast, balanced or deep) in the roster, or its group a default in \"models\": {\"groups\": {...}} (the add-seat skill)"
  else
    add "seat models" true info "every seat has a model"
  fi
  # Specialist workers hand their overflow to a general-purpose worker.
  specialists=$(jq -r '[.seats[] | select(.group == "workers" and ((.specialities // []) | length) > 0) | .command] | join(" ")' "$roster" 2>/dev/null)
  general=$(jq '[.seats[] | select(.group == "workers" and ((.specialities // []) | length) == 0)] | length' "$roster" 2>/dev/null)
  if [ -n "$specialists" ]; then
    if [ "${general:-0}" -eq 0 ]; then
      add "general worker" false warn "specialist workers ($specialists) but no general-purpose worker to take their overflow, or beads no specialist covers" \
        "seat a worker with no specialities (the add-seat skill)"
    else
      add "general worker" true info "$general general-purpose worker(s) beside the specialists"
    fi
  fi

  # Born: an identity pinned in the seat's namespace. ynm is read only with the project mount.
  if { [ "$backend" = ynm ] && [ "${projectmount:-0}" = 1 ]; } || [ "$backend" = beads ]; then
    unborn=""
    unread=""
    while read -r cmd; do
      by=$(wl_born_by "$roster" "$cmd")
      if ! born=$(bash "$mc" born --dir "$dir" --seat "$cmd"); then
        unread="$unread $cmd"
      elif [ "$born" = no ]; then
        unborn="$unborn $cmd (birth: $by)"
      fi
    done < <(jq -r '.seats[].command' "$roster" 2>/dev/null)
    if [ -n "$unread" ]; then
      add "seats born" false warn "memory couldn't recall the identities of:$unread, so birth is unknown" \
        "run the work-graph skill's memory.sh recall --seat <command> --kind identity, and see ynm doctor"
    elif [ -n "$unborn" ]; then
      add "seats born" false warn "seats with no pinned identity in their own namespace, so not yet born:$unborn" \
        "start each for its birth (the birth skill); a seat writes who it is itself"
    else
      add "seats born" true info "every seat has a pinned identity in its own namespace: $(jq -r '[.seats[].command] | join(" ")' "$roster")"
    fi
  fi
fi

# --- bare-session guard ------------------------------------------------------
# A plain vendor session in the repository, not started through ynh, is told it is not a seat:
# a session-start hook per vendor the Wheelhouse's harnesses run on (scripts/bare-guard.sh, from
# the create-wheelhouse skill). Claude Code, Codex and Cursor have a project-level session-start
# hook whose output reaches the model; any other vendor is named as unguarded, never faked.
desk_manifest="$dir/.agents/harness/plugin.json"
if [ -f "$desk_manifest" ]; then
  vendors=$({
    jq -r '.default_vendor // "claude"' "$desk_manifest" 2>/dev/null
    while IFS= read -r h; do
      jq -r '.default_vendor // "claude"' "$dir/$h/.agents/harness/plugin.json" 2>/dev/null
    done < <(jq -r '.seats[]?.harness' "$roster" 2>/dev/null)
  } | sort -u | tr '\n' ' ')
  unguarded=""
  noguard=""
  for v in $vendors; do
    case "$v" in
      claude) hookfile=".claude/settings.json" ;;
      codex) hookfile=".codex/hooks.json" ;;
      cursor) hookfile=".cursor/hooks.json" ;;
      *) unguarded="$unguarded $v"; continue ;;
    esac
    if [ ! -f "$dir/scripts/bare-guard.sh" ] || ! grep -Eq "bare-guard\.sh[^ ]* --vendor $v" "$dir/$hookfile" 2>/dev/null; then
      noguard="$noguard $v"
    fi
  done
  if [ -n "$noguard" ]; then
    add "bare-session guard" false warn "a plain session in this repository is not told it is not a seat, on:$noguard (no scripts/bare-guard.sh, or no session-start hook running it)" \
      "copy the create-wheelhouse skill's scripts/bare-guard.sh into scripts/, then run its scripts/add-bare-guard-hook.sh --dir <repo> --vendor <v> for each vendor named (step 3.8), which appends to an existing hook file and keeps the rest; the human reads the diff of the hook files before committing"
  else
    add "bare-session guard" true info "a plain session is told it is not a seat, on:${vendors:- none}${unguarded:+; no project-level session-start hook can guard$unguarded}"
  fi
fi

# --- humans ------------------------------------------------------------------
# The roster's humans, beside its seats: exactly one, the default human, the
# name for work that needs a human but no particular one. Any other human is per
# session and never in the roster. Every bead still open is assigned to a seat,
# to the default human, or to a human command with a human/<command> namespace
# in ynm (or an inbox bead, which inbox.sh labels), so none waits on someone
# whose inbox nobody can show.
if [ -f "$roster" ]; then
  defaults=$(wl_default_humans "$roster" 2>/dev/null || echo 0)
  if [ "${defaults:-0}" -eq 1 ]; then
    add "default human" true info "$(jq -r '[.humans[] | select(.default == true)][0] | "\(.name) (\(.command))"' "$roster"), and no other human in the roster"
  elif [ "${defaults:-0}" -eq 0 ]; then
    add "default human" false warn "the roster has no default human, so work that needs a human has nowhere to go and the desk's wake shows no inbox" \
      "add to the roster's humans one entry with \"default\": true: {\"name\": \"<Name>\", \"command\": \"<name>\", \"pronouns\": \"they/them\", \"default\": true}, named with the human (create-wheelhouse, question 5)"
  else
    add "default human" false error "the roster has $defaults default humans ($(jq -r '[.humans[] | select(.default == true) | .command] | join(", ")' "$roster")); the inbox needs exactly one" \
      "ask the human which is the default, and remove \"default\": true from the others"
  fi

  if command -v bd >/dev/null 2>&1 && [ -d "$dir/.beads" ]; then
    # A seat on trial is not in the roster until the trial ends; its harness, on its branch,
    # is what makes it known meanwhile.
    trials=$(for h in "$dir"/harnesses/*/AGENTS.md; do [ -f "$h" ] && basename "$(dirname "$h")"; done | jq -R . | jq -sc .)
    strays=$( (cd "$dir" && limited "$WL_BD_SECS" bd list --limit 0 --json 2>/dev/null) | bd_data | jq -r --argjson t "${trials:-[]}" --slurpfile r "$roster" '
      ([$r[0].seats[]?.command] + [($r[0].humans // [])[]?.command] + $t) as $known
      | map(select(.status != "closed" and (.assignee // "") != "" and ((.assignee) as $a | $known | index($a) | not)
          and ((.labels // []) | index("inbox") | not)))
      | .[] | "\(.id) \(.assignee)"' 2>/dev/null)
    # Outside the roster, a human is one with human/<command> memory.
    stray=""
    while read -r sid sassignee; do
      [ -n "$sid" ] || continue
      if wl_valid_command "$sassignee" && [ "$(bash "$mc" human --dir "$dir" --name "$sassignee")" = yes ]; then
        continue
      fi
      stray="${stray:+$stray }$sid ($sassignee)"
    done <<<"$strays"
    if [ -n "$stray" ]; then
      add "assignees known" false warn "open beads assigned to someone who is neither a seat, nor the default human, nor a human with a human/<command> namespace in ynm, so no seat takes them and no inbox shows them: $stray" \
        "reassign each to a seat, or to a human (the default human unless you know who); a person who should have them names themselves at the desk (\"it's me, <name>\"), which shows their inbox for that session"
    else
      add "assignees known" true info "every open bead is unassigned, or assigned to a seat, the default human, or a human with a ynm namespace"
    fi
  fi
fi

# --- the record --------------------------------------------------------------
# The record half: what the patrol's record sensors counted at its last run, read from .wheelhouse/record-sensors.json
# (run-record-sensors.sh writes it). The doctor runs no sensor: it reads the stored results, and says plainly when there
# are none, which is "not checked yet", never a clean record.
rsfile="${WHEELHOUSE_RECORD_SENSORS:-$dir/.wheelhouse/record-sensors.json}"
if [ ! -f "$rsfile" ]; then
  add "record sensors" true info "no stored results at $rsfile: no patrol has run yet, so the record has not been checked (this is not a clean record)" \
    "run the patrol (patrol skill) so it runs the record sensors and stores their counts"
elif ! rs=$(jq -c --argjson now "$(date +%s)" '
    ((($now - .at) / 60) | floor) as $age
    | {age: $age, interval: .interval_minutes, stale: ($age > 2 * .interval_minutes),
       above: [.sensors | to_entries[] | select((.value.count // 0) > 0) | "\(.key) \(.value.count)"],
       errored: [.sensors | to_entries[] | select(.value.error != null) | "\(.key) (\(.value.error))"]}' "$rsfile" 2>/dev/null); then
  add "record sensors" false warn "$rsfile could not be read as the patrol's results" \
    "move it aside and run the patrol again to write it afresh"
else
  rsnote=""
  [ "$(jq -r '.above | length' <<<"$rs")" = 0 ] || rsnote="$rsnote; above zero: $(jq -r '.above | join(", ")' <<<"$rs")"
  [ "$(jq -r '.errored | length' <<<"$rs")" = 0 ] || rsnote="$rsnote; could not be counted: $(jq -r '.errored | join(", ")' <<<"$rs")"
  [ "$(jq -r '.stale' <<<"$rs")" != true ] ||
    rsnote="$rsnote; results are $(jq -r '.age' <<<"$rs") minutes old, more than twice the patrol's $(jq -r '.interval' <<<"$rs")-minute interval, so the patrol may be down"
  if [ -n "$rsnote" ]; then
    add "record sensors" false warn "${rsnote#; }" \
      "read the lines in $rsfile and act on each; for old results, check the patrol's timer is running"
  else
    add "record sensors" true info "every sensor counted zero, $(jq -r '.age' <<<"$rs") minutes ago"
  fi
fi

# --- shared ------------------------------------------------------------------
# Work and memory reach other machines only when pushed: the commits, and ynm's
# notes with them (the pre-push hook syncs memory).
if ! git -C "$dir" remote get-url origin >/dev/null 2>&1; then
  add "pushed" true info "no remote yet: work and memory stay on this machine until one is added and pushed"
elif ! git -C "$dir" rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
  add "pushed" false warn "the branch tracks no remote branch, so nothing has been pushed" \
    "git push -u origin $(git -C "$dir" branch --show-current 2>/dev/null || echo main)"
else
  ahead=$(git -C "$dir" rev-list --count '@{upstream}..HEAD' 2>/dev/null || echo 0)
  if [ "${ahead:-0}" -gt 0 ]; then
    add "pushed" false warn "$ahead commit(s) not pushed to $(git -C "$dir" rev-parse --abbrev-ref '@{upstream}'), and the memory written since with them" \
      "git push (the pre-push hook syncs memory too)"
  else
    add "pushed" true info "up to date with $(git -C "$dir" rev-parse --abbrev-ref '@{upstream}') (as of the last fetch)"
  fi
fi

# The work graph isn't in git: a push doesn't carry it. With a git remote, the
# graph shares through a Dolt remote on the same repository, and pushes itself
# after each write once dolt.auto-push is on.
if command -v bd >/dev/null 2>&1 && [ -d "$dir/.beads" ] && url=$(git -C "$dir" remote get-url origin 2>/dev/null); then
  share="bd dolt remote add origin $url --allow-git-origin, then bd config set dolt.auto-push true and commit .beads/config.yaml, then bd dolt push"
  remote=$(cd "$dir" && wl_dolt_remote "$WL_BD_SECS")
  if [ "$remote" != yes ]; then
    add "work graph shared" false warn "the repository has a git remote but the work graph has no Dolt remote, so work stays on this machine (git push doesn't carry it)" "$share"
  elif [ "$(cd "$dir" && limited "$WL_BD_SECS" bd config get dolt.auto-push --json 2>/dev/null | jq -r '.value // empty')" != "true" ]; then
    add "work graph shared" false warn "the work graph has a Dolt remote but dolt.auto-push is off, so writes wait for a bd sync or a seat's next wake" \
      "bd config set dolt.auto-push true, and commit .beads/config.yaml"
  else
    add "work graph shared" true info "the work graph has a Dolt remote and pushes after each write"
  fi
fi

# Memory pushes itself too once sync.auto is on (ynm 0.5.0): ynm's stop hook
# syncs in the background after a turn, at most once an interval. ynm layers
# its config files, and the last one with a sync block wins.
if [ "$backend" = ynm ] && [ -f "$dir/.ynm/config.json" ] && git -C "$dir" remote get-url origin >/dev/null 2>&1; then
  syncblock=$(for f in "${YNM_HOME:-$HOME/.ynm}/config.json" "$dir/.ynm/config.json" "$dir/.ynm/config.local.json"; do
    [ -f "$f" ] && jq -c 'select(has("sync")) | .sync' "$f" 2>/dev/null
  done | tail -1)
  # ynm's config is strict: before 0.5.0 it refuses a sync block outright.
  ynmver=$(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | sed -n 's|^@ynm/cli/\([0-9]*\)\.\([0-9]*\)\..*|\1 \2|p')
  if [ -n "$syncblock" ] && [ -n "$ynmver" ] && [ "${ynmver% *}" -eq 0 ] && [ "${ynmver#* }" -lt 5 ]; then
    add "memory syncs itself" false error "ynm $(limited "$WL_YNM_SECS" ynm --version 2>/dev/null | cut -d' ' -f1 | cut -d/ -f3) is older than 0.5.0, which refuses the config's sync block, so ynm can't read its config at all" \
      "brew upgrade ynm (0.5.0 or later)"
  elif [ "$(jq -r '.auto // false' <<<"${syncblock:-null}" 2>/dev/null)" = "true" ]; then
    add "memory syncs itself" true info "sync.auto is on: memory syncs after a turn, at most every $(jq -r '.intervalMinutes // 5' <<<"$syncblock") minutes"
  else
    add "memory syncs itself" false warn "sync.auto is off, so memory written mid-session waits for a git push, a wake or the session's end (which a crash skips)" \
      "add \"sync\": {\"auto\": true, \"intervalMinutes\": 5} to .ynm/config.json and commit it (ynm 0.5.0 or later)"
  fi
fi

jq -n --arg dir "$dir" --argjson checks "$checks" \
  '{ok: ([$checks[] | select(.level == "error" and .ok == false)] | length == 0), dir: $dir, checks: $checks}'
