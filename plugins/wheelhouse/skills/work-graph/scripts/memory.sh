#!/usr/bin/env bash
# One memory wrapper for a Wheelhouse: seat and human memory over ynm or Beads,
# chosen by wheelhouse.json at the Wheelhouse root ({"memory": "ynm" | "beads"}).
# No file, or no "memory" key, means ynm, running the ynm commands the skills have
# always given. Every script and skill reads and writes seat and human memory only
# through this, so the key layout Beads needs lives in one place.
#
#   remember  write a memory of a kind
#   recall    read memories, newest first, as JSON: [{id, kind, text, at, by, bead}]
#   forget    retire a memory by the id recall gave
#   sync      share memory (and, with Beads, the work graph, which is the same database)
#   backend   print ynm or beads
#   namespace print the ynm namespace of a seat, a human, the shared facts or the roadmap
#   unmoved   list the notes still under the names used before wheelhouse 0.6.0, as JSON
#
# ynm namespaces are built by wheelhouse-lib.sh's wl_namespace from the Wheelhouse's name (the desk
# manifest's labels.wheelhouse): wheelhouse/<name>/seat/<c>, /human/<c>, /shared and /roadmap. Without
# that name, ynm memory is an error, never another name. Until `ynm move` has moved the old notes,
# recall reads them too, from the project's store only (a personal note under an old name may be another
# Wheelhouse's), and marks each "legacy": true. Shared facts and events are read from <name> (their old
# name) and "common" (where a save with no namespace went); only those under <name> are marked.
#
# Kinds: identity, birth, handoff, kudos, close-note (all of a seat: --seat),
#        delegation (a ynh delegate a seat started and has not yet relayed: --seat),
#        report (something for the desk to read, no answer: --seat <desk>; ask.sh report writes it),
#        note (an FYI for a human: --human), fact (shared by the Wheelhouse),
#        event (what happened to a bead, shared; --bead; recall --shared leaves it
#        out unless asked for with --kind event, so it never tops a wake).
# Limits (characters, both backends): an identity over 700 is refused. A handoff over
# 1900 is refused once, saying by how much; the next one within the hour is saved
# whatever its length, so a headless run never ends without one. The refusal is
# noted in .wheelhouse/memory-limits/<seat>.
#
# Beads keys (a memory's id is its key):
#   seat/<c>/identity | birth | handoff      one key each, rewritten in place
#   seat/<c>/kudos/<UTC stamp>-<actor>
#   seat/<c>/report/<UTC stamp>-<actor>
#   seat/<c>/delegation/<UTC stamp>-<actor>
#   seat/<c>/close-note/<UTC stamp>-<bead id>
#   human/<c>/note/<UTC stamp>-<actor>
#   wheelhouse/<slug>                        shared facts
#   event/<UTC stamp>-<bead id>              shared events (bead outcomes)
#
# Run it from the Wheelhouse repository's root, or pass --dir.
# Output: JSON on stdout (remember, forget and sync print one object, recall an
# array); diagnostics on stderr.
# Exit codes: 0 done, 1 bad args or refused, 2 not a Wheelhouse or a bad
# wheelhouse.json, 3 a tool it needs (jq, ynm, bd) is missing or failed. A failure
# is an error, never an empty answer.
set -uo pipefail

usage() {
  cat <<'EOF2'
Usage: memory.sh remember --actor <seat> --kind <kind> (--seat <c> | --human <c>) --text <text|->
                          [--bead <id>] [--slug <slug>]
       memory.sh recall   [--kind <kind>] (--seat <c> | --human <c> | --shared) [--limit <n>]
       memory.sh forget   --id <id> --reason <why>
       memory.sh sync     [--end]
       memory.sh backend
        memory.sh namespace (--seat <c> | --human <c> | --shared | --roadmap)
        memory.sh unmoved
Kinds: identity, birth, handoff, kudos, close-note, report, delegation, note, fact, event.
Common: --dir <wheelhouse root>   (default: the current directory)
        --text - reads the text from stdin. close-note and event need --bead (a report may take one, the bead it concerns); fact and event take neither --seat nor --human.
        recall --shared gives facts; ask for events with --kind event.
EOF2
}
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="memory.sh: "
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }

