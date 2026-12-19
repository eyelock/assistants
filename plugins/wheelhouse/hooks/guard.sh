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
#   log    the call runs; the message is printed and one line is appended to the guard log:
#          "<UTC time> <seat> <guard> <command>" in <Wheelhouse root>/.wheelhouse/guard.log
#          ($WHEELHOUSE_GUARD_LOG overrides the path).
# A missing or unreadable wheelhouse.json means block, but only for a call a guard objects to: a
# guard never blocks a call it has no opinion on. Guards read a command line, so a command wrapped
# in a script or in `bash -c` passes: they catch mistakes, they are not a security boundary.
#
# Where it learns what it needs (S0): the seat from the "seat" entry of $YNH_LABELS; the Wheelhouse
# root from $WHEELHOUSE_ROOT, else `ynh info local/<seat>`: the nearest folder at or above the harness's
# path that holds wheelhouse.json or .beads (the desk's harness is the root itself, a seat's is
# harnesses/<seat>), else two levels above it, else the session's directory if it holds wheelhouse.json. Not in ynh, or with no jq: it allows and says so.
#
# Guards, one function each, named guard_<name> (the name wheelhouse.json overrides use):
#   shared-checkout  a shared checkout is never switched, committed in, reset, stashed in, pulled into,
#                    merged into, rebased, cherry-picked into, reverted in or cleaned, and no local branch
#                    without the seat's prefix is created in its repository (branch, worktree add -b, fetch).
#   outward          a seat never merges, releases or publishes: gh pr merge, gh release create, a git push of
#                    a tag, of a branch in wheelhouse.json "protected_branches" (also --all and --mirror, and a
#                    bare push from such a branch), npm/pnpm/yarn/cargo/uv/poetry publish, twine upload and
#                    gem push; and the GitHub MCP tools merge_pull_request, and push_files, create_or_update_file
#                    and delete_file to a protected branch (the tool name may carry any plugin_<harness>_ prefix).
#                    A refspec naming HEAD or @ is read as the current branch, and a bare name that is a local tag is a tag. A push to the seat's own
#                    branch runs (assistants #309).
#   pr               a pull request is opened only with open-pr.sh (`gh pr create` is refused), and a body posted by
#                    `gh pr comment`, `gh pr review`, `gh issue comment` or the GitHub MCP tools create_pull_request,
#                    add_issue_comment and create_pull_request_review starts with the seat's byline, `**<Name>** · ...`,
#                    on its own first line (an inline body or one read from --body-file). A body that is not known
#                    (a pipe, a variable, a command substitution other than a heredoc) is not checked; a body file named by a variable is refused.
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

seat=""
case ",${YNH_LABELS:-}," in *,seat:*) seat=${YNH_LABELS#*seat:}; seat=${seat%%,*} ;; esac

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
conf_ok=0 mode=block overrides='{}' shared=() protected=()
if [ -n "$root" ] && [ -f "$root/wheelhouse.json" ]; then
  if conf=$(jq -c 'if type == "object" then {mode: (.guards.mode // "block"), overrides: (.guards.overrides // {}), shared: (.shared_checkouts // []), protected: (.protected_branches // [])} else error("x") end' "$root/wheelhouse.json" 2>/dev/null) &&
    jq -e '(.mode | IN("block","log")) and (.overrides | type == "object") and (.shared | type == "array") and (.protected | type == "array")' <<<"$conf" >/dev/null 2>&1; then
    conf_ok=1
    mode=$(jq -r .mode <<<"$conf"); overrides=$(jq -c .overrides <<<"$conf")
    while IFS= read -r s; do [ -z "$s" ] || shared+=("$s"); done < <(jq -r '.shared[] | strings' <<<"$conf")
    while IFS= read -r s; do [ -z "$s" ] || protected+=("$s"); done < <(jq -r '.protected[] | strings' <<<"$conf")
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

# repo_shared DIR: DIR's repository has a shared checkout as its main one (DIR may be a worktree of it).
repo_shared() {
  local common
  common=$(limited git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  is_shared "$(dirname "$common")"
}

# split_cmd: the command line on stdin as one simple command per line. ; | & ( ) ` and a newline end a
# command only outside quotes, so a quoted sentence that mentions a git command is not read as one. A
# backslash escapes the next character outside quotes and inside double quotes, never inside single quotes.
split_cmd() {
  local line=$1 out="" c q="" i n=${#1}
  for ((i = 0; i < n; i++)); do
    c=${line:i:1}
    if [ -n "$q" ]; then
      if [ "$c" = "\\" ] &&[ "$q" = '"' ]; then  # a backslash in double quotes escapes the next character; in single quotes it is literal
        out+=$c; i=$((i + 1)); c=${line:i:1}
      else
        [ "$c" != "$q" ] || q=""
      fi
      [ "$c" != $'\n' ] || c=" "
      out+=$c
      continue
    fi
    case "$c" in
      \\) out+=$c; i=$((i + 1)); out+=${line:i:1} ;;
      "'" | '"') q=$c; out+=$c ;;
      ';' | '|' | '&' | '(' | ')' | '`' | $'\n') out+=$'\n' ;;
      *) out+=$c ;;
    esac
  done
  printf '%s\n' "$out"
}

