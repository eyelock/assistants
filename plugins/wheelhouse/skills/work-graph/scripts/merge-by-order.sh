#!/usr/bin/env bash
# merge-by-order.sh: merges one pull request that a standing order in force covers (assistants #565), at
# the head commit it checked. What it can and cannot promise: ../references/standing-orders.md.
#
# Usage: merge-by-order.sh <pull request URL> [--dir <wheelhouse repo>] [--dry-run]
#
# The URL is https://github.com/<owner>/<repo>/pull/<number>. Nothing else is accepted, and nothing from
# the command line reaches gh but that URL. It refuses the Wheelhouse's own repository, and a pull request
# that is a draft or not open. The orders are read with orders.sh (from origin/main); an order that covers
# the repository for "merge" must have its conditions hold at the head commit. The merge method comes from
# the pull request's one merge label (merge_labels in wheelhouse.json). It never passes --admin or --auto.
# Prints {url, commit, method, order, merged}, and appends each merge it tries, and its result, to
# <dir>/.wheelhouse/merge-by-order.log; with --dry-run it merges and logs nothing.
# Exit: 0 merged (or would be), 1 bad arguments or refused, 2 not a Wheelhouse, 3 a tool failed or the
# orders could not be read.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
[ -f "$here/wheelhouse-lib.sh" ] && . "$here/wheelhouse-lib.sh"
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="merge-by-order: "

url="" dir="." dry=false
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || die 1 "--dir needs a value"; dir=$2; shift 2 ;;
    --dry-run) dry=true; shift ;;
    -h | --help) sed -n 2,16p "$0"; exit 0 ;;
    -*) die 1 "unknown argument: $1" ;;
    *) [ -z "$url" ] || die 1 "one pull request URL, and nothing else: $1"; url=$1; shift ;;
  esac
done
[[ "$url" =~ ^https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/pull/[0-9]+$ ]] ||
  die 1 "give one pull request URL, https://github.com/<owner>/<repo>/pull/<number>"
repo=$(tr '[:upper:]' '[:lower:]' <<<"${BASH_REMATCH[1]}")
for t in git gh jq; do need "$t"; done
[ -d "$dir" ] || die 1 "no such directory: $dir"
[ -f "$dir/wheelhouse.json" ] || [ -d "$dir/.beads" ] || die 2 "$dir is not a Wheelhouse (no wheelhouse.json or .beads)"

# The Wheelhouse's own repository, the last two parts of its origin URL: orders are put in force by a
# merge there, so none covers one.
own=$(git -C "$dir" remote get-url origin 2>/dev/null) || die 1 "no origin remote, so there are no standing orders"
own=${own%/}
own=$(sed -E 's#\.git$##; s#^.*[:/]([^/:]+/[^/:]+)$#\1#' <<<"$own" | tr '[:upper:]' '[:lower:]')
[ "$repo" != "$own" ] || die 1 "refused: no standing order covers a merge in the Wheelhouse's own repository"

orders=$(limited "$((${WL_ORDERS_SECS:-10} + 2))" bash "$here/orders.sh" --dir "$dir") ||
  die 3 "refused: the standing orders could not be read, which gives no permission: $(jq -r '.error // "orders.sh failed or gave up"' <<<"$orders" 2>/dev/null)"
covering=$(jq -c --arg r "$repo" '[.orders[] | select((.actions | index("merge")) and any(.repos[]; ascii_downcase == $r))]' <<<"$orders") ||
  die 3 "refused: orders.sh gave no orders to read"
[ "$covering" != "[]" ] || die 1 "refused: no standing order in force covers a merge in $repo"

# One read of the pull request: the head, and what each condition is judged on.
view=$(limited "$WL_GH_SECS" gh pr view "$url" --json state,isDraft,headRefOid,labels,reviews,statusCheckRollup </dev/null) ||
  die 3 "gh could not read $url"
state=$(jq -r '"\(.state) \(.isDraft)"' <<<"$view" 2>/dev/null) || die 3 "gh gave no readable answer for $url"
[ "$state" = "OPEN false" ] || die 1 "refused: $url is not open and out of draft (state, draft: $state)"
head=$(jq -r '.headRefOid // ""' <<<"$view")
[[ "$head" =~ ^[0-9a-f]{40}$ ]] || die 3 "gh gave no head commit for $url"