cmd="${1:-}"
case "$cmd" in
  remember | recall | forget | sync | backend | namespace | unmoved) shift ;;
  -h | --help | "") usage; [ -n "$cmd" ] && exit 0; exit 1 ;;
  *) usage >&2; die 1 "unknown command: $cmd" ;;
esac

IDENTITY_MAX=700 HANDOFF_MAX=1900
dir="" actor="" kind="" seat="" human="" shared=0 text="" id="" reason="" bead="" slug="" limit=20 end=0 havetext=0 roadmap=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2-}"; shift 2 || die 1 "--dir needs a value" ;;
    --actor) actor="${2-}"; shift 2 || die 1 "--actor needs a value" ;;
    --kind) kind="${2-}"; shift 2 || die 1 "--kind needs a value" ;;
    --seat) seat="${2-}"; shift 2 || die 1 "--seat needs a value" ;;
    --human) human="${2-}"; shift 2 || die 1 "--human needs a value" ;;
    --shared) shared=1; shift ;;
    --roadmap) roadmap=1; shift ;;
    --text) [ $# -ge 2 ] || die 1 "--text needs a value"; text="$2"; havetext=1; shift 2 ;;
    --id) id="${2-}"; shift 2 || die 1 "--id needs a value" ;;
    --reason) reason="${2-}"; shift 2 || die 1 "--reason needs a value" ;;
    --bead) bead="${2-}"; shift 2 || die 1 "--bead needs a value" ;;
    --slug) slug="${2-}"; shift 2 || die 1 "--slug needs a value" ;;
    --limit) limit="${2-}"; shift 2 || die 1 "--limit needs a value" ;;
    --end) end=1; shift ;;
    --json) shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die 1 "unknown argument: $1" ;;
  esac
done

need jq
[ -z "$dir" ] || cd "$dir" 2>/dev/null || die 2 "no such directory: $dir"

# The backend: wheelhouse.json's "memory", ynm when there is no file or no key.
backend=ynm
if [ -f wheelhouse.json ]; then
  jq -e 'type == "object"' wheelhouse.json >/dev/null 2>&1 || die 2 "wheelhouse.json is not a JSON object"
  backend=$(wl_backend .) || die 2 "wheelhouse.json: memory must be \"ynm\" or \"beads\", not \"$backend\""
fi

if [ "$cmd" = backend ]; then echo "$backend"; exit 0; fi

# The Wheelhouse's name, read from the root: here, or the top of this git checkout.
wname=""
need_name() {
  local root=. why
  [ -f .agents/harness/plugin.json ] || root=$(git rev-parse --show-toplevel 2>/dev/null || echo .)
  why=$(wl_wheelhouse "$root" 2>&1) || die 2 "$why"
  wname=$why
  wroot=$root
}

# A slug that goes into a key: lowercase letters, digits, dot, dash, underscore. (A seat, human
# or actor is a command name: wl_valid_command.)
valid_slug() { [[ "$1" =~ ^[a-z0-9][a-z0-9._-]*$ ]]; }
valid_kind() { case "$1" in identity | birth | handoff | kudos | close-note | report | delegation | note | fact | event) return 0 ;; *) return 1 ;; esac; }
seat_kind() { case "$1" in identity | birth | handoff | kudos | close-note | report | delegation) return 0 ;; *) return 1 ;; esac; }


# ---------------------------------------------------------------- sync
if [ "$cmd" = sync ]; then
  mem=skipped work=skipped
  done_word=synced; secs=60
  if [ "$end" = 1 ]; then done_word=pushed; secs=12; fi
  if [ "$backend" = ynm ]; then
    need ynm
    if wl_has_git_remote; then
      if limited "$secs" ynm sync --quiet >/dev/null 2>&1; then mem=$done_word; else mem=failed; fi
    fi
  else
    need bd
    # Memory and work share one Dolt database: one sync, one result for both.
    if [ "$(wl_dolt_remote "$WL_BD_SECS")" = yes ]; then
      if limited "$secs" bd sync >/dev/null 2>&1; then mem=$done_word; else mem=failed; fi
      work=$mem
    fi
  fi
  jq -nc --arg b "$backend" --arg m "$mem" --arg w "$work" '{backend: $b, memory: $m, work: $w}'
  exit 0
