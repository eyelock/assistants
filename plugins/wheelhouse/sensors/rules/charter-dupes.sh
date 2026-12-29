#!/usr/bin/env bash
# Rule sensor charter-dupes: a rule block is repeated in more than one seat's charter, or a charter has copied one back
# from a skill. The rules every seat shares live once, in the shared conduct skills (`conduct_skills` in
# wheelhouse.json, default seat-conduct and worker-conduct); a charter keeps who the seat is, its mandate, what it
# may and may not do, where out-of-mandate work goes, and one pointer line to the skills. A rule changed in a
# charter copy would otherwise have to be changed in every other one.
#
# Each charter (harnesses/*/AGENTS.md) is cut into paragraphs, the seat's own name is read as <seat> where a rule
# uses it ("--actor weller", "seat/weller", "scratch/weller", "`weller`", "weller/pr-"), and each paragraph is cut
# into sentences. A sentence of at least 60 characters that two or more charters hold, or that a charter shares with
# a skill, is a violation. Two skills sharing a sentence are not counted. The skills compared are the plugin's own
# (beside these sensors) and the Wheelhouse's own .agents/skills/ (SKILL.md and references/*.md).
#
# Not counted: a paragraph that starts **Mandate:**, **You may:** or **You may not:**, the "# Name" title and the
# "You are ..." line, which each charter words for itself and roles may share; and, in a paragraph naming a conduct
# skill, the pointer's own sentences (the "**Conduct.**" opener and any sentence naming a conduct skill, or starting
# "load it whenever" or "When something is outside your mandate"). The constitution (AGENTS.md) is not compared: it
# keeps the rules for the record.
#
# Run in the Wheelhouse repository's root (the tree under test, as `ynh check` does). Plain bash, awk and jq: runs
# without ynh. Prints one line per repeated sentence and exits 1 if there are any; exits 3 when jq is missing.
set -uo pipefail

[ "${1:-}" != "--help" ] || { echo "Usage: charter-dupes.sh   (run in a Wheelhouse repository's root; prints one line per rule sentence repeated across charters or copied from a skill, exits 1 if any)"; exit 0; }
command -v jq >/dev/null 2>&1 || { echo "jq is not installed" >&2; exit 3; }

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lib="$here/../../skills/work-graph/scripts/wheelhouse-lib.sh"
[ -f "$lib" ] || { echo "the plugin's work-graph skill is not beside the sensors" >&2; exit 3; }
# shellcheck source=../../skills/work-graph/scripts/wheelhouse-lib.sh
. "$lib"

conduct=$(wl_conf conduct_skills .) || { echo "wheelhouse.json: not a JSON object. Fix: make it a JSON object such as {\"memory\": \"ynm\"}"; exit 1; }
jq -e 'type == "array" and all(.[]; type == "string" and length > 0)' <<<"$conduct" >/dev/null 2>&1 || {
  echo "wheelhouse.json: conduct_skills must be a list of skill names. Fix: write it as [\"seat-conduct\", \"worker-conduct\"]"
  exit 1
}
conduct_names=$(jq -r '.[]' <<<"$conduct" | paste -sd, -)
min=60

charters=()
for f in harnesses/*/AGENTS.md; do
  [ -f "$f" ] && charters+=("$f")
done
[ "${#charters[@]}" -gt 0 ] || exit 0

extract_charter() {
  local f="$1" seat
  seat=$(basename "$(dirname "$f")")
  awk -v seat="$seat" -v min="$min" -v label="$f" -v names="$conduct_names" '
    BEGIN { nn = split(names, skill, ",") }
    function names_skill(s,   i) {
      for (i = 1; i <= nn; i++) if (index(s, "`" skill[i] "`") > 0) return 1
      return 0
    }
    function flush(   n, i, parts, sent) {
      if (para == "" || exempt) { para = ""; exempt = 0; pointer = 0; return }
      n = split(para, parts, /(\.|!|\?|:|;) +/)
      for (i = 1; i <= n; i++) {
        sent = parts[i]
        gsub(/^[ \t-]+|[ \t]+$/, "", sent)
        gsub(/^[0-9]+\. +/, "", sent)
        if (pointer && (sent ~ /^\*\*Conduct\.\*\*/ || names_skill(sent) || sent ~ /^load (it|them) whenever / || sent ~ /^When something is outside your mandate/)) continue
        if (length(sent) >= min) print sent "\t" label
      }
      para = ""; exempt = 0; pointer = 0
    }
    /^[ \t]*$/ { flush(); next }
    {
      line = $0
      if (para == "" && (line ~ /^\*\*Mandate:\*\*/ || line ~ /^\*\*You may:\*\*/ || line ~ /^\*\*You may not:\*\*/ || line ~ /^# / || line ~ /^You are /)) exempt = 1
      if (names_skill(line)) pointer = 1
      gsub("--actor " seat, "--actor <seat>", line)
      gsub("seat/" seat, "seat/<seat>", line)
      gsub("scratch/" seat, "scratch/<seat>", line)
      gsub("`" seat "`", "`<seat>`", line)
      gsub(seat "/pr-", "<seat>/pr-", line)
      gsub(/[ \t]+/, " ", line)
      para = (para == "" ? line : para " " line)
    }
    END { flush() }
  ' "$f"
}

extract_skill() {
  local f="$1" label="$2"
  awk -v label="$label" -v min="$min" '
    function flush(   n, i, parts, sent) {
      if (para == "") return
      n = split(para, parts, /(\.|!|\?|:|;) +/)
      for (i = 1; i <= n; i++) {
        sent = parts[i]
        gsub(/^[ \t-]+|[ \t]+$/, "", sent)
        gsub(/^[0-9]+\. +/, "", sent)
        if (length(sent) >= min) print sent "\t" label
      }
      para = ""
    }
    /^[ \t]*$/ { flush(); next }
    /^```/ { flush(); next }
    { line = $0; gsub("<command>", "<seat>", line); gsub(/[ \t]+/, " ", line); para = (para == "" ? line : para " " line) }
    END { flush() }
  ' "$f"
}

extract() {
  local f root name
  for f in "${charters[@]}"; do extract_charter "$f"; done
  for root in "$here/../../skills" .agents/skills; do
    for f in "$root"/*/SKILL.md "$root"/*/references/*.md; do
      [ -f "$f" ] || continue
      case "$f" in */references/*) name=$(basename "$(dirname "$(dirname "$f")")") ;; *) name=$(basename "$(dirname "$f")") ;; esac
      extract_skill "$f" "skill:$name"
    done
  done
}

dupes=$(extract | sort -u | awk -F'\t' '
  { held[$1] = (held[$1] == "" ? $2 : held[$1] ", " $2); count[$1]++; if ($2 !~ /^skill:/) charter[$1] = 1 }
  END { for (s in count) if (count[s] > 1 && charter[s]) printf "%s\t%s\n", held[s], s }' | sort)

[ -n "$dupes" ] || exit 0
while IFS=$'\t' read -r holders sentence; do
  echo "$holders: repeats the rule sentence \"$sentence\". Fix: keep one copy in a conduct skill (${conduct_names//,/, }) and delete it from the charters"
done <<<"$dupes"
exit 1
