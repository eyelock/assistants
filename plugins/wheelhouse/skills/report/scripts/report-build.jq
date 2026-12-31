# report-build.jq: builds the report from the record. Arguments: --slurpfile beads ps patrol holds unread; --argjson now, since, hours, cap, map; --arg sincefrom. Run by report.sh.
def ts: if . == null or . == "" then null else (try (sub("\\.[0-9]+";"") | sub("\\+00:00$";"Z") | fromdateiso8601) catch null) end;
def ago($t): if $t == null then "unknown age" else
    (($now - $t) | if . < 0 then 0 else . end) as $s
    | if $s < 3600 then "\($s / 60 | floor)m" elif $s < 172800 then "\($s / 3600 | floor)h" else "\($s / 86400 | floor)d" end end;
def short: capture("github.com/(?<o>[^/]+)/(?<r>[^/]+)/(?:pull|issues)/(?<n>[0-9]+)") as $m
    | "[\($m.r) #\($m.n)](\(.))";
def trunc: if length > 90 then .[0:87] + "..." else . end;
def syn: "\(.id) \(.title | trunc)";
def lbl: (.labels // []);
def has($l): lbl | index($l);
# a CI bead is a fix only on a pull request (external_ref): a default-branch one opens its own, as work
def isci: has("source:ci") and ((.external_ref // "") | test("/pull/[0-9]+$"));
def isfix: has("review-fix") or isci or (.title | test("^([a-z]+ #[0-9]+ )?review fix"; "i"));
def verdict: [(.notes // "") | split("\n")[] | select(test("^review [0-9a-f]{7} (✅|❌|❓)"))] | last // "";
def prurl: ([(.notes // "") | scan("PR: (https://github.com/[^ \\n]+/pull/[0-9]+)") | .[0]] | first) // (if (.external_ref // "") | test("/pull/[0-9]+$") then .external_ref else null end);
($beads[0]) as $all
| ($unread | map(.what)) as $unreadwhat
| def unread($w): ($unreadwhat | index($w)) != null;
($all | map(select(.status != "closed")) | map({key: .id, value: true}) | from_entries) as $open
| ($all | map(select(.status != "closed"))) as $live
| def isnoise: ((lbl | map(select(. == "inbox" or . == "ask" or . == "retro" or . == "hold" or startswith("session:") or startswith("inbox:"))) | length) > 0) or .issue_type == "epic";
# pull requests
([$patrol[0].repos // {} | to_entries[] | .key as $repo | .value.prs // {} | to_entries[] | .value + {repo: $repo, num: .key}]) as $prs
| ($prs | map(select(.state == "OPEN"))) as $openprs
| def related($url): $all | map(select(prurl == $url));
# 1 needs you
($live | map(select(has("inbox")))) as $inbox
| ($inbox | map(. as $b | (($b.external_ref // "") ) as $u
    | ($openprs | map(select(.url == $u)) | first) as $pr
    | . + {ismerge: ($b | has("inbox:merge")), prready: ($pr != null and ($pr.draft | not) and $pr.ci == "success")})) as $inb2
| ($inb2 | map(select(.ismerge)) | length) as $mergecount
| ($inb2 | map(select(.ismerge and (.prready | not))) | length) as $mergehold
| ($inb2 | map(select((.ismerge | not) or .prready)) | sort_by(.created_at)) as $needs
# 2 blocked
| ($live | map(select(.issue_type != "epic" and (has("inbox") | not) and (has("ask") | not)))
    | map(. as $b | ((.dependencies // []) | map(select(.type == "blocks" and $open[.depends_on_id]))) as $bl
        | select(($bl | length) > 0)
        | {id, title, blockers: ($bl | map(.depends_on_id)),
           since: ([$bl[] | .created_at | ts] | map(select(. != null)) | max // ($b.updated_at | ts))})) as $blocked
| ($blocked | map({key: .id, value: true}) | from_entries) as $isblocked
| ($blocked | map(. as $b | .blockers[] | {root: ., held: $b.id, since: $b.since}) | group_by(.root)
    | map(select($isblocked[.[0].root] | not) | .[0].root as $r
        | ($all | map(select(.id == $r)) | first) as $rb
        | {id: $r, title: ($rb.title // "?"), assignee: ($rb.assignee // null), status: ($rb.status // "?"),
           holds: (map(.held) | unique), since: (map(.since) | map(select(. != null)) | min)})
    | sort_by(-(.holds | length))) as $roots
# in play + stall inputs
| ($openprs | map(. as $p
    | ($all | map(select(prurl == $p.url or .external_ref == $p.url))) as $rel
    | ($rel | map(select((isfix | not) and (has("review") or (.title | test("^Review ")))))) as $rv
    | ($rel | map(select(isfix))) as $fx
    | ($rel | map(select(has("inbox:merge") and .status != "closed"))) as $mg
    | ($rel | map(select((isfix or has("review") or has("inbox") or (.title | test("^Review "))) | not))) as $work
    | ([$work[] | verdict | select(. != "")] | last // "") as $vnote
    | ($vnote | if test("^review [0-9a-f]{7}") then capture("^review (?<s>[0-9a-f]{7})").s else null end) as $vsha
    | (($p.head // "") as $h | $vsha != null and $h != "" and ($h[0:7] != $vsha)) as $vmoved
    | (if $vmoved then "" else ($vnote | if test("✅") then "ok" elif test("❌") then "fix" elif test("❓") then "ask" else "" end) end) as $vk
    | ($rv | map(select(.status != "closed"))) as $rvopen
    | ($fx | map(select(.status != "closed"))) as $fxlive
    # a CI bead stays open until the merge: with its PR note and green CI, its fix is no longer owed
    | ($fxlive | map(select((isci and prurl == $p.url and ((.notes // "") | test("PR: https://")) and $p.ci == "success") | not))) as $fxopen
    | ($rel | map(.updated_at | ts) | map(select(. != null)) | max) as $last
    | {url, repo, num, title, draft, ci, merge, patrolStalled: .stalled, last: $last,
       owner: (([$fxlive[].assignee, $work[].assignee] | map(select(. != null)) | first) // ($work[0].assignee // "unowned")),
       beads: ($rel | map(select(.status != "closed") | .id)),
       hasReview: (($rv | length > 0) or $vk != ""), hasMerge: (($mg | length > 0) or $vk == "ok"), mergeBead: ($mg | length > 0), verdict: $vk, openReview: ($rvopen | length > 0),
       openFix: ($fxopen | length > 0),
       fixPushed: ($fxopen | any((.notes // "") | test("push|fixed|re-review"; "i"))),
       stage: (if ($fxopen | length) > 0 then "fix needed"
               elif ($rvopen | length) > 0 then "in review"
               elif $vk == "fix" then "fix needed"
               elif $vk == "ask" then "reviewed, awaiting a decision"
               elif ($p.draft | not) and (($mg | length) > 0 or $vk == "ok") then "ready to merge"
               elif ($p.draft | not) and ($rv | length) > 0 then "reviewed, no merge bead"
               elif ($p.draft | not) then "awaiting review"
               elif ($rv | length) == 0 and ($work | any(prurl == $p.url)) then "awaiting review"
               else "building" end)})) as $play
# a pull request out of draft, green, whose work bead's latest review note is a ✅ and with no merge bead: a human merges it
| ($play | map(select(.verdict == "ok" and (.draft | not) and .ci == "success" and (.mergeBead | not))
    | {id: (.beads[0] // "?"), title, assignee: .owner, ageSeconds: ($now - (.last // $now)), merge: true, ready: true, url})) as $rdy
# stalled
| ($live | map(select(.status == "in_progress" and (isnoise | not)))) as $busy
| (($busy | map(.assignee) | unique | length)) as $nbusy
| (($cap - $nbusy) | if . < 0 then 0 else . end) as $free
| ($live | map(select(.status == "open" and (isnoise | not) and .assignee == null
      and (((.dependencies // []) | map(select(.type == "blocks" and $open[.depends_on_id])) | length) == 0)))
    | sort_by(.priority)) as $ready
| ($play | map(select(.last != null and ($now - .last) > $hours * 3600))) as $stalepr
| ($ps[0].sessions // [] | map(select(.status == "live" and .ended != true) | .harness)) as $harnesses
| ($holds[0] // [] | map(. as $h | $h.seat as $seat
    | ($h.started | ts) as $t
    | ($busy | map(select(.assignee == $seat) | .updated_at | ts) | max) as $act
    | select(($harnesses | index("local--\($seat)")) == null
             and ($t != null and ($now - $t) > $hours * 3600)
             and ($act == null or ($now - $act) > $hours * 3600))
    | {seat: $seat, since: $t})) as $deadseat
| ($patrol[0].at // null) as $pat | ($patrol[0].interval_minutes // 5) as $pint
| ($pat != null and ($now - $pat) > 2 * $pint * 60) as $patstale
| ([
    (if $free > 0 and ($ready | length) > 0 then
       {kind: "idle", key: "", text: ("\($ready | length) ready beads and \($free) free worker slots (of \($cap)): " + ($ready[:5] | map(syn) | join("; ")) + (if ($ready | length) > 5 then "; and \($ready | length - 5) more" else "" end))} else empty end),
    ($stalepr[] | {kind: "stale-pr", key: .url, text: "\(.url | short) (\(.title | trunc)) has had no movement for \(ago(.last)); owner \(.owner); beads \(.beads | join(", ") | if . == "" then "none" else . end)"}),
    ($play[] | select(.fixPushed and (.openReview | not)) | {kind: "no-rereview", key: .url, text: "\(.url | short): a review fix looks pushed (a bead note says so) and no re-review is open; fix beads \(.beads | join(", "))"}),
    ($play[] | select(.stage == "awaiting review" and (.hasReview | not) and (.hasMerge | not)) | {kind: "no-review", key: .url, text: "\(.url | short) (\(.title | trunc)) is \(if .draft then "a draft whose worker has opened it (a PR: note)" else "out of draft" end) with no review bead"}),
    ($deadseat[] | {kind: "dead-session", key: .seat, text: "seat \(.seat) has held its session for \(ago(.since)) (.wheelhouse/sessions/\(.seat).json) and ynh ps shows no session local--\(.seat); a delegate runs under its parent harness, so check before forcing"}),
    (if $patstale then {kind: "patrol-old", key: "", text: "the patrol snapshot is \(ago($pat)) old (interval \($pint)m): the pull request and CI facts here may be out of date"} else empty end)
  ]) as $stalled
# done
| ($all | map(select(.status == "closed" and ((.closed_at // .updated_at) | ts) != null and ((.closed_at // .updated_at) | ts) >= $since and ((has("inbox") or has("ask") or (lbl | any(startswith("session:")))) | not))
      | {id, title, assignee, at: ((.closed_at // .updated_at) | ts)}) | sort_by(.at) | reverse) as $done
# the patrol keeps no merge times: a merged pull request counts when a bead naming it closed since
# (the record can say no more than that)
| ($prs | map(select(.state == "MERGED") | . as $p
    | select($all | any((prurl == $p.url or .external_ref == $p.url) and .status == "closed" and ((.closed_at // .updated_at) | ts) != null and ((.closed_at // .updated_at) | ts) >= $since))
    | {url, title})) as $merged
| {generatedAt: $now, since: $since, sinceFrom: $sincefrom, unread: $unread,
   needsYou: {read: (unread("beads") | not), mergeRead: ((unread("beads") or unread("patrol snapshot")) | not), shown: (($needs | map({id, title, assignee, ageSeconds: ($now - (.created_at | ts)), merge: .ismerge, url: (.external_ref // null)})) + $rdy), mergesHeld: $mergehold, mergeBeads: $mergecount},
   blocked: {read: (unread("beads") | not), count: ($blocked | length), roots: $roots, items: $blocked},
   stalled: {read: ((unread("beads") or unread("patrol snapshot") or unread("ynh ps")) | not), items: $stalled},
   inPlay: {read: (unread("patrol snapshot") | not), prs: $play},
   done: {read: (unread("beads") | not), mergedRead: ((unread("beads") or unread("patrol snapshot")) | not), beads: $done, mergedPrs: $merged}, map: $map}
