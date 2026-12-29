#!/usr/bin/env bash
# orders.sh: the Wheelhouse's standing orders in force (assistants #565), read from
# standing-orders.json on origin/main, never from a working tree or a local branch, so an order counts only
# once it is merged. What that depends on: ../references/standing-orders.md, "What an order depends on".
#
# Usage: orders.sh [--dir <wheelhouse repo>] [--no-fetch]
#
# It fetches origin's main first, so a withdrawn order stops at once; --no-fetch reads the ref as it
# stands (for a read that changes nothing, never for permission).
# Prints {orders: [...in force], problems: [...orders ignored, and why], error: null or why nothing could
# be read}. No origin remote, or no file on origin/main, is no orders and no error. An order past its end
# time, or with a field missing or not understood, is not in force. Exit: 0 read, 1 bad arguments, 3 the
# orders could not be read (no permission).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=wheelhouse-lib.sh
[ -f "$here/wheelhouse-lib.sh" ] && . "$here/wheelhouse-lib.sh"
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0" >&2; exit 3; }
# shellcheck disable=SC2034 # read by wheelhouse-lib.sh
WL_PREFIX="orders: "

dir="." fetch=1
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || die 1 "--dir needs a value"; dir=$2; shift 2 ;;
    --no-fetch) fetch=0; shift ;;
    -h | --help) sed -n 2,15p "$0"; exit 0 ;;
    *) die 1 "unknown argument: $1" ;;
  esac
done
need git
need jq
[ -d "$dir" ] || die 1 "no such directory: $dir"
secs=${WL_ORDERS_SECS:-10}
export GIT_NO_REPLACE_OBJECTS=1 # a `git replace` of the file, its tree or its commit changes nothing here

none() { echo '{"orders":[],"problems":[],"error":null}'; exit 0; }
fail() { jq -nc --arg e "$1" '{orders: [], problems: [], error: $e}'; exit 3; }

git -C "$dir" remote get-url origin >/dev/null 2>&1 || none
if [ "$fetch" = 1 ]; then
  GIT_TERMINAL_PROMPT=0 limited "$secs" git -C "$dir" fetch -q origin +refs/heads/main:refs/remotes/origin/main >/dev/null 2>&1 ||
    fail "origin's main could not be fetched"
fi
ref=refs/remotes/origin/main
git -C "$dir" rev-parse -q --verify "$ref" >/dev/null 2>&1 || none
listed=$(git -C "$dir" ls-tree "$ref" -- standing-orders.json 2>/dev/null) || fail "origin/main could not be read"
[ -n "$listed" ] || none
text=$(git -C "$dir" show "$ref:./standing-orders.json" 2>/dev/null) || fail "standing-orders.json on origin/main could not be read"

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

jq -ce "$ORDERS_FILTER" <<<"$text" 2>/dev/null || fail "standing-orders.json on origin/main is not a JSON object with an orders list"
