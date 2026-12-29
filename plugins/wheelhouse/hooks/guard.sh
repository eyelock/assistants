#!/usr/bin/env bash
# guard.sh: the Wheelhouse's guard dispatcher, the plugin's before_tool hook (assistants #308).
#
# Reads one tool call as JSON on stdin (Claude Code's PreToolUse payload), runs each guard over it
# and stops at the first that objects. Each message says what to do instead. Plain bash and jq.
#
# Self-contained on purpose: ynh copies only the one file named by a hook command, so this script
# cannot source wheelhouse-lib.sh (S0, ynw-7m4zl, answer 4). It reads wheelhouse.json itself, with
# the same defaults as wl_conf, and keeps its own time limit for the outside calls it makes.
#
# Modes (wheelhouse.json "guards": {"mode", "overrides"}):
#   block  the hook exits 2: the call does not run, the message goes to stderr, the seat reads it.
#   log    the call runs; each message is printed and one line for each sub-command a guard objects to is
#          appended to the guard log: "<UTC time> <seat> <guard> <sub-command> | rule: <the rule that matched>"
#          in <Wheelhouse root>/.wheelhouse/guard.log ($WHEELHOUSE_GUARD_LOG overrides the path). A compound
#          call (; | & && || ( ) ` or a newline) is judged one sub-command at a time, so its line names the one
#          that matched. A call no guard objects to is logged too, as "<UTC time> <seat> inward <command>", so
#          the log shows it was judged (the guard-log sensor does not report those lines).
# A missing or unreadable wheelhouse.json means block, unless there is no seat and no root at all
# (nothing says it is a Wheelhouse session): that prints the message and runs, and writes a log line only
# when $WHEELHOUSE_GUARD_LOG names a file (there is no root to hold a guard.log). The log is bounded: past
# $WHEELHOUSE_GUARD_LOG_MAX bytes (default 1 MiB) it moves to guard.log.1. Here-document body lines are
# never read as commands. Blocks only for a call a guard objects to: a
# guard never blocks a call it has no opinion on. Guards read a command line, so a command wrapped
# in a script or in `bash -c` passes: they catch mistakes, they are not a security boundary.
#
# Where it learns what it needs (S0): the seat (the actor of a logged call) from the seat's own harness: the
# folder this script was installed in (.snapshots/local--<seat>/ or harnesses/<seat>/), and only then the "seat" entry of $YNH_LABELS, which a delegate inherits from the seat
# that delegated to it (ynw-wycpz); the Wheelhouse
# root from $WHEELHOUSE_ROOT, else `ynh info local/<seat>`: the nearest folder at or above the harness's
# path that holds wheelhouse.json or .beads (the desk's harness is the root itself, a seat's is
# harnesses/<seat>), else two levels above it, else the session's directory if it holds wheelhouse.json. Not in ynh, or with no jq: it allows and says so.
#
# Guards, one function each, named guard_<name> (the name wheelhouse.json overrides use):
#   shared-checkout  a shared checkout is never switched, committed in, reset, stashed in, pulled into,
#                    merged into, rebased, cherry-picked into, reverted in or cleaned, and no local branch
#                    without the seat's prefix is created in its repository (branch, worktree add -b, fetch).
#   outward          a seat never merges, releases or publishes (except a merge that a standing order in
#                    force covers, assistants #565: standing-orders.json on origin/main; the order is named): gh pr merge, gh release create, a git push of
#                    a tag, of a branch in wheelhouse.json "protected_branches" (also --all and --mirror, and a
#                    bare push from such a branch), npm/pnpm/yarn/cargo/uv/poetry publish, twine upload and
#                    gem push; and the GitHub MCP tools merge_pull_request, and push_files, create_or_update_file
#                    and delete_file to a protected branch (the tool name may carry any plugin_<harness>_ prefix).
#                    A refspec naming HEAD or @ is read as the current branch, and a bare name that is a local tag is a tag. A push to the seat's own
#                    branch runs (assistants #309). Also a `git remote` or `git config` command that changes where
#                    the Wheelhouse's origin leads, since standing orders are read from there.
#   pr               a pull request is opened only with open-pr.sh (`gh pr create` is refused), and a body posted by
#                    `gh pr comment`, `gh pr review`, `gh issue comment` or the GitHub MCP tools create_pull_request,
#                    add_issue_comment and create_pull_request_review starts with the seat's byline, `**<Name>** · ...`,
#                    on its own first line (an inline body or one read from --body-file). A body that is not known
#                    (a pipe, a variable, a command substitution other than a heredoc) is not checked; a body file named by a variable is refused.
#   force            bd close or bd update with --force (-f, --force=<value>) is refused unless an entry of
#                    wheelhouse.json "sanctioned_force" names the seat (its who: the command, roster group or
#                    role) and its via is that bd call (same subcommand and the flags with values it gives); a via
#                    naming a script (inbox.sh close, wake.sh --force) allows no raw bd call (assistants #310).
#   work-graph       bd remember and bd prime are refused; a bd command that writes (bd sql only for a query that
#                    does not start with select, show, describe or explain, or holds a second statement; dep unless tree, list or cycles; label, provenance, vc and dolt
#                    only for their writing second word) needs --actor, or an inline
#                    BEADS_ACTOR=<seat> (an exported one is not read), and it must be the seat.
# Quoted text is one word to force and work-graph, never read as a flag.
# shellcheck disable=SC2329  # the guards and their helpers are called through judge, by name
set -uo pipefail

[ "${1:-}" != "--help" ] || { sed -n 2,3p "$0"; exit 0; }

SECS=${WHEELHOUSE_GUARD_SECS:-10}

# Outside calls (ynh, git) give up after SECS seconds: perl's alarm, as macOS has no timeout.
limited() {
  if command -v perl >/dev/null 2>&1; then
    perl -e 'my $s = shift; my $p = fork; if (!$p) { exec @ARGV; exit 127 }
      $SIG{ALRM} = sub { kill "KILL", $p; waitpid($p, 0); exit 142 };
      alarm $s; waitpid($p, 0); exit(($? & 127) ? 128 + ($? & 127) : $? >> 8)' -- "$SECS" "$@"
  else
    "$@"
  fi
}

command -v jq >/dev/null 2>&1 || { echo "guard.sh: jq is not installed, so the Wheelhouse's guards did not run" >&2; exit 0; }

payload=$(cat)
tool=$(jq -r '.tool_name // ""' <<<"$payload" 2>/dev/null) || exit 0
cmd=$(jq -r '.tool_input.command // ""' <<<"$payload" 2>/dev/null)
file=$(jq -r '.tool_input.file_path // ""' <<<"$payload" 2>/dev/null)
cwd=$(jq -r '.cwd // ""' <<<"$payload" 2>/dev/null)
[ -n "$cwd" ] || cwd=$PWD

