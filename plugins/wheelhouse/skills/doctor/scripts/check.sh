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

# wheelhouse.json's other keys: shared_checkouts, protected_branches, sanctioned_force, budgets, guards
# and telemetry are checked here (the first five are read by the plugin's guards and sensors through wl_conf;
# telemetry is read by telemetry.sh and the telemetry checks below with jq), so a bad or unknown key is an error with the fix on its line.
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

# --- telemetry ---------------------------------------------------------------
# Only a Wheelhouse that opted in (wheelhouse.json holds telemetry.relay_port, which create-wheelhouse's
# telemetry.sh init writes) has these checks. Without the step there are no checks, not even
# a line saying so. The doctor reads only: it never starts or stops the relay, and reads the key file's mode
# with stat, never setting it.
tport=$(jq -r '.telemetry.relay_port // empty' "$dir/wheelhouse.json" 2>/dev/null)
if [ -n "$tport" ]; then
  tdir="${YNH_HOME:-$HOME/.ynh}"
  twname=$(jq -r '.name // empty' "$dir/.agents/harness/plugin.json" 2>/dev/null)
  [ -n "$twname" ] || twname=$(basename "$dir")
  twname=$(printf '%s' "$twname" | tr -c 'A-Za-z0-9._-' '_')
  tkey=$(jq -r '.telemetry.key_file // empty' "$dir/wheelhouse.json" 2>/dev/null)
  [ -n "$tkey" ] || tkey="$tdir/telemetry/$twname/relay.key"
  tspool=$(jq -r '.telemetry.spool // empty' "$dir/wheelhouse.json" 2>/dev/null)
  [ -n "$tspool" ] || tspool="${XDG_STATE_HOME:-$HOME/.local/state}/ynr/spool/local"
  tendpoint="http://127.0.0.1:$tport"
  tfix_init="run telemetry.sh init --dir $dir (the create-wheelhouse skill's script)"

  # ynr at a version with the relay changes.
  ynr_ok=false
  if ! command -v ynr >/dev/null 2>&1; then
    add "telemetry ynr" false error "this Wheelhouse opted in to telemetry (relay port $tport) but ynr is not on PATH" \
      "brew install eyelock/tap/ynr ($WL_YNR_MIN or later), or remove the telemetry object from $dir/wheelhouse.json to opt out"
  else
    ynrver=$(limited "$WL_YNR_SECS" ynr --version 2>/dev/null | sed -n 's/^v\{0,1\}\([0-9][0-9.]*\).*/\1/p' | head -1)
    if [ -z "$ynrver" ]; then
      add "telemetry ynr" false warn "ynr's version could not be read, so it cannot be compared with $WL_YNR_MIN, the first with the relay's holder record and attribute report" \
        "run ynr --version and upgrade ynr to $WL_YNR_MIN or later (brew upgrade ynr)"
    elif ! wl_version_ge "$ynrver" "$WL_YNR_MIN"; then
      add "telemetry ynr" false error "ynr $ynrver is older than $WL_YNR_MIN, the first with the relay changes telemetry rests on" "brew upgrade ynr ($WL_YNR_MIN or later)"
    else
      ynr_ok=true
      add "telemetry ynr" true info "ynr $ynrver ($WL_YNR_MIN or later)"
    fi
  fi

  # The relay running on the configured port, as ynr info reports it. ynr looks for a standing relay only in
  # <spool root>/local, so a spool folder with another name cannot be seen.
  if [ "$ynr_ok" = true ]; then
    if [ "$(basename "$tspool")" != local ]; then
      add "telemetry relay" false warn "the spool $tspool is not a folder named local, and ynr info looks for a standing relay only in <spool root>/local, so it cannot say whether the relay on port $tport is running" \
        "keep the relay's spool at <spool root>/local (telemetry.sh init --spool), or check the relay by hand"
    else
      tinfo=$(limited "$WL_YNR_SECS" ynr info -format json -spool "$(dirname "$tspool")" 2>/dev/null)
      if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$tinfo"; then
        add "telemetry relay" false warn "ynr info did not answer, so the relay on port $tport could not be checked" "run ynr info -spool $(dirname "$tspool") and read what it says"
      else
        tgot=$(jq -r '.relay.endpoint // empty' <<<"$tinfo")
        if [ -z "$tgot" ]; then
          add "telemetry relay" false warn "no standing relay is running on port $tport, so seats' vendor telemetry is not collected" \
            "run telemetry.sh start --dir $dir in a terminal that stays open (the create-wheelhouse skill's script)"
        elif [ "${tgot##*:}" != "$tport" ]; then
          add "telemetry relay" false error "the standing relay listens at $tgot, not on the configured port $tport" \
            "stop it and start it again with telemetry.sh start --dir $dir, or set telemetry.relay_port in $dir/wheelhouse.json to the port it uses"
        else
          add "telemetry relay" true info "running at $tgot, pid $(jq -r '.relay.pid' <<<"$tinfo")"
        fi
      fi
    fi
  fi

  # The key file: present, mode 0600, outside the spool and the repository. Its mode is read, never set.
  tabs() { # a path made absolute, its deepest existing folder resolved, so /tmp and /private/tmp compare alike
    local p="$1" t=""
    case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
    while [ ! -d "$p" ] && [ "$p" != "/" ]; do t="/$(basename "$p")$t"; p=$(dirname "$p"); done
    printf '%s%s' "$(cd "$p" && pwd -P)" "$t"
  }
  tinside() { case "$(tabs "$1")/" in "$(tabs "$2")"/*) return 0 ;; *) return 1 ;; esac; }
  if [ ! -f "$tkey" ]; then
    add "telemetry key file" false error "the relay's key file $tkey is missing, so the relay drops the account ids it would hash" "$tfix_init"
  else
    tmode=$(stat -c '%a' "$tkey" 2>/dev/null || stat -f '%Lp' "$tkey" 2>/dev/null)
    tprob=""
    [ "$tmode" = 600 ] || tprob="mode is ${tmode:-unreadable}, not 0600, so others on this machine can read it"
    if tinside "$tkey" "$dir"; then tprob="${tprob:+$tprob; }it is inside the Wheelhouse repository, where it could be committed"; fi
    if tinside "$tkey" "$tspool"; then tprob="${tprob:+$tprob; }it is inside the spool, which ynr ships"; fi
    if [ -n "$tprob" ]; then
      add "telemetry key file" false error "$tkey: $tprob" \
        "move it outside the repository and the spool and tighten its mode yourself (the doctor only reads it); or remove the file and run telemetry.sh init --dir $dir to make a new one, which needs the relay restarted"
    else
      add "telemetry key file" true info "$tkey: mode 0600, outside the repository and the spool"
    fi
  fi

  # ynh run's relay endpoint matches: the flag, then YNH_TELEMETRY_RELAY_ENDPOINT, then ynh's config.json decide, so the
  # environment is read before the file.
  if [ -n "${YNH_TELEMETRY_RELAY_ENDPOINT:-}" ]; then
    tynh="$YNH_TELEMETRY_RELAY_ENDPOINT"; tsrc="YNH_TELEMETRY_RELAY_ENDPOINT in the environment"
  else
    tynh=$(jq -r '.telemetry_relay_endpoint // empty' "$tdir/config.json" 2>/dev/null); tsrc="telemetry_relay_endpoint in $tdir/config.json"
  fi
  if [ -z "$tynh" ]; then
    add "telemetry ynh endpoint" false warn "ynh run is not pointed at the relay (no telemetry_relay_endpoint in $tdir/config.json, and YNH_TELEMETRY_RELAY_ENDPOINT is not set), so each run starts no relay and collects no vendor telemetry" \
      "export YNH_TELEMETRY_RELAY_ENDPOINT=$tendpoint for the shell that starts the seats, or telemetry.sh configure-ynh --dir $dir (it sets the endpoint for every harness on the machine: do it only when you mean that)"
  elif [ "${tynh%/}" != "$tendpoint" ]; then
    add "telemetry ynh endpoint" false error "$tsrc is $tynh, not the relay's $tendpoint, so ynh run reports to the wrong place" \
      "set it to $tendpoint (telemetry.sh configure-ynh --dir $dir, or export it)"
  else
    add "telemetry ynh endpoint" true info "$tsrc is $tendpoint"
  fi

  # ynr doctor's report of vendor attribute names the pinned list does not know: a warning, because the strip list
  # fails open, so a new name may carry something it does not know to drop.
  if [ "$ynr_ok" = true ]; then
    tdoc=$(limited "$WL_YNR_SECS" ynr doctor -format json -spool "$(dirname "$tspool")" 2>/dev/null)
    tvendor=$(jq -c '[.checks[]? | select(.name == "vendor")] | first // empty' 2>/dev/null <<<"$tdoc")
    if [ -z "$tvendor" ]; then
      add "telemetry attributes" false warn "ynr doctor did not report the vendor attribute check, so unknown attribute names could not be counted" "run ynr doctor and read what it says"
    elif [ "$(jq -r '.status' <<<"$tvendor")" = ok ]; then
      add "telemetry attributes" true info "$(jq -r '.detail' <<<"$tvendor")"
    else
      add "telemetry attributes" false warn "$(jq -r '.detail' <<<"$tvendor")" \
        "check whether each name carries content, then add it to ynr's list or strip list; the record clears when the relay restarts"
    fi
  fi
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

    # ynm's own registration writes a hook that loads every seat's notes, so the fix is the plugin's script.
    ynm_script="bash \"$(cd "$here/../../add-seat/scripts" 2>/dev/null && pwd || echo '<add-seat skill>/scripts')/ynm-setup.sh\""
    # One command for the desk and every seat, so that it pastes and runs as printed.
    if compgen -G "$dir/harnesses/*/" >/dev/null; then
      ynm_setup="for h in \"$dir\" \"$dir\"/harnesses/*/; do $ynm_script --harness \"\$h\"; done"
    else
      ynm_setup="$ynm_script --harness \"$dir\""
    fi
    ynh=$(jq -c '[.checks[] | select(.name == "client ynh")][0] // empty' <<<"$report")
    if [ -z "$ynh" ]; then
      add "ynm registered with ynh" false error "ynm doctor does not report a ynh client; is ynh installed?" \
        "brew install eyelock/tap/ynh, then $ynm_setup"
    elif jq -e '.detail | test("not registered")' >/dev/null <<<"$ynh"; then
      add "ynm registered with ynh" false error \
        "ynm is not registered with ynh, so seat harnesses don't get ynm's tools or hooks" "$ynm_setup"
    else
      # Never ynm's own text: it can advise registering again, which loads every seat's notes.
      add "ynm registered with ynh" true info "ynm is registered with ynh; what each seat loads is checked below"
    fi
  fi
fi

# What each harness loads from ynm at session start, in every wake mode.
if [ "$backend" = ynm ]; then
  if hookchecks=$(bash "$here/ynm-hook-checks.sh" --dir "$dir") && [ -n "$hookchecks" ]; then
    checks=$(jq -c --argjson m "$hookchecks" '. + $m' <<<"$checks")
  else
    add "memory hooks checked" false error "ynm-hook-checks.sh did not run, so what the seats load is unchecked" "run $here/ynm-hook-checks.sh --dir $dir and read its error"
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
    add "beads version" false error "bd $bdnumber is older than $WL_BD_MIN, the oldest the plugin's scripts work with: the claim, ask and close-merged scripts rely on bd update --if-assignee and --if-status (exit 13 on a stale guard), which older bd lacks" \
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

[ "$backend" != beads ] || checks=$(jq -c --argjson m "$(bash "$mc" beads --dir "$dir")" '. + $m' <<<"$checks")

# --- seats -------------------------------------------------------------------
# The checks of the Wheelhouse's own files (no forked plugin scripts, every seat started by its own name, one
# default human, no Beads agent setup, each plugin included once) are static-checks.sh's. The rule sensors run
# all but the include-once check: ynh check runs them in CI with no ynm, no bd and no network.
checks=$(jq -c --argjson m "$(bash "$here/static-checks.sh" --dir "$dir")" '. + $m' <<<"$checks")

# A seat's session hold is a file in .wheelhouse/sessions (assistants #458). It is local to the machine, so git
# must never see it: the folder writes its own .gitignore (*) when the first start makes it.
if [ ! -d "$dir/.wheelhouse/sessions" ]; then
  add "session holds ignored" true info "no session hold yet: the first start makes .wheelhouse/sessions with its own .gitignore"
elif ! git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
  add "session holds ignored" true info "not a git repository, so nothing to ignore"
elif git -C "$dir" check-ignore -q ".wheelhouse/sessions/doctor-probe.json" 2>/dev/null; then
  add "session holds ignored" true info ".wheelhouse/sessions is ignored by git"
else
  add "session holds ignored" false error ".wheelhouse/sessions holds the seats' session holds and git does not ignore it, so a hold could be committed and carried to another machine" \
    "write a single line * to .wheelhouse/sessions/.gitignore (the next start does it by itself), or add .wheelhouse/sessions/ to the Wheelhouse's .gitignore"
fi

roster="$dir/$WL_ROSTER_REL"
if [ -f "$roster" ]; then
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
    add "seats push at end" true info "every seat's session-end hook pushes the memory it wrote, and the work graph too unless wheelhouse.json sets patrol_pushes_work (then the patrol pushes it)"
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
  # Wheelhouse's records when several share a spool. The name is the desk's label, never its "name" (the
  # desk's seat name). With ynm memory, ynm-hook-checks.sh's "wheelhouse name" covers this.
  wname=$(jq -r '(.labels.wheelhouse)? // empty | strings' "$dir/.agents/harness/plugin.json" 2>/dev/null)
  if [ "$backend" = beads ] && [ -z "$wname" ]; then
    add "seats labelled" false warn "the desk's manifest has no labels.wheelhouse, so the Wheelhouse has no name" \
      "add \"labels\": {\"wheelhouse\": \"<name>\"} to the desk's and every seat's .agents/harness/plugin.json, then ynh update"
  elif [ "$backend" = beads ]; then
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
  # Every harness, the desk's too, carries seat:<its own command> in its labels, an object {"seat": "<command>"}:
  # the guard hook (hooks/guard.sh) learns who is acting only from the seat run label, and without it the
  # branch-prefix rule is skipped, the force guard cannot tell whose sanctioned case applies, the work-graph guard
  # cannot check that --actor is the seat, and the hook cannot find the Wheelhouse root. The command is the roster's.
  noseat=""
  wrongseat=""
  while IFS=$'\t' read -r cmd harness; do
    manifest="$dir/$harness/.agents/harness/plugin.json"
    [ -f "$manifest" ] || continue
    state=$(jq -r --arg c "$cmd" 'if ((.labels | type == "object") and (.labels.seat != null)) then (if .labels.seat == $c then "ok" else "wrong" end) else "missing" end' "$manifest" 2>/dev/null)
    case "$state" in
      ok) ;;
      wrong) wrongseat="$wrongseat $cmd" ;;
      *) noseat="$noseat $cmd" ;;
    esac
  done < <(jq -r '.seats[] | [.command, .harness] | @tsv' "$roster" 2>/dev/null)
  if [ -n "$noseat" ] || [ -n "$wrongseat" ]; then
    detail=""
    [ -n "$noseat" ] && detail="harnesses without a seat label:$noseat"
    [ -n "$wrongseat" ] && detail="${detail:+$detail; }harnesses whose seat label is not their command:$wrongseat"
    add "seats carry their seat label" false warn "$detail" \
      "add \"seat\": \"<command>\" to each harness's labels in .agents/harness/plugin.json, the seat's own command (the add-seat skill; needs ynh 0.17.0 or later), then ynh update. The guard hook learns who is acting from it"
  else
    add "seats carry their seat label" true info "every seat's harness carries its own command as its seat label, which the guard hook reads"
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
  # ynh lists a seat it cannot read completely (an include that fails, a profile that re-includes the
  # plugin) as unavailable, with its problems, and will not run it. `ynh trust ls` is the one place that says
  # so, and it is slow (it digests every installed harness), so it gets WL_TRUST_SECS. With no ynh there is
  # nothing to ask, and the ynm check already says ynh is missing.
  if command -v ynh >/dev/null 2>&1; then
    if trust=$(limited "$WL_TRUST_SECS" ynh trust ls --format json 2>/dev/null) && jq -e 'type == "array"' >/dev/null 2>&1 <<<"$trust"; then
      unavail=$(jq -r --slurpfile r "$roster" --arg desk "$(jq -r '.name // empty' "$dir/.agents/harness/plugin.json" 2>/dev/null)" '
        ([$r[0].seats[]?.command, $desk] | map(select(. != null and . != ""))) as $cmds
        | [.[] | select(.state == "unavailable") | . as $h
            | select(any($cmds[]; . as $c | ($h.harness | split("/") | last) == $c))
            | "\($h.harness): \((($h.problems // []) | if length == 0 then ["ynh gave no reason"] else . end) | join("; "))"]
        | join(" | ")' <<<"$trust" 2>/dev/null)
      if [ -n "$unavail" ]; then
        add "seats available to ynh" false error "ynh lists these seats as unavailable and will not run them: $unavail" \
          "fix what ynh names (ynh trust show <harness> prints it in full), then ynh update or reinstall the seat"
      else
        add "seats available to ynh" true info "ynh lists no seat as unavailable"
      fi
    else
      add "seats available to ynh" false warn "ynh trust ls --format json gave no readable answer within ${WL_TRUST_SECS}s, so which seats are unavailable is unknown" \
        "run ynh trust ls --format json by hand and read its error"
    fi
  fi
  # Every seat starts on a model: its own tier, or its group's default, that maps to a model
  # (the same resolution the add-seat skill gives a seat's model, for the claude vendor).
  nomodel=$(jq -r "$WL_JQ_MODELS"'[wl_model("claude") | select(.model == null) | .seat] | join(" ")' "$roster" 2>/dev/null)
  if [ -n "$nomodel" ]; then
    add "seat models" false warn "seats with no model, so they start on whatever the launcher defaults to: $nomodel" \
      "give each seat a \"model\" tier (fast, balanced or deep) in the roster, or its group a default in \"models\": {\"groups\": {...}} (the add-seat skill)"
  else
    add "seat models" true info "every seat has a model"
  fi
  # The roster names each seat's model tier only; ynh resolves it. A roster still carrying models.tiers
  # (the plugin's old tier table) is flagged: the table now lives in ynh (the adapter's row, a harness's
  # model_tiers, the user's config).
  if jq -e '(.models // {}) | has("tiers")' "$roster" >/dev/null 2>&1; then
    add "roster model tiers" false warn "the roster still names models.tiers, which the plugin no longer reads: ynh resolves a seat's tier word"       "remove models.tiers from the roster; to change what a tier means for a vendor use the harness's model_tiers or ynh's config. The plugin's fast meant Sonnet and ynh's means Haiku: a seat that relied on fast moves to balanced"
  else
    add "roster model tiers" true info "the roster names tiers only, with no models.tiers table"
  fi
  # Model tiers are ynh v0.20.0 (capabilities 0.13.0): an older ynh passes a tier word to the vendor as a literal model.
  if command -v ynh >/dev/null 2>&1; then
    ycaps=$(limited "${WL_YNH_SECS:-20}" ynh version --format json 2>/dev/null | jq -r '.capabilities // empty' 2>/dev/null)
    if [ -n "$ycaps" ]; then
      tier_ok=$(jq -rn --arg v "$ycaps" '($v | split(".") | map(tonumber? // 0)) as $a | ([0,13,0]) as $b | if $a >= $b then "yes" else "no" end' 2>/dev/null)
      if [ "$tier_ok" = "yes" ]; then
        add "ynh model tiers" true info "ynh capabilities $ycaps resolve model tier words"
      else
        add "ynh model tiers" false warn "the installed ynh (capabilities $ycaps) predates model tiers, so a tier word such as balanced reaches the vendor as a literal model name" \
          "install ynh v0.20.0 or later (capabilities 0.13.0)"
      fi
    fi
  fi
  # Each seat's harness resolves, through ynh, to the tier the roster names (the desk's delegates_to entries too),
  # and every tier word has a model on the seat's vendor.
  if command -v ynh >/dev/null 2>&1; then
    drift=""
    unmapped=""
    # tier-state <label> <expected tier> <override> <model> <tier>: sets drift and unmapped
    tier_state() {
      local label="$1" want="$2" over="$3" got="$4" gtier="$5"
      if [ -n "$over" ]; then
        [ "$got" = "$over" ] || drift="$drift $label(roster $over, harness ${got:-none})"
      elif [ "$gtier" = "$want" ]; then :
      elif [ -z "$got" ]; then drift="$drift $label(roster $want, harness none)"
      elif [ -z "$gtier" ] && [ "$got" = "$want" ]; then unmapped="$unmapped $label($want)"
      else drift="$drift $label(roster $want, harness ${gtier:-$got})"
      fi
    }
    while IFS=$'\t' read -r cmd harness want over; do
      [ -n "$want" ] || [ "$harness" = "." ] || continue
      info=$(limited "${WL_YNH_SECS:-20}" ynh info "$dir/$harness" --format json 2>/dev/null) || continue
      got=$(jq -r '.harness.default_model // empty' <<<"$info" 2>/dev/null)
      gtier=$(jq -r '.harness.default_model_tier // empty' <<<"$info" 2>/dev/null)
      [ -z "$want" ] || tier_state "$cmd" "$want" "$over" "$got" "$gtier"
      if [ "$harness" = "." ]; then
        while IFS=$'\t' read -r dpath dmodel dtier; do
          dcmd=$(basename "$dpath")
          dwant=$(jq -r --arg c "$dcmd" '. as $r | [.seats[] | select(.command == $c)][0] | (.model // (($r.models.groups // {})[.group]) // "")' "$roster" 2>/dev/null)
          dover=$(jq -r --arg c "$dcmd" '[.seats[] | select(.command == $c)][0].models.claude // ""' "$roster" 2>/dev/null)
          [ -n "$dwant" ] || continue
          tier_state "desk>$dcmd" "$dwant" "$dover" "$dmodel" "$dtier"
        done < <(jq -r '.harness.delegates_to[]? | select(.model_from == "entry") | [.path, (.model // ""), (.model_tier // "")] | @tsv' <<<"$info" 2>/dev/null)
      fi
    done < <(jq -r '. as $r | .seats[] | [.command, .harness, (.model // (($r.models.groups // {})[.group]) // ""), (.models.claude // "")] | @tsv' "$roster" 2>/dev/null)
    if [ -n "$drift" ] || [ -n "$unmapped" ]; then
      detail=""
      [ -n "$drift" ] && detail="seats whose harness (or the desk's delegates_to entry) resolves to a different model tier than the roster names:$drift"
      [ -n "$unmapped" ] && detail="${detail:+$detail; }seats whose tier has no model on their vendor, so ynh cannot resolve it:$unmapped"
      add "model drift" false warn "$detail" \
        "set the harness's default_model (and the desk's delegates_to entry model) to the roster's tier, or the roster to the harness's; for an unmapped tier add the vendor's model to the harness's model_tiers or ynh's config (the add-seat skill)"
    else
      add "model drift" true info "every seat's harness, and the desk's delegates_to entries, resolve through ynh to the tier the roster names"
    fi
  else
    add "model drift" true info "ynh is not installed here, so seat model tiers were not checked against it"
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

  # Every seat is reachable: its waker (by roster group and role, never a name) has its delegates_to entry,
  # and no entry names a seat off the roster (waker-checks.sh).
  checks=$(jq -c --argjson m "$(bash "$here/waker-checks.sh" --dir "$dir" 2>/dev/null || echo '[]')" '. + $m' <<<"$checks")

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
# The roster's humans, beside its seats (exactly one is the default human: static-checks.sh).
# Every bead still open is assigned to a seat,
# to the default human, or to a human command with its own human namespace
# in ynm (or an inbox bead, which inbox.sh labels), so none waits on someone
# whose inbox nobody can show.
if [ -f "$roster" ]; then
  if command -v bd >/dev/null 2>&1 && [ -d "$dir/.beads" ]; then
    # A seat on trial is not in the roster until the trial ends; its harness, on its branch,
    # is what makes it known meanwhile.
    trials=$(for h in "$dir"/harnesses/*/AGENTS.md; do [ -f "$h" ] && basename "$(dirname "$h")"; done | jq -R . | jq -sc .)
    strays=$( (cd "$dir" && limited "$WL_BD_SECS" bd list --limit 0 --json 2>/dev/null) | bd_data | jq -r --argjson t "${trials:-[]}" --slurpfile r "$roster" '
      ([$r[0].seats[]?.command] + [($r[0].humans // [])[]?.command] + $t) as $known
      | map(select(.status != "closed" and (.assignee // "") != "" and ((.assignee) as $a | $known | index($a) | not)
          and ((.labels // []) | index("inbox") | not)))
      | .[] | "\(.id) \(.assignee)"' 2>/dev/null)
    # Outside the roster, a human is one with memory in its human namespace.
    stray=""
    while read -r sid sassignee; do
      [ -n "$sid" ] || continue
      if wl_valid_command "$sassignee" && [ "$(bash "$mc" human --dir "$dir" --name "$sassignee")" = yes ]; then
        continue
      fi
      stray="${stray:+$stray }$sid ($sassignee)"
    done <<<"$strays"
    if [ -n "$stray" ]; then
      add "assignees known" false warn "open beads assigned to someone who is neither a seat, nor the default human, nor a human with memory in a human namespace in ynm, so no seat takes them and no inbox shows them: $stray" \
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
# after each write once dolt.auto-push is on, or on a schedule the Wheelhouse runs
# itself (auto-push off, and a script that runs bd dolt push).
if command -v bd >/dev/null 2>&1 && [ -d "$dir/.beads" ] && url=$(git -C "$dir" remote get-url origin 2>/dev/null); then
  share="bd dolt remote add origin $url --allow-git-origin, then bd config set dolt.auto-push true and commit .beads/config.yaml, then bd dolt push"
  remote=$(cd "$dir" && wl_dolt_remote "$WL_BD_SECS")
  if [ "$remote" = server ]; then
    # Proxied-server mode: bd refuses `bd dolt remote list` and `bd dolt push`, so the remote is read
    # from the server and the scheduled push must call the server's dolt_push.
    srv=$(cd "$dir" && wl_server_remote "$WL_BD_SECS")
    scheduled=""
    # The plugin's own patrol-watch pushes every tick through its work-graph bd-push.sh, so a Wheelhouse
    # that has both skills needs no push script of its own.
    plugin_push=""
    [ -f "$here/../../patrol-watch/scripts/watch.sh" ] && grep -qF "dolt_push" "$here/../../work-graph/scripts/bd-push.sh" 2>/dev/null &&
      plugin_push="the wheelhouse plugin's patrol-watch (work-graph/scripts/bd-push.sh)"
    for d in scripts harnesses .github/workflows .agents; do
      [ -d "$dir/$d" ] && scheduled=$(grep -rIlF "dolt_push" "$dir/$d" 2>/dev/null | head -1)
      [ -n "$scheduled" ] && break
    done
    if [ "$srv" = yes ] && [ -n "$scheduled" ]; then
      add "work graph shared" true info "proxied-server mode: the work graph has a Dolt remote and a scheduled push calls the server's dolt_push (${scheduled#"$dir"/})"
    elif [ "$srv" = yes ] && [ -n "$plugin_push" ]; then
      add "work graph shared" true info "proxied-server mode: the work graph has a Dolt remote and $plugin_push calls the server's dolt_push on every tick, once the watch is armed"
    elif [ "$srv" = busy ]; then
      add "work graph shared" false warn "proxied-server mode: the server's Dolt remotes could not be read (bd gave up or failed)" "cd $dir && bd sql \"select * from dolt_remotes\", and read the error"
    elif [ "$srv" = no ]; then
      add "work graph shared" false warn "proxied-server mode: the work graph has no Dolt remote, so work stays on this machine (bd refuses bd dolt remote add in this mode)" \
        "bd sql \"call dolt_remote('add','origin','git+$url')\", then schedule bd sql \"call dolt_push('origin','main')\""
    else
      add "work graph shared" false warn "proxied-server mode: the work graph has a Dolt remote but no scheduled push calls the server's dolt_push (bd refuses bd dolt push and bd sync in this mode, so no session pushes it)" \
        "schedule bd sql \"call dolt_push('origin','main')\" in a script, harness or workflow"
    fi
  elif [ "$remote" != yes ]; then
    add "work graph shared" false warn "the repository has a git remote but the work graph has no Dolt remote, so work stays on this machine (git push doesn't carry it)" "$share"
  elif [ "$(cd "$dir" && limited "$WL_BD_SECS" bd config get dolt.auto-push --json 2>/dev/null | jq -r '.value // empty')" != "true" ]; then
    # Auto-push off is a choice some Wheelhouses make (ynw does), pushing on a schedule instead.
    # A scheduled push is a script, harness or workflow in the repository that runs bd dolt push.
    scheduled=""
    for d in scripts harnesses .github/workflows .agents; do
      [ -d "$dir/$d" ] && scheduled=$(grep -rIlF "bd dolt push" "$dir/$d" 2>/dev/null | head -1)
      [ -n "$scheduled" ] && break
    done
    if [ -z "$scheduled" ] && [ -f "$here/../../patrol-watch/scripts/watch.sh" ] && grep -qF "bd dolt push" "$here/../../work-graph/scripts/bd-push.sh" 2>/dev/null; then
      scheduled="the wheelhouse plugin's patrol-watch (work-graph/scripts/bd-push.sh)"
    fi
    if [ -n "$scheduled" ]; then
      add "work graph shared" true info "the work graph has a Dolt remote, dolt.auto-push is off, and a scheduled push runs bd dolt push (${scheduled#"$dir"/})"
    else
      add "work graph shared" true info "the work graph has a Dolt remote and dolt.auto-push is off, and no scheduled push was found: writes reach the remote on a bd sync, a seat's next wake or a bd dolt push run by hand. To push after each write, turn on dolt.auto-push (bd config set dolt.auto-push true, and commit .beads/config.yaml); to keep it off, schedule a bd dolt push"
    fi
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

# Seats that wake with ynm's prepared brief have the hook and the ynm config it needs (brief-checks.sh).
if [ "$backend" = ynm ]; then
  checks=$(jq -c --argjson b "$(bash "$here/brief-checks.sh" --dir "$dir" 2>/dev/null || echo '[]')" '. + $b' <<<"$checks")
fi

jq -n --arg dir "$dir" --argjson checks "$checks" \
  '{ok: ([$checks[] | select(.level == "error" and .ok == false)] | length == 0), dir: $dir, checks: $checks}'