fi

# ---------------------------------------------------------------- scope checks
scope_args() { # validates --seat/--human/--shared against the kind; sets scope
  if [ -n "$kind" ]; then
    valid_kind "$kind" || die 1 "unknown kind: $kind (identity, birth, handoff, kudos, close-note, report, delegation, note, fact, event)"
  fi
  [ -z "$seat" ] || wl_valid_command "$seat" || die 1 "--seat must be a command name (lowercase letters, digits, -)"
  [ -z "$human" ] || wl_valid_command "$human" || die 1 "--human must be a command name (lowercase letters, digits, -)"
  local n=0
  [ -z "$seat" ] || n=$((n + 1)); [ -z "$human" ] || n=$((n + 1)); [ "$shared" = 0 ] || n=$((n + 1))
  [ "$n" -le 1 ] || die 1 "give one of --seat, --human, --shared"
  if [ -n "$kind" ]; then
    if seat_kind "$kind"; then
      [ -n "$seat" ] || die 1 "$kind needs --seat <command>"
      [ -z "$human" ] && [ "$shared" = 0 ] || die 1 "$kind is a seat's: use --seat"
    elif [ "$kind" = note ]; then
      [ -n "$human" ] || die 1 "note needs --human <command>"
      [ -z "$seat" ] && [ "$shared" = 0 ] || die 1 "note is a human's: use --human"
    else
      [ -z "$seat" ] && [ -z "$human" ] || die 1 "$kind is shared: give neither --seat nor --human"
    fi
  fi
}

# A UTC stamp for a key, $1 seconds from now (BSD and GNU date differ in how they take an epoch).
stamp() {
  local t=$(($(date +%s) + ${1:-0}))
  date -u -r "$t" +%Y%m%dT%H%M%SZ 2>/dev/null || date -u -d "@$t" +%Y%m%dT%H%M%SZ
}
# A stamped key that is free: two memories in the same second would otherwise overwrite one another.
free_key() { # free_key <prefix> <suffix>
  local existing i k
  existing=$(limited "$WL_BD_SECS" bd --readonly memories --json 2>/dev/null | jq -r 'keys[]' 2>/dev/null) || existing=""
  for i in 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19; do
    k="$1$(stamp "$i")-$2"
    grep -qxF -- "$k" <<<"$existing" || { printf '%s' "$k"; return; }
  done
  printf '%s' "$k"
}
safe() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '-'; }

# ---------------------------------------------------------------- namespace
if [ "$cmd" = namespace ]; then
  need_name
  [ -z "$seat" ] || wl_valid_command "$seat" || die 1 "--seat must be a command name (lowercase letters, digits, -)"
  [ -z "$human" ] || wl_valid_command "$human" || die 1 "--human must be a command name (lowercase letters, digits, -)"
  case "${seat:+s}${human:+h}$([ "$shared" = 0 ] || echo f)$([ "$roadmap" = 0 ] || echo r)" in
    s) wl_namespace "$wname" seat "$seat" ;;
    h) wl_namespace "$wname" human "$human" ;;
    f) wl_namespace "$wname" shared ;;
    r) wl_namespace "$wname" roadmap ;;
    *) die 1 "namespace needs one of --seat, --human, --shared, --roadmap" ;;
  esac
  exit 0
fi