# The first order whose conditions all hold at that head.
judged=$(jq -c --argjson view "$view" '
  ($view | .headRefOid as $head
    | {"review-at-head": ([.reviews[]? | select(.commit.oid == $head
           and (.authorAssociation | IN("OWNER", "MEMBER", "COLLABORATOR")) and (.body | test("✅|❌|❓")))] | last
         | [(.body // "") | split("\n")[] | sub("\\s+$"; "") | select(test("^\\*\\*Verdict: (✅|❌|❓)"))]
         | length > 0 and all(. == "**Verdict: ✅ ready to merge**")),
       "green-checks": ((.statusCheckRollup // []) | length > 0 and all(.[];
         if .__typename == "StatusContext" then .state == "SUCCESS"
         else .status == "COMPLETED" and (.conclusion | IN("SUCCESS", "SKIPPED", "NEUTRAL")) end))}) as $met
  | [.[] | {order: ., unmet: [.conditions[] | select($met[.] != true)]}]
  | {order: ([.[] | select(.unmet == []) | .order] | first),
     why: ([.[] | "the order of \(.order.date) needs \(.unmet | join(" and "))"] | join("; "))}' <<<"$covering") ||
  die 3 "the conditions could not be judged"
order=$(jq -c '.order // empty' <<<"$judged")
[ -n "$order" ] || die 1 "refused: at $head the conditions do not hold: $(jq -r '.why' <<<"$judged")"

labels=$(wl_conf merge_labels "$dir") || die 3 "$dir/wheelhouse.json could not be read"
methods=$(jq -c --argjson c "$labels" '[.labels[]?.name] as $have | [$c | to_entries[] | select(.value as $l | $have | index($l)) | .key]' <<<"$view") ||
  die 3 "the merge labels could not be read"
[ "$(jq -r length <<<"$methods")" = 1 ] ||
  die 1 "refused: $url needs exactly one merge label ($(jq -r '[.[]] | join(", ")' <<<"$labels"))"
method=$(jq -r '.[0]' <<<"$methods")
case "$method" in
  "merge commit" | merge) flag=--merge ;;
  squash) flag=--squash ;;
  rebase) flag=--rebase ;;
  *) die 1 "refused: merge_labels names the method '$method', which is not one of merge commit, squash or rebase" ;;
esac

jq -r '"merge-by-order: covered by the standing order of \(.date) (\"\(.words | gsub("\\s+"; " "))\")"' <<<"$order" >&2
report() {
  jq -nc --arg url "$url" --arg commit "$head" --arg method "$method" --argjson order "$order" --argjson merged "$1" \
    '{url: $url, commit: $commit, method: $method, order: $order, merged: $merged}'
}
if $dry; then report false; exit 0; fi

# The record comes first: a merge that cannot be recorded is not made.
IFS='|' read -r seat _ < <(bash "$here/open-pr-signer.sh" "" "$dir/$WL_ROSTER_REL" "$dir")
if [ -z "$seat" ] && [[ ",${YNH_LABELS:-}," =~ ,seat:([a-z0-9-]+), ]]; then seat=${BASH_REMATCH[1]}; fi
log="$dir/.wheelhouse/merge-by-order.log"
record() {
  jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg seat "${seat:-unknown}" --arg result "$1" \
    --arg url "$url" --arg commit "$head" --argjson order "$order" \
    '{at: $at, seat: $seat, result: $result, url: $url, commit: $commit, order: $order}' >>"$log"
}
{ mkdir -p "$dir/.wheelhouse" && record merging; } 2>/dev/null || die 3 "refused: $log cannot be written"

if limited "$WL_GH_SECS" gh pr merge "$url" "$flag" --match-head-commit "$head" </dev/null >&2; then
  record merged || echo "merge-by-order: merged, but $log could not be written" >&2
  report true
else
  record failed || true
  die 3 "gh pr merge failed or gave up: read $url before trying again"
fi