# The seat that acts: the one whose harness runs this call, never the one that delegated to it.
seat=""
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd -P)
case "$here/" in
  */.snapshots/local--*) seat=${here#*/.snapshots/local--}; seat=${seat%%/*} ;;
  */harnesses/*) seat=${here#*/harnesses/}; seat=${seat%%/*} ;;
esac
if [ -z "$seat" ]; then
  case ",${YNH_LABELS:-}," in *,seat:*) seat=${YNH_LABELS#*seat:}; seat=${seat%%,*} ;; esac
fi

# The Wheelhouse root.
root=${WHEELHOUSE_ROOT:-}
if [ -z "$root" ] && [ -n "$seat" ] && command -v ynh >/dev/null 2>&1; then
  hp=$(limited ynh info "local/$seat" --format json 2>/dev/null | jq -r '.harness.path // ""' 2>/dev/null)
  if [ -n "$hp" ] && hp=$(cd "$hp" 2>/dev/null && pwd -P); then
    d=$hp
    while [ "$d" != / ] && [ ! -f "$d/wheelhouse.json" ] && [ ! -d "$d/.beads" ]; do d=$(dirname "$d"); done
    if [ "$d" != / ]; then root=$d; else root=$(cd "$hp/../.." 2>/dev/null && pwd -P); fi
  fi
fi
[ -n "$root" ] || { [ -f "$cwd/wheelhouse.json" ] && root=$cwd; }

# wheelhouse.json: the mode, the overrides and the shared checkouts, as wl_conf reads them.
conf_ok=0 mode=block overrides='{}' shared=() protected=() sanctioned='[]'
if [ -n "$root" ] && [ -f "$root/wheelhouse.json" ]; then
  if conf=$(jq -c 'if type == "object" then {mode: (.guards.mode // "block"), overrides: (.guards.overrides // {}), shared: (.shared_checkouts // []), protected: (.protected_branches // []), sanctioned: (.sanctioned_force // [])} else error("x") end' "$root/wheelhouse.json" 2>/dev/null) &&
    jq -e '(.mode | IN("block","log")) and (.overrides | type == "object") and (.shared | type == "array") and (.protected | type == "array") and (.sanctioned | type == "array")' <<<"$conf" >/dev/null 2>&1; then
    conf_ok=1
    mode=$(jq -r .mode <<<"$conf"); overrides=$(jq -c .overrides <<<"$conf")
    while IFS= read -r s; do [ -z "$s" ] || shared+=("$s"); done < <(jq -r '.shared[] | strings' <<<"$conf")
    while IFS= read -r s; do [ -z "$s" ] || protected+=("$s"); done < <(jq -r '.protected[] | strings' <<<"$conf")
    sanctioned=$(jq -c .sanctioned <<<"$conf")
  fi
elif [ -n "$root" ]; then
  conf_ok=1  # no file: every default
fi

# A directory as an absolute path, symlinks resolved; a path that does not exist is joined lexically.
norm() {
  local p=$1 base=${2:-$cwd} head tail
  # shellcheck disable=SC2088  # a literal ~ argument, which the shell has not expanded
  case "$p" in "~") p=$HOME ;; "~/"*) p=$HOME/${p#"~/"} ;; esac
  case "$p" in /*) ;; *) p=$base/$p ;; esac
  if [ -d "$p" ]; then (cd "$p" && pwd -P); return; fi
  head=$(dirname "$p"); tail=$(basename "$p")
  if [ -d "$head" ]; then printf '%s/%s\n' "$(cd "$head" && pwd -P)" "$tail"; else printf '%s\n' "$p"; fi
}

shared_abs=()
if [ -n "$root" ]; then
  for s in ${shared[@]+"${shared[@]}"}; do shared_abs+=("$(norm "$s" "$root")"); done
fi

# is_shared PATH: PATH is a shared checkout or inside one.
is_shared() {
  local p=$1 s
  for s in ${shared_abs[@]+"${shared_abs[@]}"}; do
    case "$p" in "$s" | "$s"/*) return 0 ;; esac
  done
  return 1
}

# repo_shared DIR [GITDIR]: the repository has a shared checkout as its main one (DIR may be a worktree of it).
repo_shared() {
  local common
  common=$(repo_common "$1" "${2:-}") || return 1
  is_shared "$(dirname "$common")"
}

# is_arith LINE I: the "$((" or "((" at I closes with an adjacent "))" and runs no command, so it is
# arithmetic and not a command substitution or subshell that opens with a subshell.
is_arith() {
  local line=$1 i=$2 n=${#1} d=2 c q=""
  [ "${line:i:1}" != '$' ] || i=$((i + 1))
  for ((i += 2; i < n; i++)); do
    c=${line:i:1}
    if [ "$q" != "'" ]; then
      [ "$c" != '`' ] || return 1
      [ "${line:i:2}" != "\$(" ] || [ "${line:i:3}" = "\$((" ] || return 1
    fi
    if [ -n "$q" ]; then [ "$c" != "$q" ] || q=""; continue; fi
    case "$c" in
      "'" | '"') q=$c ;;
      "(") d=$((d + 1)) ;;
      ")") d=$((d - 1))
        if [ "$d" = 1 ]; then [ "${line:i+1:1}" = ")" ]; return; fi ;;
    esac
  done
  return 1
}

# split_cmd: the command line as one simple command per line, normalised for every guard that reads it.
# A backslash-newline is removed, as the shell removes it (not in single quotes or a comment). A redirect is
# set off as its own word, marked $'\035', so its & or | never ends the command. $'\036' marks where a comment
# starts and $'\034' a command or process substitution, whose words cannot be read.
# ; | & ( ) ` and a newline end a
# command only outside quotes, so a quoted sentence that mentions a git command is not read as one. A
# backslash escapes the next character outside quotes and inside double quotes, never inside single quotes.
split_cmd() {
  local line=$1 out="" c q="" i n=${#1} opens=() j k tag dash body bl ad eq from comment=0 escout=-1 last bq=0
  for ((i = 0; i < n; i++)); do
    c=${line:i:1}
    # A comment opens no quote, arithmetic or here-document; its separators still split, so nothing is hidden.
    if [ "$comment" = 1 ] && [ "$c" != $'\n' ]; then
      case "$c" in ';' | '|' | '&' | '(' | ')' | '`') out+=$'\n' ;; *) out+=$c ;; esac
      continue
    fi
    if [ -n "$q" ]; then
      if [ "$c" = "\\" ] && [ "$q" = '"' ]; then  # a backslash in double quotes escapes the next character; in single quotes it is literal
        i=$((i + 1))
        [ "${line:i:1}" != $'\n' ] || continue
        out+=$c; c=${line:i:1}
      else
        [ "$c" != "$q" ] || q=""
      fi
      [ "$c" != $'\n' ] || c=" "
      out+=$c
      continue
    fi
    case "$c" in
      \\) i=$((i + 1))
        [ "${line:i:1}" != $'\n' ] || continue
        out+=$c${line:i:1}; escout=${#out} ;;
      "'" | '"') q=$c; out+=$c ;;
      '#')  # a comment only at the start of a word
        if [ -z "$out" ] || { [ "$escout" != "${#out}" ] && [[ "${out: -1}" == [[:space:]\;\|\&\(\)\<\>] ]]; }; then
          comment=1; out+=$'\036'
        fi
        out+=$c ;;
      '$' | '(')
        # Arithmetic ($((a<<b)), or (( a<<b )) opening a command): copy it whole, so a shift is never read
        # as a here-document opener and its parentheses never split the command.
        if { [ "${line:i:3}" = "\$((" ] || { [ "$c" = "(" ] && [ "${line:i:2}" = "((" ] && [[ "$out" =~ (^|$'\n')[[:space:]]*$ ]]; }; } &&
          is_arith "$line" "$i"; then
          [ "$c" != '$' ] || { out+=$c; i=$((i + 1)); }
          out+="(("; i=$((i + 2)); ad=2
          while [ "$i" -lt "$n" ] && [ "$ad" -gt 0 ]; do
            c=${line:i:1}
            case "$c" in "(") ad=$((ad + 1)) ;; ")") ad=$((ad - 1)) ;; esac
            out+=$c; i=$((i + 1))
          done
          i=$((i - 1))
        elif [ "$c" = "(" ]; then
          last=""; [ "$escout" = "${#out}" ] || last=${out: -1}
          case "$last" in '$' | '<' | '>') out+=$'\034' ;; esac
          out+=$'\n'
        else out+=$c; fi ;;
      '>')
        redirect_mark
        out+=$c
        case "${line:i+1:1}" in '>' | '&' | '|') i=$((i + 1)); out+=${line:i:1} ;; esac ;;
      '<')
        # A here-document opener (<<WORD, <<-WORD, <<'WORD'; not <<<): note the delimiter, so its body
        # lines are skipped at the next newline and never read as commands.
        redirect_mark
        out+=$c
        case "${line:i+1:1}" in '&' | '>') out+=${line:i+1:1}; i=$((i + 1)); continue ;; esac
        if [ "${line:i:3}" = "<<<" ]; then  # a here-string: all three '<' are consumed, none opens a here-document
          out+="<<"; i=$((i + 2))
        elif [ "${line:i:2}" = "<<" ]; then
          j=$((i + 2)); dash=0
          [ "${line:j:1}" != "-" ] || { dash=1; j=$((j + 1)); }
          while [ "${line:j:1}" = " " ]; do j=$((j + 1)); done
          # The delimiter is one shell word, quoted or not ('E F' keeps its space).
          tag="" eq=""
          for (( ; j < n; j++)); do
            c=${line:j:1}
            if [ -n "$eq" ]; then
              if [ "$c" = "$eq" ]; then eq=""; else tag+=$c; fi
              continue
            fi
            case "$c" in
              "'" | '"') eq=$c ;;
              \\) j=$((j + 1)); tag+=${line:j:1} ;;
              [[:space:]] | ';' | '|' | '&' | '(' | ')' | '<' | '>') break ;;
              *) tag+=$c ;;
            esac
          done
          if [ -n "$tag" ]; then opens+=("$dash:$tag"); fi
        fi ;;
      $'\n')
        out+=$'\n' comment=0
        for k in ${opens[@]+"${opens[@]}"}; do
          dash=${k%%:*}; tag=${k#*:} from=$i
          while [ "$i" -lt "$n" ]; do
            body=${line:i+1}; bl=${body%%$'\n'*}
            if [ "$bl" = "$body" ]; then i=$n; else i=$((i + ${#bl} + 1)); fi
            [ "$dash" = 0 ] || bl=${bl#"${bl%%[!$'\t']*}"}
            [ "$bl" != "$tag" ] || continue 2
          done
          i=$from  # no end line: judge the lines rather than hide them
          break
        done
        opens=() ;;
      '&') if [ "${line:i+1:1}" = ">" ]; then  # &> and &>>
          redirect_mark; out+="&>"; i=$((i + 1))
          [ "${line:i+1:1}" != ">" ] || { out+=">"; i=$((i + 1)); }
        else out+=$'\n'; fi ;;
      '`') out+=$'\034\n'; [ "$bq" = 1 ] && { out+=$'\034'; bq=0; } || bq=1 ;;
      ';' | '|' | ')') out+=$'\n' ;;
      *) out+=$c ;;
    esac
  done
  printf '%s\n' "$out"
}

# redirect_mark: split_cmd's, before a redirect operator: a new word (digits before it are its descriptor) and
# the $'\035' that tells an operator from a quoted or escaped < or >.
redirect_mark() {
  [[ "$out" =~ (^|[[:space:]])[0-9]*$ ]] && [ "$escout" != "${#out}" ] || out+=" "
  out+=$'\035'
}

# words_of SEG: one of split_cmd's lines as the words the command gets, in A (AQ[i]=1: had a quoted part),
# redirects and their targets left out. ACOM is the index in A where a comment starts, or -1; its words stay,
# so a guard that only refuses still reads them.
words_of() {
  local i w q skip=0 re=$'^[0-9]*\035[<>&|]*(.*)$'
  tokenize "${1//$'\034'/}"
  A=() AQ=() ACOM=-1
  for ((i = 0; i < ${#W[@]}; i++)); do
    w=${W[$i]} q=${QD[$i]}
    case "$w" in $'\036'*) [ "$ACOM" -ge 0 ] || ACOM=${#A[@]}; w=${w#?} ;; esac
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    if [[ $w =~ $re ]]; then [ -n "${BASH_REMATCH[1]}" ] || [ "$q" = 1 ] || skip=1; continue; fi
    A+=("$w") AQ+=("$q")
  done
}

# cmd_start: sets CS to the index in A of the program run, past assignments, wrappers and shell keywords.
cmd_start() {
  local wrapped=0
  for ((CS = 0; CS < ${#A[@]}; CS++)); do
    case "${A[$CS]##*/}" in
      env | command | exec | sudo | time | nohup | nice) wrapped=1 ;;
      then | do | else | elif | if | while | until | '!' | '{') ;;
      -*) [ "$wrapped" = 1 ] || break ;;
      *) [[ ${A[$CS]} == *=* ]] || break ;;
    esac
  done
}