# ---------------------------------------------------------------- unmoved
# ynm move without --yes only says what would move: one dry run for each old root. The project's store
# is this Wheelhouse's, so every seat and human there counts, a dropped one too; the personal store holds
# other Wheelhouses' as well, so only this one's seats and humans count there.
if [ "$cmd" = unmoved ]; then
  if [ "$backend" != ynm ]; then echo '[]'; exit 0; fi
  need ynm
  need_name
  roster="$wroot/$WL_ROSTER_REL"
  seats=$({
    jq -r '.name // empty' "$wroot/.agents/harness/plugin.json" 2>/dev/null
    [ ! -f "$roster" ] || jq -r '.seats[].command' "$roster" 2>/dev/null
    for h in "$wroot"/harnesses/*/; do [ ! -d "$h" ] || basename "$h"; done
  } | sort -u | jq -R . | jq -sc .)
  humans=$([ ! -f "$roster" ] || jq -c '[(.humans // [])[].command]' "$roster" 2>/dev/null)
  # Joined on stdin, as recall's hits are below: the report grows with the namespaces.
  found=""
  for old in seat human roadmap "$wname"; do
    case "$old" in
      seat | human) new=$(wl_namespace "$wname" "$old" x) new=${new%/x} ;;
      roadmap) new=$(wl_namespace "$wname" roadmap) ;;
      *) new=$(wl_namespace "$wname" shared) ;;
    esac
    [ "$old" != wheelhouse ] || continue
    wl_capture limited "$WL_YNM_SECS" ynm move "$old" "$new" --merge --json ||
      die 3 "ynm move (a dry run, ynm 0.8.1 or later) failed: $WL_ERR"
    part=$(jq -c --arg old "$old" --argjson seats "$seats" --argjson humans "${humans:-[]}" '
      [.mounts[] | .level as $level | .namespaces[] | . + {level: $level}
        | select($level != "personal" or ($old != "seat" and $old != "human")
            or ((.from | split("/")[1]) as $n | (if $old == "seat" then $seats else $humans end) | index($n)))]' <<<"$WL_OUT") ||
      die 3 "ynm move printed no readable report: $(head -c 300 <<<"$WL_OUT")"
    found+="$part"$'\n'
  done
  jq -sc 'add // [] | group_by([.from, .to]) | map({from: .[0].from, to: .[0].to,
    project: ([.[] | select(.level != "personal") | .memories] | add // 0),
    personal: ([.[] | select(.level == "personal") | .memories] | add // 0)})' <<<"$found"
  exit 0
fi
[ "$roadmap" = 0 ] || die 1 "--roadmap goes with namespace only"

# ---------------------------------------------------------------- forget
if [ "$cmd" = forget ]; then
  [ -n "$id" ] || die 1 "forget needs --id"
  [ -n "$reason" ] || die 1 "forget needs --reason"
  if [ "$backend" = ynm ]; then
    need ynm
    wl_capture limited "$WL_YNM_WRITE_SECS" ynm forget --memory-id "$id" --reason "$reason" || die 3 "ynm forget failed: $WL_ERR"
  else
    need bd
    wl_capture limited "$WL_BD_SECS" bd forget -- "$id" || die 3 "bd forget failed: $WL_ERR"
  fi
  jq -nc --arg id "$id" --arg b "$backend" '{forgotten: $id, backend: $b}'
  exit 0
fi

# ---------------------------------------------------------------- remember
if [ "$cmd" = remember ]; then
  [ -n "$actor" ] || die 1 "remember needs --actor"
  [ -n "$kind" ] || die 1 "remember needs --kind"
  wl_valid_command "$actor" || die 1 "--actor must be a command name (lowercase letters, digits, -)"
  [ "$havetext" = 1 ] || die 1 "remember needs --text"
  [ "$text" != - ] || text=$(cat)
  [ -n "$text" ] || die 1 "remember needs non-empty text"
  scope_args
  [ "$kind" != close-note ] || [ -n "$bead" ] || die 1 "close-note needs --bead <id>"
  [ "$kind" != event ] || [ -n "$bead" ] || die 1 "event needs --bead <id>"
  marker=""
  if [ "$kind" = identity ] || [ "$kind" = handoff ]; then
    # jq counts characters; ${#text} counts bytes in a C locale.
    len=$(jq -n --arg t "$text" '$t | length') || die 3 "jq could not count the text"
    if [ "$kind" = identity ]; then
      [ "$len" -le "$IDENTITY_MAX" ] ||
        die 1 "identity is $len characters, $((len - IDENTITY_MAX)) over the limit of $IDENTITY_MAX: not saved. Cut it and send it again."
    else
      marker=".wheelhouse/memory-limits/$seat"
      if [ "$len" -gt "$HANDOFF_MAX" ] && [ -z "$(find "$marker" -mmin -60 2>/dev/null)" ]; then
        # If the refusal cannot be noted, the resend would be refused too: save it instead.
        if mkdir -p "${marker%/*}" 2>/dev/null && { echo '*' >"${marker%/*}/.gitignore"; } 2>/dev/null && { echo "$len" >"$marker"; } 2>/dev/null; then
          die 1 "handoff is $len characters, $((len - HANDOFF_MAX)) over the limit of $HANDOFF_MAX: not saved yet. Cut it and send it again; the next one is saved whatever its length."
        fi
      fi
    fi
  fi
  if [ "$kind" = fact ]; then
    [ -n "$slug" ] || slug=$(printf '%s' "$text" | head -1 | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-' | sed 's/--*/-/g; s/^-//; s/-$//' | cut -c1-40 | sed 's/-$//')
    [ -n "$slug" ] || die 1 "fact needs --slug"
    valid_slug "$slug" || die 1 "--slug must be lowercase letters, digits, . _ -"
  fi

  if [ "$backend" = ynm ]; then
    need ynm
    need_name
    ns="" subj="" tag="$kind" type=episodic level=distributed
    case "$kind" in
      identity) ns=$(wl_namespace "$wname" seat "$seat") subj="seat:$seat" type=semantic ;;
      birth | handoff | kudos | report | delegation) ns=$(wl_namespace "$wname" seat "$seat") subj="seat:$seat" ;;
      close-note) ns=$(wl_namespace "$wname" seat "$seat") subj="$bead" ;;
      note) ns=$(wl_namespace "$wname" human "$human") subj="human:$human" tag=inbox; text="From $actor: $text" ;;
      fact) ns=$(wl_namespace "$wname" shared) type=semantic; subj="${slug}" ;;
      event) ns=$(wl_namespace "$wname" shared) subj="$bead" ;;
    esac
    data=$(jq -nc --arg k "$kind" --arg by "$actor" --arg bead "$bead" '{kind: $k, by: $by} + (if $bead == "" then {} else {bead: $bead} end)')
    args=(--type "$type" --level "$level" --subject "$subj" --tags "$tag" --data "$data" --json)
    args+=(--namespace "$ns")
    WL_OUT=""
    legacy=""
    if [ "$kind" = identity ]; then
      # Rewritten by superseding the identity already there, then pinned so it is always in front of the seat.
      old=$(limited "$WL_YNM_SECS" ynm recall --namespace "$ns" --subject "$subj" --tags identity --limit 1 --json 2>/dev/null | jq -r '.[0].memoryId // empty' 2>/dev/null)
      if [ -n "$old" ]; then
        wl_capture limited "$WL_YNM_WRITE_SECS" ynm supersede --memory-id "$old" --content "$text" --subject "$subj" --tags identity --data "$data" --json ||
          die 3 "ynm supersede failed: $WL_ERR"
      else
        # An identity still under the old name is replaced by one under the new: the session start
        # loads only new names, and two pinned identities would meet when the old one moves.
        legacy=$(limited "$WL_YNM_SECS" ynm recall --level distributed --namespace "$(wl_old_namespace "$wname" seat "$seat")" --subject "$subj" --tags identity --limit 1 --json 2>/dev/null | jq -r '.[0].memoryId // empty' 2>/dev/null)
      fi
    fi
    if [ -z "$WL_OUT" ]; then
      wl_capture limited "$WL_YNM_WRITE_SECS" ynm remember "${args[@]}" --content "$text" || die 3 "ynm remember failed: $WL_ERR"
    fi
    memid=$(jq -r '.memoryId // .id // empty' <<<"$WL_OUT" 2>/dev/null)
    [ -n "$memid" ] || memid=$(grep -oE '[0-9A-Z]{26}' <<<"$WL_OUT" | head -1)
    [ -n "$memid" ] || die 3 "ynm remember printed no memory id: $(head -c 300 <<<"$WL_OUT")"
    if [ "$kind" = identity ]; then
      wl_capture limited "$WL_YNM_WRITE_SECS" ynm pin "$memid" || die 3 "ynm pin failed: $WL_ERR"
      if [ -n "$legacy" ]; then
        wl_capture limited "$WL_YNM_WRITE_SECS" ynm forget --memory-id "$legacy" --reason "replaced by $memid under $ns" ||
          die 3 "ynm forget of the identity under the old name failed: $WL_ERR"
      fi
    fi
  else
    need bd
    case "$kind" in
      identity | birth | handoff) key="seat/$seat/$kind" ;;
      kudos) key=$(free_key "seat/$seat/kudos/" "$(safe "$actor")") ;;
      report) key=$(free_key "seat/$seat/report/" "$(safe "$actor")") ;;
      delegation) key=$(free_key "seat/$seat/delegation/" "$(safe "$actor")") ;;
      close-note) key=$(free_key "seat/$seat/close-note/" "$(safe "$bead")") ;;
      note) key=$(free_key "human/$human/note/" "$(safe "$actor")") ;;
      fact) key="wheelhouse/$slug" ;;
      event) key=$(free_key "event/" "$(safe "$bead")") ;;
    esac
    wl_capture limited "$WL_BD_SECS" env BEADS_ACTOR="$actor" bd remember --actor "$actor" --key "$key" -- "$text" ||
      die 3 "bd remember failed: $WL_ERR"
    memid="$key"
  fi
  [ -z "$marker" ] || rm -f "$marker"
  jq -nc --arg id "$memid" --arg kind "$kind" --arg b "$backend" '{id: $id, kind: $kind, backend: $b}'
  exit 0
