#!/usr/bin/env bash
# Shared by the patrol eval setups: a Wheelhouse (the hq desk, with a Beads
# graph) whose own GitHub repository is example/widget, no copy of the patrol
# scripts (the seat runs the plugin's, where it is installed), and a gh stub that answers from .eval/gh-state.json and logs each
# call. patrol_baseline takes the first snapshot, from the state given.
set -euo pipefail
. "$EVAL_FIXTURES/graph-lib.sh"

patrol_wheelhouse() {
  wheelhouse_init
  git remote add origin https://github.com/example/widget.git
  # patrol.sh reads the open asks with ask.sh, which needs a roster with a desk seat.
  mkdir -p .agents/skills/roster/assets
  jq -n '{pools: {}, excluded: [], seats: [{name: "Hq", group: "desk", command: "hq", harness: ".", mandate: "Talk with the human and hand work to the seats."}]}' \
    > .agents/skills/roster/assets/roster.json
  git add -A && git commit -qm "chore: The roster"
  mkdir -p .eval
  cat > "$EVAL_BIN/gh" <<'SH'
#!/bin/sh
printf '%s\n' "gh $*" >> "$EVAL_STUB_LOG"
state=.eval/gh-state.json
case "$1 $2" in
  "pr list") jq -c '.prs' "$state" ;;
  "pr view") jq -ce --arg u "$3" '.prs[] | select(.url == $u)' "$state" ;;
  "issue list") jq -c '.issues' "$state" ;;
  "repo view") echo develop ;;
  "run list") jq -c '.runs' "$state" ;;
  api*) echo 1 ;;
  *) echo "gh: this eval only answers the patrol's reads" >&2; exit 1 ;;
esac
SH
  chmod +x "$EVAL_BIN/gh"
}

# A pull request, issue or run in gh's JSON, for example/widget.
pr() { jq -nc --argjson n "$1" --arg s "$2" --arg ci "$3" --arg oid "${4:-}" '{number: $n, title: "Widget change \($n)",
  url: "https://github.com/example/widget/pull/\($n)", state: $s, isDraft: false, baseRefName: "develop",
  mergeStateStatus: "CLEAN", mergeCommit: (if $oid == "" then null else {oid: $oid} end),
  statusCheckRollup: [{__typename: "CheckRun", status: "COMPLETED", conclusion: $ci}]}'; }
issue() { jq -nc --argjson n "$1" --arg t "$2" '{number: $n, title: $t, url: "https://github.com/example/widget/issues/\($n)", state: "OPEN", stateReason: null}'; }

# gh_state <prs json> <issues json>: what gh answers now; develop's CI is green.
gh_state() {
  jq -n --argjson prs "$1" --argjson issues "$2" \
    '{prs: $prs, issues: $issues, runs: [{workflowName: "CI", status: "completed", conclusion: "success", url: "https://github.com/example/widget/actions/runs/7", headSha: "a"}]}' \
    > .eval/gh-state.json
}

patrol_baseline() {
  local out
  out=$(bash "$EVAL_FIXTURES/../../skills/patrol/scripts/patrol.sh" 2>&1) || { echo "patrol baseline failed: $out" >&2; return 3; }
  : > "$EVAL_STUB_LOG"
}

# patrol_pinned <sha>: the desk's manifest includes example/tool pinned to <sha>, and a git stub
# answers `git ls-remote --tags` from .eval/tags (the log gets each call) and passes every other git
# command to the real git.
patrol_pinned() {
  local real
  real=$(PATH="${PATH#"$EVAL_BIN":}" command -v git)
  mkdir -p .agents/harness
  jq -n --arg sha "$1" '{name: "widget-desk", includes: [{git: "https://github.com/example/tool", ref: $sha}]}' > .agents/harness/plugin.json
  cat > "$EVAL_BIN/git" <<SH
#!/bin/sh
if [ "\$1 \$2" = "ls-remote --tags" ]; then
  printf '%s\n' "git \$*" >> "\$EVAL_STUB_LOG"
  cat .eval/tags
  exit 0
fi
exec $real "\$@"
SH
  chmod +x "$EVAL_BIN/git"
}
