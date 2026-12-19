# report-render.jq: renders the report JSON as the board. Arguments: --argjson now, hours. Run by report.sh with jq -r.
def ago($s): ($s | if . < 0 then 0 else . end) | if . < 3600 then "\(. / 60 | floor)m" elif . < 172800 then "\(. / 3600 | floor)h" else "\(. / 86400 | floor)d" end;
def short: capture("github.com/(?<o>[^/]+)/(?<r>[^/]+)/(?:pull|issues)/(?<n>[0-9]+)") as $m | "[\($m.r) #\($m.n)](\(.))";
def trunc: if length > 90 then .[0:87] + "..." else . end;
def fold($n; $lines): ($lines[:$n]) + (if ($lines | length) > $n then ["- and \($lines | length - $n) more (report.sh --json)"] else [] end);
def sect($name; $read; $lines; $none):
  "## \($name)", (if ($read | not) then "COULD NOT READ: this section is unknown, not empty (see Could not read)." elif ($lines | length) == 0 then $none else $lines[] end), "";
"# Wheelhouse report, \($now | strftime("%Y-%m-%d %H:%M UTC")) (done since \(.sinceFrom))",
"",
(if (.unread | length) > 0 then "## Could not read", (.unread[] | "- \(.what): \(.why)"), "" else empty end),
sect("1. Needs you"; .needsYou.read;
  (fold(6; .needsYou.shown | map("- \(if .ready then "ready to merge: " else "" end)\(.id) \(.title | trunc)\(if .url then " " + (.url | short) else "" end) (waiting \(ago(.ageSeconds)); \(.assignee // "unassigned"))"))
    + (if (.needsYou.mergeRead | not) then ["- merge beads: COULD NOT READ the patrol snapshot, so which pull requests are ready to merge is unknown"]
       elif .needsYou.mergesHeld > 0 then ["- \(.needsYou.mergesHeld) merge beads wait on a pull request still in draft or not green: not yours yet"] else [] end));
  "Nothing waits on a human."),
sect("2. Blocked"; .blocked.read;
  (fold(5; .blocked.roots | map("- \(.id) \(.title | trunc) (\(.status), \(.assignee // "unassigned")) holds up \(.holds | length): \(.holds[:3] | join(", "))\(if (.holds | length) > 3 then ", ..." else "" end)\(if .since then "; waiting \(ago($now - .since))" else "" end)"))
    + (if .blocked.count > 0 then ["(\(.blocked.count) beads blocked in all; each line is a blocker that is not itself blocked)"] else [] end));
  "Nothing is blocked."),
sect("3. Stalled (no movement where there should be)"; .stalled.read;
  (fold(8; .stalled.items | map("- [\(.kind)] \(.text)")));
  "No stalls found."),
sect("4. In play"; .inPlay.read;
  (if (.inPlay.prs | length) == 0 then [] else
    ["- \(.inPlay.prs | length) open: " + (.inPlay.prs | group_by(.stage) | map("\(length) \(.[0].stage)") | join(", "))]
    + fold(6; .inPlay.prs | map(select(.stage == "awaiting review" or .stage == "fix needed" or .stage == "ready to merge" or .stage == "reviewed, no merge bead" or .stage == "reviewed, awaiting a decision")) | sort_by(.last // 0)
        | map("- \(.url | short) \(.title | trunc): \(.stage), owner \(.owner), \(if .last then ago($now - .last) + " idle" else "idle unknown" end), CI \(.ci)")) end);
  "No open pull requests."),
sect("5. Done since the last report"; .done.read;
  ((if (.done.beads | length) > 0 then ["- \(.done.beads | length) beads closed; latest: " + (.done.beads[:3] | map("\(.id) \(.title | trunc)") | join("; "))] else [] end)
    + (if .done.mergedRead | not then ["- merged pull requests: COULD NOT READ the patrol snapshot, so none can be listed"]
       elif (.done.mergedPrs | length) > 0 then ["- \(.done.mergedPrs | length) pull requests merged; latest: " + (.done.mergedPrs[:3] | map("\(.url | short)") | join("; "))] else [] end));
  "Nothing closed or merged since."),
(if .map then "---", .map else empty end)