fi

# ---------------------------------------------------------------- recall
scope_args
[ "$shared" = 1 ] || [ -n "$seat$human" ] || die 1 "recall needs --seat, --human or --shared"
[[ "$limit" =~ ^[0-9]+$ ]] || die 1 "--limit must be a number"
if [ -n "$kind" ]; then
  if [ "$shared" = 1 ] && [ "$kind" != fact ] && [ "$kind" != event ]; then die 1 "--shared reads facts and events only"; fi
  if [ -n "$seat" ] && ! seat_kind "$kind"; then die 1 "$kind is not a seat's: use --human or --shared"; fi
  if [ -n "$human" ] && [ "$kind" != note ]; then die 1 "$kind is not a human's: use --seat or --shared"; fi
fi

# jq: ynm hits to the common shape. ynm recall appends a memory's string data values to its content
# as a last line ("<kind> <by> [<bead>]", the --data remember writes), so that line is stripped.
ynm_shape='[ .[] | (.tags // []) as $t
  | (if ($t | index("inbox")) then "note"
     else ([$t[] | select(. == "identity" or . == "birth" or . == "handoff" or . == "kudos" or . == "close-note" or . == "report" or . == "delegation" or . == "fact" or . == "event")][0] // null) end) as $k
  | ((.data // {}) | [to_entries[] | .value | select(type == "string")] | join(" ")) as $tail
  | ((.content // "") | if $tail != "" and endswith("\n" + $tail) then .[0:(length - ($tail | length) - 1)] else . end) as $c
  | (if $k == "note" then ($c | capture("^From (?<by>[^:]+): (?<rest>.*)$"; "s") // null) else null end) as $n
  | {id: .memoryId, kind: $k,
     text: (if $n then $n.rest else $c end),
     at: .updatedAt,
     by: (.data.by // (if $n then $n.by else null end)),
     bead: (.data.bead // (if $k == "close-note" or $k == "event" or $k == "report" then ([.subject] + $t | map(select(. != null and . != "close-note" and test("^[a-z][a-z0-9]*-[a-z0-9]+(\\.[0-9]+)*$")))[0]) else null end))}
    + (if (.namespace // "") | (test("^(seat|human)/") or ($w != "" and (. == $w or startswith($w + "/"))))
       then {legacy: true} else {} end) ]'

if [ "$backend" = ynm ]; then
  need ynm
  args=(--limit 200 --json)
  case "$kind" in
    "") ;;
    note) args+=(--tags inbox) ;;
    *) args+=(--tags "$kind") ;;
  esac
  need_name
  # The new namespace, then where the same notes were before: a seat's or a human's old name, and for
  # shared facts and events their old name (the Wheelhouse's alone) and "common", where a save with no
  # namespace went. The old ones are read from distributed stores only: a personal note there may be
  # another Wheelhouse's. A Wheelhouse named "wheelhouse" has no old shared name to read: it would
  # match every Wheelhouse's notes.
  if [ -n "$seat" ]; then
    new=$(wl_namespace "$wname" seat "$seat") old=("$(wl_old_namespace "$wname" seat "$seat")")
  elif [ -n "$human" ]; then
    new=$(wl_namespace "$wname" human "$human") old=("$(wl_old_namespace "$wname" human "$human")")
  else
    new=$(wl_namespace "$wname" shared) old=(common)
    [ "$wname" = wheelhouse ] || old+=("$(wl_old_namespace "$wname" shared)")
    [ -n "$kind" ] || args+=(--tags fact)
    args+=(--level distributed)
  fi
  # Gathered as text and joined on stdin: one argument may not pass 131072 bytes on Linux (assistants #544).
  hits=""
  for ns in "$new" "${old[@]}"; do
    extra=()
    [ "$ns" = "$new" ] || [ "$shared" = 1 ] || extra=(--level distributed)
    wl_capture limited "$WL_YNM_SECS" ynm recall "${args[@]}" --namespace "$ns" ${extra[@]+"${extra[@]}"} || die 3 "ynm recall failed: $WL_ERR"
    jq -e 'type == "array"' <<<"$WL_OUT" >/dev/null 2>&1 || die 3 "ynm recall printed no readable list: $(head -c 300 <<<"$WL_OUT")"
    hits+="$WL_OUT"$'\n'
  done
  WL_OUT=$(jq -sc 'add // []' <<<"$hits") || die 3 "ynm recall output could not be read"
  # Each hit is kept only if its kind fits the scope (a shared search must not return seat memories,
  # and without --kind it gives facts alone: events are asked for).
  jq -c --arg w "$([ "$shared" = 1 ] && [ "$wname" != wheelhouse ] && echo "$wname")" --argjson n "$limit" --arg scope "$([ "$shared" = 1 ] && echo shared || echo own)" --arg want "${kind:-fact}" \
    "$ynm_shape | map(select(.kind != null and (\$scope != \"shared\" or .kind == \$want))) | sort_by(.at // \"\") | reverse | .[:\$n]" <<<"$WL_OUT" ||
    die 3 "ynm recall output could not be read"
else
  need bd
  wl_capture limited "$WL_BD_SECS" bd --readonly memories --json || die 3 "bd memories failed: $WL_ERR"
  if [ -n "$seat" ]; then prefix="seat/$seat/"; elif [ -n "$human" ]; then prefix="human/$human/"
  elif [ "$kind" = event ]; then prefix="event/"; else prefix="wheelhouse/"; fi
  jq -c --arg prefix "$prefix" --arg kind "$kind" --argjson n "$limit" '
    def stampiso: "\(.[0:4])-\(.[4:6])-\(.[6:8])T\(.[9:11]):\(.[11:13]):\(.[13:15])Z";
    if type != "object" then error("bd memories printed no memory map") else . end
    | to_entries
    | map(select(.key != "schema_version" and (.key | startswith($prefix)) and (.value | type == "string")))
    | map(
        (.key | ltrimstr($prefix)) as $rest
        | (if $prefix | startswith("wheelhouse/") then {kind: "fact", tail: ""}
           elif $prefix == "event/" then {kind: "event", tail: $rest}
           else ($rest | split("/")) as $p | {kind: $p[0], tail: ($p[1:] | join("/"))} end) as $k
        | ($k.tail | capture("^(?<st>[0-9]{8}T[0-9]{6}Z)-(?<who>.*)$")? // null) as $m
        | {id: .key, kind: $k.kind, text: .value,
           at: ($m | if . then .st | stampiso else null end),
           by: (if $k.kind == "kudos" or $k.kind == "note" then ($m.who // null)
                elif $k.kind == "fact" or $k.kind == "event" then null
                else ($prefix | ltrimstr("seat/") | rtrimstr("/")) end),
           bead: (if $k.kind == "close-note" or $k.kind == "event" then ($m.who // null) else null end)})
    | map(select($kind == "" or .kind == $kind))
    | sort_by(.at // "") | reverse | .[:$n]' <<<"$WL_OUT" || die 3 "bd memories output could not be read"
fi
