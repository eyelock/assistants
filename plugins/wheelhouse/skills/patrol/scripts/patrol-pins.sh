#!/usr/bin/env bash
# The pin bumps due in a Wheelhouse: one job, run by patrol.sh from the Wheelhouse's folder (or by hand
# from it). It reads the desk's .agents/harness/plugin.json and every harnesses/*/.agents/harness/plugin.json,
# finds each GitHub git include pinned to a full commit, reads the repository's release tags once
# (git ls-remote), and prints one JSON line for each include URL and pin whose repository has a newer
# release of the pin's own tag family (patrol-pins.jq says which):
#   {kind: "pin-bump-due", repo, url, pinned, pinned_tag, tag, commit, seats, manifests, title}
# seats and manifests list every seat and manifest that holds that pin, so one bump bead covers it.
# A repository git could not read is {kind: "error", repo, detail}. Prints nothing when every pin is current.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
need jq
need git

manifests=()
[ -f .agents/harness/plugin.json ] && manifests+=(.agents/harness/plugin.json)
for m in harnesses/*/.agents/harness/plugin.json; do [ -f "$m" ] && manifests+=("$m"); done
[ ${#manifests[@]} -gt 0 ] || exit 0

pins=$(for m in "${manifests[@]}"; do
  if [[ "$m" == harnesses/* ]]; then seat="${m#harnesses/}"; seat="${seat%%/*}"; else seat=desk; fi
  jq -r --arg seat "$seat" --arg m "$m" '.. | objects | select(has("git") and has("ref"))
    | select((.git | type == "string") and (.ref | type == "string"))
    | select((.git | test("^https://github\\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")) and (.ref | test("^[0-9a-f]{40}$")))
    | [.git, .ref, $seat, $m] | @tsv' "$m" 2>/dev/null
done | sort -u)
[ -n "$pins" ] || exit 0

# One ls-remote for each repository, however many seats pin it, held in a variable (no temp file);
# one line for each seat and manifest that holds a pin that is behind, then grouped by repository and pin.
rows=""
while IFS= read -r url; do
  repo="${url#https://github.com/}"; repo="${repo%.git}"
  tags=$(limited "$WL_GH_SECS" git ls-remote --tags "$url" 2>&1) || {
    jq -nc --arg r "$repo" --arg d "git ls-remote: $(printf '%s\n' "$tags" | head -1)" '{kind: "error", repo: $r, detail: $d}'
    continue
  }
  while IFS=$'\t' read -r pin; do
    hit=$(jq -Rsc --arg pin "$pin" -f "$here/patrol-pins.jq" <<<"$tags" 2>/dev/null) || continue
    [ -n "$hit" ] && [ "$hit" != null ] || continue
    while IFS=$'\t' read -r seat m; do
      rows="$rows$(jq -nc --arg seat "$seat" --arg repo "$repo" --arg pin "$pin" --arg m "$m" --argjson hit "$hit" \
        '{seat: $seat, repo: $repo, pinned: $pin, pinned_tag: $hit.pinned_tag, tag: $hit.tag, commit: $hit.commit, manifest: $m}')
"
    done < <(awk -F'\t' -v u="$url" -v p="$pin" '$1 == u && $2 == p {print $3 "\t" $4}' <<<"$pins")
  done < <(awk -F'\t' -v u="$url" '$1 == u {print $2}' <<<"$pins" | sort -u)
done < <(cut -f1 <<<"$pins" | sort -u)

[ -z "$rows" ] || jq -sc 'group_by([.repo, .pinned, .tag])[]
  | {kind: "pin-bump-due", repo: .[0].repo, url: ("https://github.com/" + .[0].repo), pinned: .[0].pinned,
     pinned_tag: .[0].pinned_tag, tag: .[0].tag, commit: .[0].commit,
     seats: (map(.seat) | unique), manifests: (map(.manifest) | unique), title: ("Bump " + .[0].repo + " pin to " + .[0].tag)}' <<<"$rows"
