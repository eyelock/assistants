# Shortens the JSON from wake.sh before render-wake.jq lays it out, and adds leftOut: the "X of Y" text for
# what was left out. Run as: jq --arg memsh <path to memory.sh> -f limit-wake.jq <<<"$json"
# The block is read into every new session, so each section shows a few short entries, says how many
# there are in full. wake.sh cuts a block that is still too long.
def cut(n): if type == "string" and length > n then .[0:n - 1] + "…" else . end;
# The "(waiting on PR <url>)" mark of a title is kept whole; only the words before it are cut.
def cut_title(n): ((capture("^(?<t>.*?)(?<m> \\((waiting on PR |PR noted: )[^)]*\\))$") // null) as $c
  | if $c then ($c.t | cut(n)) + $c.m else cut(n) end);
def few(n; f): if . == null then . else (.[:n] | map(f)) end;
def shrink:
  (.group == "desk") as $desk
  | ((((.inProgress // []) | length) + ((.assigned // []) | length)) > 0) as $busy
  | .handoff |= cut(if $desk then 400 else 800 end)
  | .identity |= cut(600)
  | .facts |= few(5; gsub("\n"; " ") | cut(80))
  | .kudos |= few(3; cut(60))
  | .record |= few(3; cut(60))
  | .closeNotes |= few(3; .note |= cut(80))
  | .inProgress |= few(3; cut_title(80))
  | .assigned |= few(3; cut(80))
  | .unassignedReady |= few(if $busy and ($desk | not) then 3 else 4 end; cut(70))
  | if .asks.asks? then .asks.asks |= few(4; .title |= cut(60)) else . end
  | if .asks.reports? then .asks.reports |= (sort_by(.at) | reverse | few(5; (.title | cut(80)) as $t | .title = $t | .text = $t)) else . end
  | if .inbox.humans? then .inbox.humans |= map(
      (if .beads then .beads |= (map(.title |= cut(60)) | (map(select(.kind != "report")) | .[:3]) + (map(select(.kind == "report")) | .[:2])) else . end)
      | (if .notes then .notes |= few(2; .content |= cut(80)) else . end)
      | (if .held then .held |= few(2; .title |= cut(60)) else . end)
      | (if .merged then .merged |= few(2; .title |= cut(60)) else . end)
      | (if .closed then .closed |= few(2; .title |= cut(60)) else . end)
      | (if .ready then .ready |= few(2; .title |= cut(60)) else . end))
    else . end;
# What was left out: one line per section that holds more than it shows.
def left_out($full; $shown):
  def row(name; total; seen; how; more): if (total // 0) > seen then "- \(name): \(seen) of \(total)\(if more then "+" else "" end). \(how)" else empty end;
  def row(name; total; seen; how): row(name; total; seen; how; false);
  def size(f): f // [] | length;
  def inbox(h): h as $h | ($shown.inbox.humans | map(select(.name == $h.name)) | first) as $s
    | [["beads", "waiting"], ["notes", "notes"], ["held", "held"], ["merged", "merged"], ["closed", "closed unmerged"], ["ready", "ready to merge"]]
    | map(.[1] as $what | ($h[.[0]] // [] | length) as $t | ($s[.[0]] // [] | length) as $n | select($t > $n) | "\($what) \($n) of \($t)")
    | if length == 0 then empty else "- For \($h.name): \(join(", ")). `inbox.sh show` lists them all." end;
  [ ($full.inbox.humans? // [] | .[] | inbox(.)),
  row("Kudos"; $full.totals.kudos; $shown.kudos | size(.); "`memory.sh recall --seat \($full.seat) --kind kudos` shows more."; $full.totals.ownCapped == true),
    row("Closed beads"; $full.totals.closed; $shown.record | size(.); "`bd list --status closed --assignee \($full.seat)` lists them."),
    row("Reports"; $full.asks.reports | size(.); $shown.asks.reports | size(.); "`ask.sh show` lists them."; ($full.asks.reports | size(.)) >= 200),
    row("Asks between seats"; $full.asks.asks | size(.); $shown.asks.asks | size(.); "`ask.sh show --all` lists them all."),
    row("Ready and unassigned"; $full.unassignedReady | size(.); $shown.unassignedReady | size(.); "`bd ready --unassigned` lists them all."),
    row("What the Wheelhouse knows"; $full.totals.facts // ($full.facts | size(.)); $shown.facts | size(.); "`memory.sh recall --shared --limit 200` shows more."; ($full.totals.facts // 0) >= 200),
    row("In progress, yours"; $full.inProgress | size(.); $shown.inProgress | size(.); "`bd list --status in_progress --assignee \($full.seat)` lists them all."),
    row("Assigned to you"; $full.assigned | size(.); $shown.assigned | size(.); "`bd ready --assignee \($full.seat)` lists them all."),
    row("Close notes"; $full.totals.closeNotes; $shown.closeNotes | size(.); "`memory.sh recall --seat \($full.seat) --kind close-note` shows more."; $full.totals.ownCapped == true),
    row("Handoff notes"; $full.totals.handoffs; (if $shown.handoff then 1 else 0 end); "`memory.sh recall --seat \($full.seat) --kind handoff` shows the rest."; $full.totals.ownCapped == true) ]
  | (if ([$shown.identity, $shown.handoff, ($shown.facts // [])[]] | any(type == "string" and endswith("…")))
       then . + ["- An entry ending in … is cut short. In full: `memory.sh recall --shared --limit 200`, or `memory.sh recall --seat \($full.seat) --kind identity` (or `handoff`)."] else . end)
  | if length == 0 then empty
    else "## How much you are seeing\n\nThese sections are cut short. If a total looks far too large for this Wheelhouse, say so when you reply.\n\n" + join("\n") + "\n\nmemory.sh is at \($memsh)." + "\n" end;

. as $full | shrink as $shown | $shown + {leftOut: ([left_out($full; $shown)] | first)}