# git_parse AT DIR: reads git's global options, A[AT] being git, run from DIR. Sets GI (the subcommand's index),
# GDIR (where it runs), GGD and GWT (--git-dir and --work-tree, or their variables, else empty), GWIDE=1 when a
# GIT_CONFIG* variable chooses the config, and GBAD to what is not recognised.
git_parse() {
  local at=$1 j o v
  GDIR=$2 GGD="" GWT="" GBAD="" GWIDE=0
  for ((j = 0; j < at; j++)); do
    case "${A[$j]}" in
      GIT_DIR=* | GIT_COMMON_DIR=*) GGD=${A[$j]#*=} ;;
      GIT_WORK_TREE=*) GWT=${A[$j]#*=} ;;
      GIT_CONFIG*=*) GWIDE=1 ;;
    esac
  done
  for ((GI = at + 1; GI < ${#A[@]}; GI++)); do
    o=${A[$GI]} v=${A[$((GI + 1))]:-}
    case "$o" in
      -C) GI=$((GI + 1)); GDIR=$(norm "$v" "$GDIR") ;;
      -c | --config-env) GI=$((GI + 1))
        case "$v" in [Aa][Ll][Ii][Aa][Ss].* | *[\$\`]*) GBAD="$o $v" ;; esac ;;
      --config-env=[Aa][Ll][Ii][Aa][Ss].*) GBAD=$o ;;
      --git-dir) GI=$((GI + 1)); GGD=$v ;;
      --git-dir=*) GGD=${o#*=} ;;
      --work-tree) GI=$((GI + 1)); GWT=$v ;;
      --work-tree=*) GWT=${o#*=} ;;
      --namespace | --super-prefix | --attr-source) GI=$((GI + 1)) ;;
      --namespace=* | --super-prefix=* | --attr-source=* | --exec-path=* | --list-cmds=* | --config-env=*) ;;
      -p | -P | --paginate | --no-pager | --no-replace-objects | --no-lazy-fetch | --no-optional-locks | --no-advice) ;;
      --bare | --literal-pathspecs | --glob-pathspecs | --noglob-pathspecs | --icase-pathspecs) ;;
      -v | -h | --version | --help | --exec-path | --html-path | --man-path | --info-path) ;;
      -*) GBAD=$o ;;
      *) break ;;
    esac
  done
  [ -z "$GGD" ] || GGD=$(norm "$GGD" "$GDIR")
  [ -z "$GWT" ] || GWT=$(norm "$GWT" "$GDIR")
}

# repo_common DIR [GITDIR]: the .git directory the repository and all its worktrees share.
repo_common() {
  if [ -n "${2:-}" ]; then limited git --git-dir="$2" rev-parse --path-format=absolute --git-common-dir 2>/dev/null
  else limited git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; fi
}

# A guard objects: its name, then what to do instead. Also notes the sub-command it objects to (seg, the guard's
# own variable, as bash scopes it dynamically; the file or tool name for a call that is not a command line) and,
# for the shared-checkout guard, the directory a `cd` had reached, so the sub-commands after it are judged there.
SUB="" SUBRAW="" SUBCUR="" SUBPOS=0
refuse() {
  REASON=$2; GUARD=$1; SUBPOS=${segn:-0}
  if [ "$tool" = Bash ]; then SUBRAW=$seg; else SUBRAW="$tool ${file:-}"; fi
  SUBRAW=${SUBRAW//[$'\034\035\036']/}
  SUB=$(tr -s ' \t\n' ' ' <<<"$SUBRAW"); SUB=${SUB# }; SUB=${SUB% }
  SUBCUR=""; [ "$1" != shared-checkout ] || SUBCUR=${cur:-}
}

# cd_target AT: where the `cd` or `pushd` at A[AT] goes.
cd_target() {
  local j
  for ((j = $1 + 1; j < ${#A[@]}; j++)); do
    case "${A[$j]}" in -L | -P | -e | --) ;; *) printf %s "${A[$j]}"; return ;; esac
  done
  printf %s "$HOME"
}

guard_shared_checkout() {
  local msg_wt="use a git worktree of your own in your scratchpad (git -C <checkout> worktree add <scratchpad path> -b <your-command>/<name> origin/<base>)"
  local seg segn words cur=$cwd t i n dir sub rest=() a path nm
  if [ "$tool" != Bash ]; then
    [ -n "$file" ] || return 0
    case "$tool" in Edit | Write | MultiEdit | NotebookEdit) ;; *) return 0 ;; esac
    is_shared "$(norm "$file")" &&
      refuse shared-checkout "$tool into $file is inside a shared checkout. Edit it in a git worktree of your own in your scratchpad instead"
    return 0
  fi
  segn=0
  while IFS= read -r seg; do
    segn=$((segn + 1))
    words_of "$seg"; words=(${A[@]+"${A[@]}"})
    n=${#words[@]}; [ "$n" -gt 0 ] || continue
    cmd_start; i=$CS
    if [ "$i" -lt "$n" ]; then
      case "${words[$i]##*/}" in cd | pushd) cur=$(norm "$(cd_target "$i")" "$cur"); continue ;; esac
    fi
    [ "$i" -lt "$n" ] && [ "${words[$i]##*/}" = git ] || continue
    git_parse "$i" "$cur"; i=$GI dir=$GDIR
    [ "$i" -lt "$n" ] || continue
    sub=${words[$i]}; rest=("${words[@]:$((i + 1))}")
    if [ "$sub" = stash ]; then
      refuse shared-checkout "git stash is never used: every worktree of a repository shares one stash list, so it lands in the shared checkout. Commit to a throwaway branch in your worktree to set work aside"
      return 0
    fi
    in_sh=0
    if is_shared "$dir" || { [ -n "$GGD" ] && is_shared "$GGD"; } || { [ -n "$GWT" ] && is_shared "$GWT"; }; then in_sh=1; fi
    case "$sub" in
      switch | checkout | commit | reset | pull | merge | rebase | cherry-pick | revert | am | restore | clean)
        [ "$in_sh" = 1 ] && { refuse shared-checkout "git $sub in a shared checkout ($dir) would change what the humans and the other seats see: $msg_wt"; return 0; } ;;
      worktree)
        a=${rest[0]:-}
        case "$a" in
          prune | move | lock | repair)
            if [ "$in_sh" = 1 ] || repo_shared "$dir" "$GGD"; then refuse shared-checkout "git worktree $a touches the shared checkout's worktree metadata, which other seats' worktrees depend on. Leave it: use a new path or branch name, or ask the desk"; return 0; fi ;;
          remove)
            if { [ "$in_sh" = 1 ] || repo_shared "$dir" "$GGD"; }; then
              for ((t = 1; t < ${#rest[@]}; t++)); do case "${rest[$t]}" in --force | -f | -ff) refuse shared-checkout "git worktree remove --force can take another seat's worktree out of the shared checkout. Remove only your own, without --force, or ask the desk"; return 0 ;; esac; done
            fi ;;
          add)
            path=""
            for ((t = 1; t < ${#rest[@]}; t++)); do
              case "${rest[$t]}" in
                -b | -B) nm=${rest[$((t + 1))]:-}; t=$((t + 1))
                  if [ -n "$seat" ] && [ -n "$nm" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir" "$GGD"; }; then
                    case "$nm" in "$seat"/*) ;; *) refuse shared-checkout "branch $nm is created in a shared checkout's repository without your prefix. Name it $seat/$nm"; return 0 ;; esac
                  fi ;;
                -*) ;;
                *) [ -n "$path" ] || path=${rest[$t]} ;;
              esac
            done
            if [ -n "${path:-}" ] && is_shared "$(norm "$path" "$dir")"; then
              refuse shared-checkout "a worktree inside a shared checkout changes it. Put it in your scratchpad: $msg_wt"; return 0
            fi ;;
        esac ;;
      fetch)
        # A refspec <src>:<dst> creates the local branch <dst> unless <dst> is qualified under another
        # namespace (refs/remotes, refs/tags, ...). The first argument is the remote, never a refspec.
        if [ -n "$seat" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir" "$GGD"; }; then
          local seen_remote=0 dst
          for t in ${rest[@]+"${rest[@]}"}; do
            case "$t" in -*) continue ;; esac
            [ "$seen_remote" = 1 ] || { seen_remote=1; continue; }
            case "$t" in *:*) ;; *) continue ;; esac
            dst=${t#*:}; dst=${dst#+}
            case "$dst" in
              "") continue ;;
              refs/heads/*) nm=${dst#refs/heads/} ;;
              refs/*) continue ;;
              *) nm=$dst ;;
            esac
            case "$nm" in "$seat"/*) ;; *) refuse shared-checkout "git fetch would create the branch $nm in a shared checkout's repository without your prefix. Name it $seat/$nm, or fetch into a worktree of your own"; return 0 ;; esac
          done
        fi ;;
      branch)
        if [ -n "$seat" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir" "$GGD"; }; then
          nm=""
          for t in ${rest[@]+"${rest[@]}"}; do
            case "$t" in -d | -D | -m | -M | -c | -C | --delete | --move | --copy | -l | --list | -a | -r | --contains | --merged | --no-merged | --show-current | -u | --set-upstream-to | --unset-upstream) nm=""; break ;; -*) ;; *) [ -n "$nm" ] || nm=$t ;; esac
          done
          if [ -n "$nm" ]; then
            case "$nm" in "$seat"/*) ;; *) refuse shared-checkout "branch $nm is created in a shared checkout's repository without your prefix. Name it $seat/$nm"; return 0 ;; esac
          fi
        fi ;;
    esac
  done < <(printf '%s\n' "$SEGTEXT")
  return 0
}

# is_protected BRANCH: BRANCH is named in wheelhouse.json "protected_branches".
is_protected() {
  local b=$1 p
  b=${b#+}; b=${b#refs/heads/}
  for p in ${protected[@]+"${protected[@]}"}; do [ "$b" != "$p" ] || return 0; done
  return 1
}

# orders-filter:begin (the same text in orders.sh and hooks/guard.sh, which is installed alone; a test compares them)
# shellcheck disable=SC2016  # a jq program
ORDERS_FILTER='
  def text: type == "string" and test("\\S");
  def listof(f): type == "array" and length > 0 and all(.[]; f);
  def faults:
    if type != "object" then ["not an object"] else
      [ (if (.date | text) then empty else "date" end),
        (if (.words | text) then empty else "words" end),
        (if (.actions | listof(IN("merge", "tag", "publish"))) then empty else "actions" end),
        (if (.repos | listof(type == "string" and test("^[^/ ]+/[^/ ]+$"))) then empty else "repos" end),
        (if (.conditions | type == "array" and all(.[]; IN("review-at-head", "green-checks"))) then empty else "conditions" end),
        (if (.ends | type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")) then empty else "ends" end) ]
    end;
  if type != "object" or (.orders | type) != "array" then error("no orders list") else
    (now | todateiso8601) as $now
    | [.orders | to_entries[] | .key as $i | .value | {n: ($i + 1), order: ., faults: faults}] as $all
    | {orders: [$all[] | select(.faults == [] and .order.ends > $now) | .order],
       problems: [$all[] | select(.faults != []) | "order \(.n) is ignored: missing or not understood: \(.faults | join(", "))"],
       error: null}
  end'
# orders-filter:end

# slug URL: a remote's owner/name, lower-cased.
slug() { local u=${1%/}; u=${u%.git}; u=${u//://}; local name=${u##*/}; u=${u%/*}; printf '%s/%s' "${u##*/}" "$name" | tr '[:upper:]' '[:lower:]'; }

# covered REPO PR: a standing order in force covers merging pull request PR (a number or a URL) of REPO
# (owner/name). Sets COVER to the order that does, or WHY to why none does. The orders are read from
# origin/main after a fetch (never a working tree), and a merge in the Wheelhouse's own repository is never
# covered, since that is where an order is put in force.
COVER="" WHY="" COVERED=()
covered() {
  local repo pr=$2 own listed text read date words conds view unmet
  local -x GIT_NO_REPLACE_OBJECTS=1 # a `git replace` of the file, its tree or its commit changes nothing here
  repo=$(tr '[:upper:]' '[:lower:]' <<<"$1")
  COVER="" WHY="no standing order covers it"
  [ -n "$root" ] && own=$(git -C "$root" remote get-url origin 2>/dev/null) || return 1
  if [ "$repo" = "$(slug "$own")" ]; then WHY="no standing order covers a merge in the Wheelhouse's own repository, where orders are put in force"; return 1; fi
  if ! GIT_TERMINAL_PROMPT=0 limited git -C "$root" fetch -q origin +refs/heads/main:refs/remotes/origin/main >/dev/null 2>&1; then
    WHY="the standing orders could not be read: origin's main could not be fetched"; return 1
  fi
  listed=$(git -C "$root" ls-tree refs/remotes/origin/main -- standing-orders.json 2>/dev/null) || return 1
  [ -n "$listed" ] || return 1
  if ! text=$(git -C "$root" show refs/remotes/origin/main:./standing-orders.json 2>/dev/null) ||
    ! read=$(jq -ce "$ORDERS_FILTER" <<<"$text" 2>/dev/null); then
    WHY="the standing orders could not be read"; return 1
  fi
  while IFS=$'\037' read -r date conds words; do
    [ -n "$date" ] || continue
    unmet=""
    if [ -n "$conds" ]; then
      [ -n "${view:-}" ] || view=$(limited gh pr view "$pr" -R "$repo" --json headRefOid,reviews,statusCheckRollup </dev/null 2>/dev/null) || view=""
      unmet=$(jq -r --arg c "$conds" '
        .headRefOid as $head
        | {"review-at-head": ([.reviews[]? | select(.commit.oid == $head
               and (.authorAssociation | IN("OWNER", "MEMBER", "COLLABORATOR")) and (.body | test("✅|❌|❓")))] | last
             | [(.body // "") | split("\n")[] | sub("\\s+$"; "") | select(test("^\\*\\*Verdict: (✅|❌|❓)"))]
             | length > 0 and all(. == "**Verdict: ✅ ready to merge**")),
           "green-checks": ((.statusCheckRollup // []) | length > 0 and all(.[];
             if .__typename == "StatusContext" then .state == "SUCCESS"
             else .status == "COMPLETED" and (.conclusion | IN("SUCCESS", "SKIPPED", "NEUTRAL")) end))} as $met
        | [$c | split(",")[] | select($met[.] != true)] | join(", ")' <<<"${view:-null}" 2>/dev/null) || unmet=$conds
    fi
    if [ -z "$unmet" ]; then COVER="the standing order of $date (\"$words\")"; return 0; fi
    WHY="the standing order of $date (\"$words\") covers it only when its conditions hold, and these do not: $unmet"
  done < <(jq -r --arg repo "$repo" '.orders[]
      | select((.actions | index("merge")) and any(.repos[]; ascii_downcase == $repo))
      | [.date, (.conditions | join(",")), (.words | gsub("[\\s]+"; " "))] | join("\u001f")' <<<"$read")
  return 1
}

# merge_covered: a standing order covers this `gh pr merge` sub-command (seg). Only what is recognised is
# covered: gh with nothing before it, one pull request, one -R (or its URL), and the flags listed here.
merge_covered() {
  local i w v repo="" pr="" repos=0 words=0 end url_repo odd='[$`{}*?[]'
  local unread="its value is expanded by the shell, so it cannot be read here"
  case "$seg" in *$'\034'*) WHY="a command substitution can add flags that cannot be read here"; return 1 ;; esac
  words_of "$seg"
  end=${#A[@]}; [ "$ACOM" -lt 0 ] || end=$ACOM
  [ "${A[0]##*/}" = gh ] || { WHY="run gh pr merge with nothing before it (no variable, wrapper or keyword)"; return 1; }
  for ((i = 1; i < end; i++)); do
    w=${A[$i]}
    case "$w" in
      -R | --repo) i=$((i + 1)); repo=${A[$i]:-}; repos=$((repos + 1)) ;;
      --repo=*) repo=${w#--repo=}; repos=$((repos + 1)) ;;
      -R?*) repo=${w#-R}; repo=${repo#=}; repos=$((repos + 1)) ;;
      -b | --body | -F | --body-file | -t | --subject | -A | --author-email | --match-head-commit)
        i=$((i + 1)); v=${A[$i]:-}
        if [ "$i" -ge "$end" ] || { [ "${AQ[$i]}" = 0 ] && [[ $v =~ $odd ]]; }; then WHY="$w: $unread"; return 1; fi ;;
      --body=* | --body-file=* | --subject=* | --author-email=* | --match-head-commit=*)
        if [ "${AQ[$i]}" = 0 ] && [[ $w =~ $odd ]]; then WHY="${w%%=*}: $unread"; return 1; fi ;;
      --squash | --merge | --rebase | --delete-branch) ;;
      --admin* | --auto*) WHY="no standing order covers $w: it bypasses a check or merges later"; return 1 ;;
      -*)
        [[ $w =~ ^-[smrd]+$ ]] && continue
        case "$w" in -[!-]*R*) WHY="give -R on its own, not bundled with other flags" ;; *) WHY="no standing order covers $w, which is not a flag this guard recognises" ;; esac
        return 1 ;;
      pr) [ "$words" = 0 ] && words=1 || { WHY="pr is not an argument this guard recognises here"; return 1; } ;;
      merge) [ "$words" = 1 ] && words=2 || { WHY="merge is not an argument this guard recognises here"; return 1; } ;;
      *)
        if [ "$words" != 2 ] || [ -n "$pr" ] || ! [[ $w =~ ^([0-9]+|https://github\.com/[^/]+/[^/]+/pull/[0-9]+)$ ]]; then
          WHY="$w is not an argument this guard recognises"; return 1
        fi
        pr=$w ;;
    esac
  done
  if [ "$repos" -gt 1 ]; then WHY="name the repository once: gh takes the last -R"; return 1; fi
  if [[ $pr =~ ^https://github\.com/([^/]+/[^/]+)/pull/[0-9]+$ ]]; then
    url_repo=${BASH_REMATCH[1]}
    if [ -n "$repo" ] && [ "$repo" != "$url_repo" ]; then WHY="the URL and -R name different repositories"; return 1; fi
    repo=$url_repo
  fi
  repo=${repo#github.com/}
  if [ -z "$pr" ] || ! [[ $repo =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
    WHY="to be covered, name one pull request and its repository: gh pr merge <number> -R <owner>/<repo>"; return 1
  fi
  covered "$repo" "$pr"
}

# repoints DIR GITDIR WIDE SUB ARG...: this `git remote` or `git config` command changes where, or how, the
# Wheelhouse's origin is fetched, which is where standing orders are read from (assistants #565). A config write
# with --global, --system or --file (or WIDE=1) counts wherever it runs, as does a config option that is not
# recognised. A directory or name the shell has yet to expand counts as the Wheelhouse's.
repoints() {
  local dir=$1 gitdir=$2 wide=$3 sub=$4 a key write=0 section=0 pos=()
  shift 4
  if [ "$sub" = remote ]; then
    while [ $# -gt 0 ]; do case "$1" in -*) shift ;; *) break ;; esac; done
    case "${1:-}" in
      set-url | add | remove | rm | rename) shift ;;
      *[\$\`]*) write=1 ;;
      *) return 1 ;;
    esac
    for a in "$@"; do case "$a" in origin | *[\$\`]*) write=1 ;; esac; done
  else
    while [ $# -gt 0 ]; do
      case "$1" in
        --global | --system | --file=* | -f?*) wide=1 ;;
        -f | --file) wide=1; shift ;;
        --type | --default | --comment | --value | --blob | --url) shift ;;
        --type=* | --default=* | --comment=* | --value=* | --blob=* | --url=*) ;;
        --get | --get-all | --get-regexp | --get-urlmatch | --get-color | --get-colorbool | --list | -l) return 1 ;;
        --add | --replace-all | --unset | --unset-all | --append) write=1 ;;
        --rename-section | --remove-section) write=1 section=1 ;;
        -e | --edit) pos+=(edit) ;;
        --local | --worktree | --bool | --int | --bool-or-int | --bool-or-str | --path | --expiry-date | --no-type) ;;
        -z | --null | --name-only | --show-origin | --show-scope | --includes | --no-includes | --fixed-value | --all) ;;
        -*) return 0 ;;
        *) pos+=("$1") ;;
      esac
      [ $# -eq 0 ] || shift
    done
    set -- ${pos[@]+"${pos[@]}"}
    case "${1:-}" in
      get | list) return 1 ;;
      edit) write=2 ;;
      set | unset) write=1; shift ;;
      rename-section | remove-section) write=1 section=1; shift ;;
      *) [ $# -lt 2 ] || write=1 ;;
    esac
    [ "$write" != 0 ] || return 1
    if [ "$write" = 1 ]; then
      write=0
      for a in "$@"; do
        key=$(tr '[:upper:]' '[:lower:]' <<<"$a")
        case "$key" in remote.origin.* | url.* | include.* | includeif.* | core.sshcommand | core.gitproxy | http.* | *[\$\`]*) write=1 ;; esac
        [ "$section" = 0 ] && break
        case "$key" in remote.origin | include | core | http) write=1 ;; esac
      done
    fi
  fi
  [ "$write" != 0 ] || return 1
  [ "$wide" = 0 ] || return 0
  case "$dir$gitdir" in *[\$\`]*) return 0 ;; esac
  [ -n "$root" ] && a=$(repo_common "$root") && [ "$(repo_common "$dir" "$gitdir")" = "$a" ]
}

guard_outward() {
  local msg_pr="open a draft pull request and ask for the merge through the inbox (inbox.sh assign --kind merge); a human merges, releases and publishes"
  local seg segn words n i t dir a w seen_remote refspec dst cur at=$cwd
  case "$tool" in
    *merge_pull_request)
      local mrepo mnum
      mrepo=$(jq -r '"\(.tool_input.owner // "")/\(.tool_input.repo // "")"' <<<"$payload" 2>/dev/null)
      mnum=$(jq -r '.tool_input.pullNumber // .tool_input.pull_number // ""' <<<"$payload" 2>/dev/null)
      if [ -n "$mnum" ] && covered "$mrepo" "$mnum"; then COVERED+=("$COVER"); return 0; fi
      refuse outward "$tool merges a pull request, and a seat never merges: $msg_pr (no standing order covers it: ${WHY:-no pull request number})"; return 0 ;;
    *push_files | *create_or_update_file | *delete_file)
      local br
      br=$(jq -r '.tool_input.branch // ""' <<<"$payload" 2>/dev/null)
      if [ -z "$br" ] || is_protected "$br"; then
        refuse outward "$tool pushes to ${br:-the default branch}, a protected branch. Push to a branch of your own and $msg_pr"; return 0
      fi
      return 0 ;;
  esac
  [ "$tool" = Bash ] || return 0
  segn=0
  while IFS= read -r seg; do
    segn=$((segn + 1))
    words_of "$seg"; words=(${A[@]+"${A[@]}"})
    n=${#words[@]}; [ "$n" -gt 0 ] || continue
    cmd_start; i=$CS
    [ "$i" -lt "$n" ] || continue
    case "${words[$i]##*/}" in
      cd | pushd) at=$(norm "$(cd_target "$i")" "$at") ;;
      gh)
        local pos=()
        for ((t = i + 1; t < n; t++)); do
          case "${words[$t]}" in
            -R | --repo | --hostname) t=$((t + 1)) ;;
            -*) ;;
            *) pos+=("${words[$t]}") ;;
          esac
        done
        a="${pos[0]:-} ${pos[1]:-}"
        # a flag's value between `pr` and `merge` would pass as the subcommand
        if [ "${pos[0]:-}" = pr ]; then
          case "${pos[1]:-}" in
            view | list | diff | checks | checkout | close | comment | create | new | edit | lock | ready | reopen | review | status | unlock | update-branch | revert) ;;
            *) case " ${pos[*]} " in *" merge "*) a="pr merge" ;; esac ;;
          esac
        fi
        case "$a" in
          "pr merge")
            if merge_covered; then COVERED+=("$COVER")
            else refuse outward "gh pr merge merges a pull request, and a seat never merges: $msg_pr (standing orders: $WHY)"; return 0; fi ;;
          "release create" | "release new") refuse outward "gh release create publishes a release, and a seat never releases: $msg_pr"; return 0 ;;
        esac ;;
      npm | pnpm | yarn | cargo | uv | poetry | twine | gem)
        local tool_name flagged=0
        tool_name=${words[$i]##*/}
        for ((t = i + 1; t < n; t++)); do
          case "${words[$t]}" in
            -*=*) flagged=0; continue ;;
            -*) flagged=1; continue ;;
            publish) refuse outward "$tool_name publish publishes a package, and a seat never publishes: $msg_pr"; return 0 ;;
            upload) [ "$tool_name" != twine ] || { refuse outward "twine upload publishes a package, and a seat never publishes: $msg_pr"; return 0; } ;;
            push) [ "$tool_name" != gem ] || { refuse outward "gem push publishes a package, and a seat never publishes: $msg_pr"; return 0; } ;;
          esac
          # the word after a flag may be its value
          if [ "$flagged" = 1 ]; then flagged=0; continue; fi
          { [ "$tool_name" = yarn ] && [ "${words[$t]}" = npm ]; } || break
        done ;;
      git)
        git_parse "$i" "$at"; i=$GI dir=$GDIR
        if [ -n "$GBAD" ]; then
          refuse outward "git with $GBAD is not recognised here, so what it does cannot be judged. Run git without it"; return 0
        fi
        [ "$i" -lt "$n" ] || continue
        case "${words[$i]}" in
          remote | config)
            if repoints "$dir" "$GGD" "$GWIDE" "${words[@]:$i}"; then
              refuse outward "git ${words[$i]} here changes where the Wheelhouse's origin leads or how it is fetched, which is where standing orders are read from, and a seat never changes that. Leave it, or ask for the change through the inbox"; return 0
            fi
            continue ;;
          push) ;;
          *[\$\`]*) refuse outward "git ${words[$i]} is expanded by the shell, so it cannot be judged here. Name the subcommand"; return 0 ;;
          *) continue ;;
        esac
        seen_remote=0 refspec=0
        for ((t = i + 1; t < n; t++)); do
          w=${words[$t]}
          case "$w" in
            *[\$\`\{\}\*\?\[]*)
              case "$w" in -*) ;; *) refuse outward "git push of $w is expanded by the shell, so the branch it updates cannot be judged here. Name your branch, or push HEAD from it"; return 0 ;; esac ;;
          esac
          case "$w" in
            --tags | --follow-tags | --tag)
              refuse outward "git push $w pushes a tag, and a seat never tags a release: $msg_pr"; return 0 ;;
            --all | --mirror | --branches)
              refuse outward "git push $w pushes every branch, protected ones included. Push your own branch by name and $msg_pr"; return 0 ;;
            --delete | -d) refspec=1 ;;
            --repo | --receive-pack | --exec | -o | --push-option) t=$((t + 1)); continue ;;
            --repo=* | --receive-pack=* | --exec=* | --push-option=*) continue ;;
            --force | --force-with-lease | --force-with-lease=* | --no-force-with-lease | --force-if-includes | --no-force-if-includes) continue ;;
            --set-upstream | --dry-run | --porcelain | --prune | --quiet | --verbose | --progress | --no-progress) continue ;;
            --verify | --no-verify | --thin | --no-thin | --atomic | --no-atomic | --signed | --signed=* | --no-signed) continue ;;
            --recurse-submodules=* | --no-recurse-submodules | --no-follow-tags | --ipv4 | --ipv6) continue ;;
            --*) # git takes an abbreviation of a long option, so an unknown one may be --mirror or --tags
              refuse outward "git push $w is not an option recognised here. Spell the option out, or leave it off"; return 0 ;;
            -o?*) continue ;;
            -*) [[ $w =~ ^-[fqvunod46]+$ ]] || { refuse outward "git push $w is not an option recognised here"; return 0; }
              case "$w" in *d*) refspec=1 ;; esac
              case "$w" in *o) t=$((t + 1)) ;; esac
              continue ;;
          esac
          [ "$seen_remote" = 1 ] || { seen_remote=1; [ "$w" != tag ] || { refuse outward "git push tag pushes a tag, and a seat never tags a release: $msg_pr"; return 0; }; continue; }
          [ "$w" != tag ] || { refuse outward "git push tag pushes a tag, and a seat never tags a release: $msg_pr"; return 0; }
          refspec=1
          dst=${w#+}; dst=${dst##*:}; dst=${dst#refs/heads/}; dst=${dst#heads/}
          case "$dst" in
            refs/tags/*) refuse outward "git push of $w pushes a tag, and a seat never tags a release: $msg_pr"; return 0 ;;
            HEAD | @) # the current branch, by another name
              cur=$(limited git ${GGD:+--git-dir="$GGD"} -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null)
              [ -z "$cur" ] || dst=$cur ;;
          esac
          if [ -n "$dst" ] && limited git ${GGD:+--git-dir="$GGD"} -C "$dir" show-ref --verify -q "refs/tags/$dst" 2>/dev/null; then
            refuse outward "git push of $w pushes the tag $dst, and a seat never tags a release: $msg_pr"; return 0
          fi
          if is_protected "$dst"; then
            refuse outward "git push of $w updates the protected branch ${dst#refs/heads/}. Push a branch of your own and $msg_pr"; return 0
          fi
        done
        if [ "$refspec" = 0 ] && [ "${#protected[@]}" -gt 0 ]; then
          cur=$(limited git ${GGD:+--git-dir="$GGD"} -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null)
          if [ -n "$cur" ] && is_protected "$cur"; then
            refuse outward "git push from the protected branch $cur updates it. Push a branch of your own and $msg_pr"; return 0
          fi
        fi ;;
    esac
  done < <(printf '%s\n' "$SEGTEXT")
  return 0
}

# tokenize_cmd: the command line as words in TOKS, quotes removed and a newline kept inside a quote, with
# $'\037' ending each simple command (same separators as split_cmd; \037 survives an array on bash 3.2, which
# stores \001 twice). A heredoc (`<<EOF`, `<<-EOF`, quoted or not) is not read as commands: its marker becomes
# one word, $'\036' and an index, and its body is kept in HDOCS[index].
tokenize_cmd() {
  local line=$1 c q="" cur="" have=0 i n=${#1} j k d q2 strip pos rest l adv body cmp
  local hd_delim=() hd_strip=() hd_idx=()
  TOKS=(); HDOCS=()
  for ((i = 0; i < n; i++)); do
    c=${line:i:1}
    if [ -n "$q" ]; then
      if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
        # shellcheck disable=SC1003  # a literal backslash in a case pattern
        case "${line:i+1:1}" in '"' | '\\' | '$' | '`') i=$((i + 1)); cur+=${line:i:1} ;; $'\n') i=$((i + 1)) ;; *) cur+=$c ;; esac
      elif [ "$c" = "$q" ]; then q=""
      else cur+=$c; fi
      continue
    fi
    case "$c" in
      \\) i=$((i + 1)); [ "${line:i:1}" = $'\n' ] || { cur+=${line:i:1}; have=1; } ;;
      "'" | '"') q=$c; have=1 ;;
      ' ' | $'\t') [ "$have" = 0 ] || { TOKS+=("$cur"); cur=""; have=0; } ;;
      ';' | '|' | '&' | '(' | ')' | '`')
        [ "$have" = 0 ] || { TOKS+=("$cur"); cur=""; have=0; }
        TOKS+=($'\037') ;;
      $'\n')
        [ "$have" = 0 ] || { TOKS+=("$cur"); cur=""; have=0; }
        TOKS+=($'\037')
        if [ "${#hd_delim[@]}" -gt 0 ]; then
          pos=$((i + 1))
          for ((k = 0; k < ${#hd_delim[@]}; k++)); do
            body="" ; d=${hd_delim[$k]}
            while [ "$pos" -lt "$n" ]; do
              rest=${line:pos}
              if [[ $rest == *$'\n'* ]]; then l=${rest%%$'\n'*}; adv=$((${#l} + 1)); else l=$rest; adv=${#rest}; fi
              pos=$((pos + adv)); cmp=$l
              [ "${hd_strip[$k]}" != 1 ] || cmp=${cmp#"${cmp%%[!$'\t']*}"}
              [ "$cmp" != "$d" ] || { HDOCS[${hd_idx[$k]}]=$body; break; }
              body+=$l$'\n'
            done
          done
          hd_delim=(); hd_strip=(); hd_idx=()
          i=$((pos - 1))
        fi ;;
      '<')
        if [ "${line:i:2}" = '<<' ] && [ "${line:i:3}" != '<<<' ]; then
          [ "$have" = 0 ] || { TOKS+=("$cur"); cur=""; have=0; }
          j=$((i + 2)); strip=0
          [ "${line:j:1}" != - ] || { strip=1; j=$((j + 1)); }
          while [ "${line:j:1}" = " " ] || [ "${line:j:1}" = $'\t' ]; do j=$((j + 1)); done
          d=""; q2=""
          while [ "$j" -lt "$n" ]; do
            c=${line:j:1}
            if [ -n "$q2" ]; then
              [ "$c" != "$q2" ] || { q2=""; j=$((j + 1)); continue; }
              d+=$c
            else
              case "$c" in
                "'" | '"') q2=$c ;;
                \\) ;;
                ' ' | $'\t' | $'\n' | ';' | '|' | '&' | '(' | ')' | '<' | '>') break ;;
                *) d+=$c ;;
              esac
            fi
            j=$((j + 1))
          done
          hd_delim+=("$d"); hd_strip+=("$strip"); hd_idx+=("${#TOKS[@]}")
          TOKS+=($'\036'"${#TOKS[@]}")
          i=$((j - 1))
        else cur+=$c; have=1; fi ;;
      *) cur+=$c; have=1 ;;
    esac
  done
  [ "$have" = 0 ] || TOKS+=("$cur")
}

# byline_ok TEXT: TEXT's first line is the seat's byline, `**<Name>** · ...` (the seat's name capitalised; any
# name when the seat is not known).
byline_ok() {
  local text=$1 first name re
  text=${text#"${text%%[![:space:]]*}"}
  first=${text%%$'\n'*}; first=${first%$'\r'}
  if [ -n "$seat" ]; then name="$(printf %s "${seat:0:1}" | tr '[:lower:]' '[:upper:]')${seat:1}"; else name='[^*]+'; fi
  re="^\\*\\*${name}\\*\\* · "
  [[ $first =~ $re ]]
}

# body_text VALUE: VALUE as the text of a body; a heredoc inside $(cat <<'EOF' ... ) is unwrapped. Returns 1 for a
# value that is not known (a variable or another substitution).
body_text() {
  local v=$1
  v=${v#"${v%%[![:space:]]*}"}
  # shellcheck disable=SC2016  # a literal $( : the text of a heredoc substitution
  if [[ $v == '$(cat <<'* ]]; then
    v=${v#*$'\n'}
  elif [[ $v == '$'* || $v == '`'* ]]; then
    return 1
  fi
  printf '%s' "$v"
}

# pr_body_check LABEL TEXT: refuses a body whose first line is not the seat's byline.
pr_body_check() {
  local ex='**<Name>** · <role>'
  [ -z "$seat" ] || ex="**$(printf %s "${seat:0:1}" | tr '[:lower:]' '[:upper:]')${seat:1}** · <role>"
  byline_ok "$2" ||
    refuse pr "the body of $1 must start with your byline on its own first line, such as $ex, then the text. Put the byline first and run it again"
}

guard_pr() {
  local msg_open="open pull requests only with open-pr.sh (run from the repository's worktree), which signs the body, links the issue and notes the pull request on the bead"
  local w=() t i n sub1 sub2 label body have f v bf seg x ord=0
  case "$tool" in
    *create_pull_request)
      body=$(jq -r '.tool_input.body // ""' <<<"$payload" 2>/dev/null)
      pr_body_check "$tool" "$body"; return 0 ;;
    *add_issue_comment)
      body=$(jq -r '.tool_input.body // ""' <<<"$payload" 2>/dev/null)
      pr_body_check "$tool" "$body"; return 0 ;;
    *create_pull_request_review)
      body=$(jq -r '.tool_input.body // ""' <<<"$payload" 2>/dev/null)
      [ -z "$body" ] || pr_body_check "$tool" "$body"; return 0 ;;
  esac
  [ "$tool" = Bash ] || return 0
  case "$cmd" in *gh*) ;; *) return 0 ;; esac
  tokenize_cmd "$cmd"
  local cur=$cwd hd="" k
  local WP=() WT=()   # files this command writes from a heredoc (`cat > PATH <<'EOF'`), and their text
  for t in "${TOKS[@]+"${TOKS[@]}"}" $'\037'; do
    case "$t" in $'\036'*) [ -n "$hd" ] || hd=${t#$'\036'}; continue ;; esac
    if [ "$t" != $'\037' ]; then w+=("$t"); continue; fi
    n=${#w[@]}
    ord=$((ord + 1)); seg=""
    for x in "${w[@]+"${w[@]}"}"; do case "$x" in $'\036'*) ;; *) seg+="$x " ;; esac; done
    seg=${seg% }
    if [ -n "$hd" ] && [ "${HDOCS[$hd]+x}" = x ]; then
      # `cmd > PATH <<EOF`: the heredoc is what PATH holds from here on, whatever it held before the call
      for ((k = 0; k < n - 1; k++)); do
        if [ "${w[$k]}" = ">" ]; then WP+=("$(norm "${w[$((k + 1))]}" "$cur")"); WT+=("${HDOCS[$hd]}"); fi
      done
    fi
    if [ "$n" -gt 1 ] && [ "${w[0]}" = cd ]; then cur=$(norm "${w[1]}" "$cur"); w=(); hd=""; continue; fi
    i=0
    while [ "$i" -lt "$n" ]; do
      case "${w[$i]}" in *=* | env | command | exec | sudo | time) i=$((i + 1)) ;; *) break ;; esac
    done
    if [ "$i" -lt "$n" ] && [ "$(basename "${w[$i]}")" = gh ]; then
      i=$((i + 1))
      while [ "$i" -lt "$n" ]; do
        case "${w[$i]}" in -R | --repo | --hostname) i=$((i + 2)) ;; -*) i=$((i + 1)) ;; *) break ;; esac
      done
      sub1=${w[$i]:-}; sub2=${w[$((i + 1))]:-}
      label="gh $sub1 $sub2"
      case "$sub1 $sub2" in
        "pr create" | "pr new") refuse pr "gh pr create is not used: $msg_open" ;;
        "pr comment" | "pr review" | "issue comment")
          have=0; body=""; f=""; bf=0
          local j=$((i + 2))
          while [ "$j" -lt "$n" ]; do
            case "${w[$j]}" in
              --body | -b) have=1; body=${w[$((j + 1))]:-}; j=$((j + 1)) ;;
              --body=*) have=1; body=${w[$j]#--body=} ;;
              --body-file | -F) bf=1; f=${w[$((j + 1))]:-}; j=$((j + 1)) ;;
              --body-file=*) bf=1; f=${w[$j]#--body-file=} ;;
              -b?*) have=1; body=${w[$j]#-b}; body=${body#=} ;;
              -F?*) bf=1; f=${w[$j]#-F}; f=${f#=} ;;
            esac
            j=$((j + 1))
          done
          if [ "$bf" = 1 ]; then
            case "$f" in
              "") refuse pr "the body file is named by a substitution, so its byline cannot be checked here. Write the body to a literal path (--body-file /path/to/body.md), starting with your byline, and run it again" ;;
              - | /dev/stdin)
                # the heredoc attached to this gh call; stdin from anything else is not known
                if [ -n "$hd" ] && [ "${HDOCS[$hd]+x}" = x ]; then pr_body_check "$label" "${HDOCS[$hd]}"; fi ;;
              *[\$\`]*)
                refuse pr "the body file $f is named by a variable or a substitution, so its byline cannot be checked here. Write the body to a literal path (--body-file /path/to/body.md), starting with your byline, and run it again" ;;
              *)
                f=$(norm "$f" "$cur")
                # the last heredoc this command wrote to the file is the body, not the file as it stands now
                for ((k = ${#WP[@]} - 1; k >= 0; k--)); do
                  [ "${WP[$k]}" != "$f" ] || break
                done
                if [ "$k" -ge 0 ]; then pr_body_check "$label" "${WT[$k]}"
                elif [ -f "$f" ]; then pr_body_check "$label" "$(cat "$f" 2>/dev/null)"; fi ;;
            esac
          elif [ "$have" = 1 ]; then
            v=$(body_text "$body") && pr_body_check "$label" "$v"
          fi
          ;;
      esac
    fi
    if [ -n "$GUARD" ]; then
      # one already judged (ord <= PRSKIP) is not counted again: judge runs this guard past each it objected to
      if [ "$ord" -le "$PRSKIP" ]; then GUARD="" REASON=""; else SUBNEXT=$ord; return 0; fi
    fi
    w=(); hd=""
  done
  return 0
}

# tokenize LINE: one simple command as shell words, in W, with QD[i]=1 for a word that had any quoted part.
# A quoted argument is one word, kept whole, so a reason or description that mentions --force or --actor
# is not read as a flag. A backslash escapes the next character outside single quotes.
tokenize() {
  local s=$1 c q="" i n=${#1} cur="" has=0 qd=0
  W=() QD=()
  for ((i = 0; i < n; i++)); do
    c=${s:i:1}
    if [ -n "$q" ]; then
      if [ "$c" = "$q" ]; then q=""
      elif [ "$c" = "\\" ] && [ "$q" = '"' ]; then i=$((i + 1)); cur+=${s:i:1}
      else cur+=$c; fi
      continue
    fi
    case "$c" in
      "'" | '"') q=$c; has=1; qd=1 ;;
      "\\") i=$((i + 1)); cur+=${s:i:1}; has=1 ;;
      " " | $'\t') if [ "$has" = 1 ]; then W+=("$cur"); QD+=("$qd"); cur="" has=0 qd=0; fi ;;
      *) cur+=$c; has=1 ;;
    esac
  done
  if [ "$has" = 1 ]; then W+=("$cur"); QD+=("$qd"); fi
}

# bd_calls: the bd commands in the command line, one per line, fields split by \037: actor, sub, second,
# force 0|1, the words after bd joined by spaces (a quoted word starts with \036 and has its spaces turned to \035,
# so it is never read as a flag). <actor> is --actor's value, else BEADS_ACTOR's, set inline
# only; <sub> is the first word that is not a flag or a flag's value (bd's global flags that take a value
# are skipped); force is -f, --force or --force=<anything but false>, alone or in a short-flag cluster. It reads
# SEGTEXT, and ends each line with the raw sub-command and its line number, which refuse and judge use.
bd_calls() {
  local seg n i w q act sub sec force pending v segn=0
  while IFS= read -r seg; do
    segn=$((segn + 1))
    words_of "$seg"; W=(${A[@]+"${A[@]}"}) QD=(${AQ[@]+"${AQ[@]}"})
    n=${#W[@]}; [ "$n" -gt 0 ] || continue
    i=0 act=""
    while [ "$i" -lt "$n" ]; do
      if [ "${QD[$i]}" = 1 ]; then break; fi
      case "${W[$i]}" in
        BEADS_ACTOR=*) act=${W[$i]#BEADS_ACTOR=}; i=$((i + 1)) ;;
        *=* | env | command | exec | sudo | time | nohup | nice | then | do | else | elif | if | while | until | '!' | '{') i=$((i + 1)) ;;
        *) break ;;
      esac
    done
    [ "$i" -lt "$n" ] && [ "$(basename "${W[$i]}")" = bd ] || continue
    sub="" sec="" force=0 pending=""
    for ((i = i + 1; i < n; i++)); do
      w=${W[$i]}; q=${QD[$i]}
      if [ -n "$pending" ]; then
        [ "$pending" != actor ] || act=$w
        pending=""; continue
      fi
      if [ "$q" = 1 ]; then
        if [ -z "$sub" ]; then sub=$w; elif [ -z "$sec" ]; then sec=$w; fi
        continue
      fi
      case "$w" in
        --actor) pending=actor ;;
        --actor=*) act=${w#--actor=} ;;
        --db | --database | --dolt-auto-commit | --mem-profile | -C | --directory) pending=other ;;
        --force) force=1 ;;
        --force=*) v=$(tr '[:upper:]' '[:lower:]' <<<"${w#--force=}"); case "$v" in "" | false | 0 | no | off) ;; *) force=1 ;; esac ;;
        --*) ;;
        -*[fF]*) case "$w" in -*[!A-Za-z]*) ;; *f*) force=1 ;; esac ;;
        -*) ;;
        *) if [ -z "$sub" ]; then sub=$w; elif [ -z "$sec" ]; then sec=$w; fi ;;
      esac
    done
    local words=() k
    for ((k = 0; k < n; k++)); do
      if [ "${QD[$k]}" = 1 ]; then words+=($'\036'"${W[$k]// /$'\035'}"); else words+=("${W[$k]}"); fi
    done
    printf '%s\037%s\037%s\037%s\037%s\037%s\037%s\n' "$act" "$sub" "$sec" "$force" "${words[*]}" "$seg" "$segn"
  done < <(printf '%s\n' "$SEGTEXT")
}

# seat_ids: the seat's command, then its roster group and role when the roster names it.
seat_ids() {
  printf '%s\n' "$seat"
  local r=$root/.agents/skills/roster/assets/roster.json
  [ -f "$r" ] && jq -r --arg s "$seat" '.seats[]? | select(.command == $s) | .group // empty, .role // empty' "$r" 2>/dev/null
}

# via_allows VIA SUB LINE: the sanctioned_force entry's "via" is a raw bd call that allows this one: it starts
# with bd, names the same subcommand, and every flag with a value it gives (other than --force) is in the call,
# as the long flag (--assignee martin, --assignee=martin) or its short one (-a martin, -a=martin). Quoted text in
# the call (marked \036 by bd_calls) is a value, never a flag. A via naming a script (inbox.sh close,
# wake.sh --force) allows no raw bd call.
via_short() { case "$1" in --assignee) echo -a ;; --priority) echo -p ;; --status) echo -s ;; --reason) echo -r ;; --description) echo -d ;; --type) echo -t ;; esac; }
via_allows() {
  local via=$1 sub=$2 vsub="" i j n m v flag short found
  local lw=() vs
  read -ra lw <<<"$3"
  tokenize "$via"; vs=(${W[@]+"${W[@]}"}); n=${#vs[@]}; m=${#lw[@]}
  [ "$n" -gt 0 ] && [ "${vs[0]}" = bd ] || return 1
  for ((i = 1; i < n; i++)); do
    case "${vs[$i]}" in
      --force | -f) ;;
      --*=*) flag=${vs[$i]%%=*}; v=${vs[$i]#*=}; short=$(via_short "$flag") ;;
      --*) flag=${vs[$i]}; v=${vs[$((i + 1))]:-}; i=$((i + 1)); short=$(via_short "$flag") ;;
      -*) continue ;;
      *) [ -n "$vsub" ] || vsub=${vs[$i]}; continue ;;
    esac
    case "${vs[$i]}" in --force | -f) continue ;; esac
    found=0
    for ((j = 0; j < m; j++)); do
      case "${lw[$j]}" in
        "$flag=$v") found=1 ;;
        "$flag" | "$short") [ "${lw[$((j + 1))]#$'\036'}" = "${v}" ] && found=1 ;;
        "$short=$v") [ -z "$short" ] || found=1 ;;
      esac
      [ "$found" = 0 ] || break
    done
    [ "$found" = 1 ] || return 1
  done
  [ "$vsub" = "$sub" ]
}

guard_force() {
  local act sub sec force line seg segn id who via ok
  [ "$tool" = Bash ] || return 0
  while IFS=$'\037' read -r act sub sec force line seg segn; do
    [ "$force" = 1 ] || continue
    case "$sub" in close | update) ;; *) continue ;; esac
    ok=0
    if [ -n "$seat" ]; then
      while IFS=$'\037' read -r who via; do
        [ -n "$who" ] || continue
        while IFS= read -r id; do
          [ -n "$id" ] && [ "$(tr '[:upper:]' '[:lower:]' <<<"$who")" = "$(tr '[:upper:]' '[:lower:]' <<<"$id")" ] || continue
          via_allows "$via" "$sub" "$line" && ok=1
        done < <(seat_ids)
      done < <(jq -r '.[] | [.who // "", .via // ""] | join("\u001f")' <<<"$sanctioned")
    fi
    [ "$ok" = 1 ] && continue
    refuse force "bd $sub --force on a bead is refused: only a case in sanctioned_force whose via is this bd call may use it, and none is yours. Leave the bead open and hand it back to its owner or the desk (ask.sh return), or use the named script (inbox.sh close for a human's inbox bead)"
    return 0
  done < <(bd_calls)
  return 0
}

# bd_writes SUB SECOND LINE: this bd call changes the work graph. A subcommand not listed here is read-only.
bd_writes() {
  local sub=$1 sec=$2 line=" $3 " q
  case "$sub" in
    create | update | close | reopen | claim | unclaim | heartbeat | assign | delete | defer | undefer | link | move | reparent | edit | note | set-state | comment | rename | rename-prefix | supersede | merge | split | promote | rm | q | new | block | unblock | start | done | finish | reclaim | tag | untag | priority | forget | duplicate | batch | compact | purge | prune | flatten | gc | import | restore | ship | create-form | migrate-personal) return 0 ;;
    comments) [ "$sec" != add ] || return 0 ;;
    dep) case "$sec" in tree | list | cycles) return 1 ;; *) return 0 ;; esac ;; # bd dep <blocker> --blocks <blocked> has no writing word to read
    label) case "$sec" in add | remove | propagate) return 0 ;; *) return 1 ;; esac ;;
    provenance) [ "$sec" != record ] || return 0 ;;
    vc) case "$sec" in commit | merge) return 0 ;; *) return 1 ;; esac ;;
    dolt) case "$sec" in remote) case "$line" in *" remote list "* | *" remote ls "*) return 1 ;; esac; return 0 ;; esac
      case "$sec" in commit | push | pull | set | clean-databases | killall | start | stop) return 0 ;; *) return 1 ;; esac ;;
    recompute-blocked) return 0 ;;
    kv) case "$sec" in set | clear | delete | rm | unset) return 0 ;; *) return 1 ;; esac ;;
    config) case "$sec" in set | unset) return 0 ;; *) return 1 ;; esac ;;
    todo) case "$sec" in "" | list | ls | show) return 1 ;; *) return 0 ;; esac ;;
    epic | gate | mol | swarm | merge-slot | formula | state-set) case "$sec" in "" | list | ls | show | status | validate) return 1 ;; *) return 0 ;; esac ;;
    duplicates) case "$line" in *" --auto-merge "*) return 0 ;; *) return 1 ;; esac ;;
    sql) # read-only only for a query that starts with select, show, describe, desc or explain
      # and has no second statement: the text after the first ; must be blank
      q=$(tr '[:upper:]' '[:lower:]' <<<"${sec//$'\035'/ }"); q=${q#"${q%%[![:space:]]*}"}
      case "$q" in *\;*[![:space:]\;]*) return 0 ;; esac
      q=${q%%[[:space:]]*}
      case "$q" in select | show | describe | desc | explain) return 1 ;; *) return 0 ;; esac ;;
  esac
  return 1
}

guard_work_graph() {
  local act sub sec force line seg segn
  [ "$tool" = Bash ] || return 0
  while IFS=$'\037' read -r act sub sec force line seg segn; do
    case "$sub" in
      remember | prime) refuse work-graph "bd $sub is not used: memory lives in ynm (memory_remember, memory_recall), work lives in beads. Use ynm for memory"; return 0 ;;
    esac
    bd_writes "$sub" "$sec" "$line" || continue
    if [ -z "$act" ]; then
      refuse work-graph "bd $sub changes the work graph with no --actor. Pass --actor ${seat:-<your command>}"; return 0
    fi
    if [ -n "$seat" ] && [ "$act" != "$seat" ]; then
      refuse work-graph "bd $sub is run as --actor $act, but you are $seat: a seat acts as itself. Pass --actor $seat"; return 0
    fi
  done < <(bd_calls)
  return 0
}

# Which guards look at which tool: Bash commands and file edits, the GitHub MCP tools that merge or push, and the ones that post a body.
case "$tool" in Bash | Edit | Write | MultiEdit | NotebookEdit | *merge_pull_request | *push_files | *create_or_update_file | *delete_file | *create_pull_request | *add_issue_comment | *create_pull_request_review) ;; *) exit 0 ;; esac

# Judge the call one sub-command at a time, each guard on its own: a guard stops at the first sub-command it
# objects to, so the ones after it are judged again, in the directory a `cd` had reached. Every objection is a hit.
SEGTEXT=$(split_cmd "$cmd")
HITS=()
PRSKIP=0 SUBNEXT=""
judge() {  # judge GUARD_FUNCTION
  local fn=$1 text=$SEGTEXT start=$cwd rest
  PRSKIP=0
  while :; do
    GUARD="" REASON="" SUBNEXT=""; SEGTEXT=$text
    "$fn"
    [ -n "$GUARD" ] || break
    HITS+=("$GUARD"$'\t'"$SUB"$'\t'"$REASON")
    [ "$tool" = Bash ] || break
    # guard_pr reads the whole command line (heredoc bodies, quoted bodies), not SEGTEXT's lines: it numbers its
    # simple commands and names the one it objected to (SUBNEXT), and is run again past it.
    if [ -n "$SUBNEXT" ]; then PRSKIP=$SUBNEXT; continue; fi
    # Resume after the sub-command that hit, by its line number (SUBPOS), never by its text: an identical earlier one would restart too soon.
    rest=$(printf '%s\n' "$text" | tail -n +$((SUBPOS + 1)))
    [ -n "${rest//[[:space:]]/}" ] || break
    text=${rest%$'\n'}
    [ -z "$SUBCUR" ] || cwd=$SUBCUR
  done
  cwd=$start
}
judge guard_shared_checkout
judge guard_outward
judge guard_pr
judge guard_force
judge guard_work_graph

# effective GUARD: the guard's override, else the file's mode; an unreadable file blocks, except that with no
# seat and no root nothing says this is a Wheelhouse session, so it only logs.
effective() {
  if [ "$conf_ok" = 1 ]; then jq -r --arg g "$1" --arg m "$mode" '.[$g] // $m' <<<"$overrides"
  elif [ -z "$root" ] && [ -z "$seat" ]; then echo log
  else echo block; fi
}

logfile=${WHEELHOUSE_GUARD_LOG:-}
[ -n "$logfile" ] || { [ -n "$root" ] && logfile=$root/.wheelhouse/guard.log; }
log_line() {  # log_line TEXT: one line in the guard log
  [ -n "$logfile" ] || return 0
  mkdir -p "$(dirname "$logfile")" 2>/dev/null
  # Bound the log: past WHEELHOUSE_GUARD_LOG_MAX bytes (default 1048576) it moves to <log>.1, replacing the last.
  if [ -f "$logfile" ] && [ "$(wc -c <"$logfile" 2>/dev/null | tr -d ' ')" -gt "${WHEELHOUSE_GUARD_LOG_MAX:-1048576}" ] 2>/dev/null; then
    mv -f "$logfile" "$logfile.1" 2>/dev/null
  fi
  [ -d "$(dirname "$logfile")" ] &&
    printf '%s %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${seat:-unknown}" "$1" >>"$logfile"
}

blocked_guard="" blocked_reason=""
for h in ${HITS[@]+"${HITS[@]}"}; do
  IFS=$'\t' read -r g sub why <<<"$h"
  if [ "$(effective "$g")" = log ]; then
    echo "guard $g (log mode, the call runs): $why" >&2
    rule=${why%%: *}; rule=${rule%%. *}
    log_line "$g $sub | rule: $rule"
  elif [ -z "$blocked_guard" ]; then
    blocked_guard=$g blocked_reason=$why
  fi
done

if [ -n "$blocked_guard" ]; then
  echo "guard $blocked_guard refused this call: $blocked_reason" >&2
  exit 2
fi

# A merge a standing order covers is named to the seat and always logged (as an inward line: not news).
for c in ${COVERED[@]+"${COVERED[@]}"}; do
  echo "guard outward: this merge is covered by $c" >&2
  log_line "inward covered by $c: $(tr -s ' \t\n' ' ' <<<"${cmd:-$tool}")"
done

# Nothing objected: in log mode (the file's, or one guard's override) the call is logged as judged inward.
if [ "${#HITS[@]}" = 0 ] && [ "${#COVERED[@]}" = 0 ]; then
  inlog=0; [ "$mode" != log ] || inlog=1
  if [ "$conf_ok" = 1 ] && [ "$(jq -r '[.[] | select(. == "log")] | length' <<<"$overrides")" != 0 ]; then inlog=1; fi
  if [ "$inlog" = 1 ]; then
    what=$cmd; [ "$tool" = Bash ] || what="$tool $file"
    what=$(tr -s ' \t\n' ' ' <<<"$what"); log_line "inward ${what% }"
  fi
fi
exit 0