refuse() { REASON=$2; GUARD=$1; }  # a guard objects: its name, then what to do instead

guard_shared_checkout() {
  local msg_wt="use a git worktree of your own in your scratchpad (git -C <checkout> worktree add <scratchpad path> -b <your-command>/<name> origin/<base>)"
  local seg words cur=$cwd t i n dir sub rest=() a path nm
  if [ "$tool" != Bash ]; then
    [ -n "$file" ] || return 0
    case "$tool" in Edit | Write | MultiEdit | NotebookEdit) ;; *) return 0 ;; esac
    is_shared "$(norm "$file")" &&
      refuse shared-checkout "$tool into $file is inside a shared checkout. Edit it in a git worktree of your own in your scratchpad instead"
    return 0
  fi
  while IFS= read -r seg; do
    read -r -a words <<<"${seg//[\'\"]/}"
    n=${#words[@]}; [ "$n" -gt 0 ] || continue
    if [ "${words[0]}" = cd ] && [ "$n" -gt 1 ]; then cur=$(norm "${words[1]}" "$cur"); continue; fi
    i=0
    while [ "$i" -lt "$n" ]; do
      case "${words[$i]}" in *=* | env | command | exec | sudo | time) i=$((i + 1)) ;; *) break ;; esac
    done
    [ "$i" -lt "$n" ] && [ "$(basename "${words[$i]}")" = git ] || continue
    i=$((i + 1)); dir=$cur
    while [ "$i" -lt "$n" ]; do
      case "${words[$i]}" in
        -C) i=$((i + 1)); [ "$i" -lt "$n" ] && dir=$(norm "${words[$i]}" "$dir") ;;
        -c | --exec-path | --namespace) i=$((i + 1)) ;;
        -*) ;;
        *) break ;;
      esac
      i=$((i + 1))
    done
    [ "$i" -lt "$n" ] || continue
    sub=${words[$i]}; rest=("${words[@]:$((i + 1))}")
    if [ "$sub" = stash ]; then
      refuse shared-checkout "git stash is never used: every worktree of a repository shares one stash list, so it lands in the shared checkout. Commit to a throwaway branch in your worktree to set work aside"
      return 0
    fi
    in_sh=0; is_shared "$dir" && in_sh=1
    case "$sub" in
      switch | checkout | commit | reset | pull | merge | rebase | cherry-pick | revert | am | restore | clean)
        [ "$in_sh" = 1 ] && { refuse shared-checkout "git $sub in a shared checkout ($dir) would change what the humans and the other seats see: $msg_wt"; return 0; } ;;
      worktree)
        a=${rest[0]:-}
        case "$a" in
          prune | move | lock | repair)
            if [ "$in_sh" = 1 ] || repo_shared "$dir"; then refuse shared-checkout "git worktree $a touches the shared checkout's worktree metadata, which other seats' worktrees depend on. Leave it: use a new path or branch name, or ask the desk"; return 0; fi ;;
          remove)
            if { [ "$in_sh" = 1 ] || repo_shared "$dir"; }; then
              for ((t = 1; t < ${#rest[@]}; t++)); do case "${rest[$t]}" in --force | -f | -ff) refuse shared-checkout "git worktree remove --force can take another seat's worktree out of the shared checkout. Remove only your own, without --force, or ask the desk"; return 0 ;; esac; done
            fi ;;
          add)
            path=""
            for ((t = 1; t < ${#rest[@]}; t++)); do
              case "${rest[$t]}" in
                -b | -B) nm=${rest[$((t + 1))]:-}; t=$((t + 1))
                  if [ -n "$seat" ] && [ -n "$nm" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir"; }; then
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
        if [ -n "$seat" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir"; }; then
          local seen_remote=0 dst
          for t in "${rest[@]}"; do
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
        if [ -n "$seat" ] && { [ "$in_sh" = 1 ] || repo_shared "$dir"; }; then
          nm=""
          for t in "${rest[@]}"; do
            case "$t" in -d | -D | -m | -M | -c | -C | --delete | --move | --copy | -l | --list | -a | -r | --contains | --merged | --no-merged | --show-current | -u | --set-upstream-to | --unset-upstream) nm=""; break ;; -*) ;; *) [ -n "$nm" ] || nm=$t ;; esac
          done
          if [ -n "$nm" ]; then
            case "$nm" in "$seat"/*) ;; *) refuse shared-checkout "branch $nm is created in a shared checkout's repository without your prefix. Name it $seat/$nm"; return 0 ;; esac
          fi
        fi ;;
    esac
  done < <(split_cmd "$cmd")
  return 0
}

# is_protected BRANCH: BRANCH is named in wheelhouse.json "protected_branches".
is_protected() {
  local b=$1 p
  b=${b#+}; b=${b#refs/heads/}
  for p in ${protected[@]+"${protected[@]}"}; do [ "$b" != "$p" ] || return 0; done
  return 1
}

guard_outward() {
  local msg_pr="open a draft pull request and ask for the merge through the inbox (inbox.sh assign --kind merge); a human merges, releases and publishes"
  local seg words n i t sub dir a w seen_remote refspec dst cur
  case "$tool" in
    *merge_pull_request)
      refuse outward "$tool merges a pull request, and a seat never merges: $msg_pr"; return 0 ;;
    *push_files | *create_or_update_file | *delete_file)
      local br
      br=$(jq -r '.tool_input.branch // ""' <<<"$payload" 2>/dev/null)
      if [ -z "$br" ] || is_protected "$br"; then
        refuse outward "$tool pushes to ${br:-the default branch}, a protected branch. Push to a branch of your own and $msg_pr"; return 0
      fi
      return 0 ;;
  esac
  [ "$tool" = Bash ] || return 0
  while IFS= read -r seg; do
    read -r -a words <<<"${seg//[\'\"]/}"
    n=${#words[@]}; [ "$n" -gt 0 ] || continue
    i=0
    while [ "$i" -lt "$n" ]; do
      case "${words[$i]}" in *=* | env | command | exec | sudo | time) i=$((i + 1)) ;; *) break ;; esac
    done
    [ "$i" -lt "$n" ] || continue
    case "$(basename "${words[$i]}")" in
      gh)
        local pos=()
        for ((t = i + 1; t < n; t++)); do
          case "${words[$t]}" in
            -R | --repo | --hostname) t=$((t + 1)) ;;
            -*) ;;
            *) pos+=("${words[$t]}") ;;
          esac
        done
        case "${pos[0]:-} ${pos[1]:-}" in
          "pr merge") refuse outward "gh pr merge merges a pull request, and a seat never merges: $msg_pr"; return 0 ;;
          "release create") refuse outward "gh release create publishes a release, and a seat never releases: $msg_pr"; return 0 ;;
        esac ;;
      npm | pnpm | yarn | cargo | uv | poetry | twine | gem)
        local tool_name
        tool_name=$(basename "${words[$i]}")
        for ((t = i + 1; t < n; t++)); do
          case "${words[$t]}" in
            -*) continue ;;
            publish) refuse outward "$tool_name publish publishes a package, and a seat never publishes: $msg_pr"; return 0 ;;
            upload) [ "$tool_name" != twine ] || { refuse outward "twine upload publishes a package, and a seat never publishes: $msg_pr"; return 0; } ;;
            push) [ "$tool_name" != gem ] || { refuse outward "gem push publishes a package, and a seat never publishes: $msg_pr"; return 0; } ;;
          esac
          { [ "$tool_name" = yarn ] && [ "${words[$t]}" = npm ]; } || break
        done ;;
      git)
        i=$((i + 1)); dir=$cwd
        while [ "$i" -lt "$n" ]; do
          case "${words[$i]}" in
            -C) i=$((i + 1)); [ "$i" -lt "$n" ] && dir=$(norm "${words[$i]}" "$dir") ;;
            -c | --exec-path | --namespace) i=$((i + 1)) ;;
            -*) ;;
            *) break ;;
          esac
          i=$((i + 1))
        done
        [ "$i" -lt "$n" ] && [ "${words[$i]}" = push ] || continue
        seen_remote=0 refspec=0
        for ((t = i + 1; t < n; t++)); do
          w=${words[$t]}
          case "$w" in
            --tags | --follow-tags | --tag)
              refuse outward "git push $w pushes a tag, and a seat never tags a release: $msg_pr"; return 0 ;;
            --all | --mirror)
              refuse outward "git push $w pushes every branch, protected ones included. Push your own branch by name and $msg_pr"; return 0 ;;
            --delete | -d) refspec=1 ;;
            --repo | --receive-pack | --exec | -o | --push-option) t=$((t + 1)); continue ;;
            --repo=* | --receive-pack=* | --exec=* | --push-option=*) continue ;;
            -*) continue ;;
          esac
          [ "$seen_remote" = 1 ] || { seen_remote=1; [ "$w" != tag ] || { refuse outward "git push tag pushes a tag, and a seat never tags a release: $msg_pr"; return 0; }; continue; }
          [ "$w" != tag ] || { refuse outward "git push tag pushes a tag, and a seat never tags a release: $msg_pr"; return 0; }
          refspec=1
          dst=${w#+}; dst=${dst##*:}
          case "$dst" in
            refs/tags/*) refuse outward "git push of $w pushes a tag, and a seat never tags a release: $msg_pr"; return 0 ;;
            HEAD | @) # the current branch, by another name
              cur=$(limited git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null)
              [ -z "$cur" ] || dst=$cur ;;
          esac
          if [ -n "$dst" ] && limited git -C "$dir" show-ref --verify -q "refs/tags/$dst" 2>/dev/null; then
            refuse outward "git push of $w pushes the tag $dst, and a seat never tags a release: $msg_pr"; return 0
          fi
          if is_protected "$dst"; then
            refuse outward "git push of $w updates the protected branch ${dst#refs/heads/}. Push a branch of your own and $msg_pr"; return 0
          fi
        done
        if [ "$refspec" = 0 ] && [ "${#protected[@]}" -gt 0 ]; then
          cur=$(limited git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null)
          if [ -n "$cur" ] && is_protected "$cur"; then
            refuse outward "git push from the protected branch $cur updates it. Push a branch of your own and $msg_pr"; return 0
          fi
        fi ;;
    esac
  done < <(split_cmd "$cmd")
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
        case "${line:i+1:1}" in '"' | '\\' | '$' | '`') i=$((i + 1)); cur+=${line:i:1} ;; *) cur+=$c ;; esac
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
  local w=() t i n sub1 sub2 label body have f v bf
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
        "pr create") refuse pr "gh pr create is not used: $msg_open"; return 0 ;;
        "pr comment" | "pr review" | "issue comment")
          have=0; body=""; f=""; bf=0
          local j=$((i + 2))
          while [ "$j" -lt "$n" ]; do
            case "${w[$j]}" in
              --body | -b) have=1; body=${w[$((j + 1))]:-}; j=$((j + 1)) ;;
              --body=*) have=1; body=${w[$j]#--body=} ;;
              --body-file | -F) bf=1; f=${w[$((j + 1))]:-}; j=$((j + 1)) ;;
              --body-file=*) bf=1; f=${w[$j]#--body-file=} ;;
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
          [ -z "$GUARD" ] || return 0 ;;
      esac
    fi
    w=(); hd=""
  done
  return 0
}

# Which guards look at which tool: Bash commands and file edits, the GitHub MCP tools that merge or push, and the ones that post a body.
case "$tool" in Bash | Edit | Write | MultiEdit | NotebookEdit | *merge_pull_request | *push_files | *create_or_update_file | *delete_file | *create_pull_request | *add_issue_comment | *create_pull_request_review) ;; *) exit 0 ;; esac

GUARD="" REASON=""
guard_shared_checkout
[ -n "$GUARD" ] || guard_outward
[ -n "$GUARD" ] || guard_pr
[ -n "$GUARD" ] || exit 0

# The effective mode: the guard's override, else the file's mode; an unreadable file blocks.
eff=block
if [ "$conf_ok" = 1 ]; then
  eff=$(jq -r --arg g "$GUARD" --arg m "$mode" '.[$g] // $m' <<<"$overrides")
fi

if [ "$eff" = log ]; then
  echo "guard $GUARD (log mode, the call runs): $REASON" >&2
  logfile=${WHEELHOUSE_GUARD_LOG:-}
  [ -n "$logfile" ] || { [ -n "$root" ] && logfile=$root/.wheelhouse/guard.log; }
  if [ -n "$logfile" ]; then
    what=$cmd; [ "$tool" = Bash ] || what="$tool $file"
    mkdir -p "$(dirname "$logfile")" 2>/dev/null &&
      printf '%s %s %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${seat:-unknown}" "$GUARD" "$(tr '\n' ' ' <<<"$what")" >>"$logfile"
  fi
  exit 0
fi

echo "guard $GUARD refused this call: $REASON" >&2
exit 2
