# Renders a wake block (wake.sh's JSON) as Markdown. Run as: jq -r --arg memsh <path to memory.sh> -f render-wake.jq <<<"$json"
# The JSON is what wake.sh prints by default; this only lays it out, and reads nothing else.
  def retire(id; why): "bash \($memsh) forget --id \(id) --reason \"\(why)\"";
  def list(xs; empty_text): if (xs | length) == 0 then empty_text else (xs | map("- " + .) | join("\n")) end;

  # The block is read into every new session, so each section shows a few short entries, says how many
  # there are in full, and the whole block is cut at $max characters.
  def cut(n): if type == "string" and length > n then .[0:n - 1] + "…" else . end;
  def few(n; f): if . == null then . else (.[:n] | map(f)) end;
  def shrink:
    (.group == "desk") as $desk
    | ((((.inProgress // []) | length) + ((.assigned // []) | length)) > 0) as $busy
    | .handoff |= cut(if $desk then 700 else 800 end)
    | .identity |= cut(800)
    | .facts |= few(if $desk then 6 else 5 end; gsub("\n"; " ") | cut(120))
    | .kudos |= few(3; cut(100))
    | .record |= few(3; cut(80))
    | .closeNotes |= few(3; .note |= cut(120))
    | .inProgress |= few(5; cut(120))
    | .assigned |= few(5; cut(100))
    | .unassignedReady |= few(if $busy and ($desk | not) then 3 else 5 end; cut(90))
    | if .asks.asks? then .asks.asks |= few(5; .title |= cut(70)) else . end
    | if .asks.reports? then .asks.reports |= (sort_by(.at) | reverse | few(5; (.title | cut(150)) as $t | .title = $t | .text = $t)) else . end
    | if .inbox.humans? then .inbox.humans |= map(
        (if .beads then .beads |= (map(.title |= cut(70)) | (map(select(.kind != "report")) | .[:3]) + (map(select(.kind == "report")) | .[:3])) else . end)
        | (if .notes then .notes |= few(2; .content |= cut(100)) else . end)
        | (if .held then .held |= few(3; .title |= cut(70)) else . end)
        | (if .merged then .merged |= few(3; .title |= cut(70)) else . end)
        | (if .closed then .closed |= few(3; .title |= cut(70)) else . end)
        | (if .ready then .ready |= few(3; .title |= cut(70)) else . end))
      else . end;
  # What was left out: one line per section that holds more than it shows.
  def left_out($full; $shown):
    def row(name; total; seen; how): if (total // 0) > seen then "- \(name): \(seen) of \(total). \(how)" else empty end;
    def size(f): f // [] | length;
    def inbox(who; key; what): row("\(what) for \(who.name)"; who[key] | size(.); ([$shown.inbox.humans[] | select(.name == who.name) | .[key]] | first | size(.)); "`inbox.sh show` lists them all.");
    [ ($full.inbox.humans? // [] | .[] | . as $h
        | inbox($h; "beads"; "Waiting"), inbox($h; "notes"; "Notes"), inbox($h; "held"; "Held"),
          inbox($h; "merged"; "Merged"), inbox($h; "closed"; "Closed without merging"), inbox($h; "ready"; "Ready to merge")),
      row("Kudos"; $full.totals.kudos; $shown.kudos | size(.); "`memory.sh recall --seat \($full.seat) --kind kudos` shows more."),
      row("Closed beads"; $full.totals.closed; $shown.record | size(.); "`bd list --status closed --assignee \($full.seat)` lists them."),
      row("Reports"; $full.asks.reports | size(.); $shown.asks.reports | size(.); "`ask.sh show` lists them all."),
      row("Asks between seats"; $full.asks.asks | size(.); $shown.asks.asks | size(.); "`ask.sh show --all` lists them all."),
      row("Ready and unassigned"; $full.unassignedReady | size(.); $shown.unassignedReady | size(.); "`bd ready --unassigned` lists them all."),
      row("What the Wheelhouse knows"; $full.totals.facts // ($full.facts | size(.)); $shown.facts | size(.); "`memory.sh recall --shared --limit 100` shows more."),
      row("In progress, yours"; $full.inProgress | size(.); $shown.inProgress | size(.); "`bd list --status in_progress --assignee \($full.seat)` lists them all."),
      row("Assigned to you"; $full.assigned | size(.); $shown.assigned | size(.); "`bd ready --assignee \($full.seat)` lists them all."),
      row("Close notes"; $full.totals.closeNotes; $shown.closeNotes | size(.); "`memory.sh recall --seat \($full.seat) --kind close-note` shows more."),
      row("Handoff notes"; $full.totals.handoffs; (if $shown.handoff then 1 else 0 end); "`memory.sh recall --seat \($full.seat) --kind handoff` shows the rest.") ]
    | if length == 0 then empty
      else "## How much you are seeing\n\nThese sections are cut short. If a total looks far too large for this Wheelhouse, say so when you reply.\n\n" + join("\n") + (if any(.[]; contains("`memory.sh")) then "\n\n`memory.sh` is `\($memsh)`." else "" end) + "\n" end;
  def cap($max): if length > $max then .[0:$max] + "\n\n**Cut here: this wake block passed \($max) characters. Say so when you reply.**\n\nBefore you talk to the human, load the comms skill." else . end;
  . as $full | shrink as $shown | $shown | [
  "# Waking: \(.seat)\n",
  left_out($full; $shown),
  ([if .sync.memory == "failed" then (if .backend == "beads" then "memory and the work graph (bd sync)" else "memory (ynm sync)" end) else empty end,
    if .sync.work == "failed" and .backend != "beads" then "the work graph (bd sync)" else empty end] as $failed
   | if ($failed | length) > 0
     then "**Not synced:** \($failed | join(" and ")) failed\(if (.sync.why // "") != "" then " (\(.sync.why))" else "" end). Sync failed, showing local state, so what follows may be out of date. Say so when you reply, and run the sync by hand before relying on it.\n"
     else empty end),
  (if .session.state == "forced" then "**Forced start:** you took this seat over from \(.session.replaced.label)" + (if .session.replaced.started then " (started \(.session.replaced.started))" else "" end) + ". .wheelhouse/sessions/forced.log says so. Say so in your reply.\n"
   elif .session.state == "unknown" then "**Live-session check not made:** \(.session.why). Nothing stopped this start, so another session of you may be live: say so in your reply, and check before you change anything.\n"
   elif .session.recovered then "**Dead hold taken back:** the earlier session of this seat (\(.session.recovered.label)" + (if .session.recovered.started then ", started \(.session.recovered.started)" else "" end) + ") is no longer live and never released its hold, so you took it back. Nothing was forced. Say so in your reply.\n"
   elif .session.tookEnded == true then "**Hold taken from an ended session:** \(.session.replaced.label // "an earlier session") ended without releasing its hold (its release did not finish), so you took it. Nothing was forced.\n"
   elif .session.resumed == true then "**Hold taken back:** an earlier run of this seat in your session could not release its hold, so you took it back. Nothing was forced.\n"
   else empty end),
  (if (.session.machineChanged // null) != null then "**Started on a different machine:** this seat's last start here was " + (if .session.machineChanged.from then "on \(.session.machineChanged.from)" else "not recorded" end) + ", and this start is on \(.session.machineChanged.to). The hold is a file on one machine only, so it cannot tell whether the seat is live elsewhere" + (if .session.machineChanged.bd == "written" then "; the seat's session bead records this start" else "; the bd note of this start failed" end) + ". Say so in your reply.\n" else empty end),
  (if .inbox == null then empty
   elif .inbox.error then "## For the humans\n\nThe inbox could not be read: \(.inbox.error). Say so when you reply; the doctor skill can help.\n"
   else
     def bead: "- \(.title)"
       + (if .ref then ": [\(.ref.short // .ref.url)](\(.ref.url))" else "" end)
       + " (\(.id), asked by \(.askedBy // "unknown"), unblocks \(.unblocks))";
     def note: "- \(.content) (note \(.memoryId))";
     def item(why): "- \(.title)"
       + (if .ref then ": [\(.ref.short // .ref.url)](\(.ref.url))" else "" end)
       + " (\(.id), asked by \(.askedBy // "unknown"), unblocks \(.unblocks)): \(why)";
     "## For the humans\n",
     (if ((.inbox.errors // []) | length) > 0
      then "**The inbox could not be read in full:** \(.inbox.errors | join("; ")). Don't say nothing is waiting: say what couldn't be read when you reply, and what could; the doctor skill can help.\n"
      else empty end),
     (if .inbox.empty == true then "Nothing waiting for the humans.\n"
      else
        (.inbox.humans[] |
          "### \(.name) (\(.role))\n",
          (if .beads == null then "Their beads couldn't be read.\n" else empty end),
          (if .notes == null then "Their notes couldn't be read.\n" else empty end),
          (if .beads != null and .notes != null and (.beads | length) == 0 and (.notes | length) == 0 and ((.held // []) | length) == 0 and ((.merged // []) | length) == 0 and ((.closed // []) | length) == 0 and ((.ready // []) | length) == 0 then "Nothing waiting.\n"
           else
             ((.beads // []) | map(select(.kind != "report"))) as $todo
             | ((.beads // []) | map(select(.kind == "report"))) as $reports
             | (if ($todo | length) > 0 then ($todo | map(bead) | join("\n")) + "\n" else empty end),
             (if ($reports | length) > 0 then "Reports:\n" + ($reports | map(bead) | join("\n")) + "\n" else empty end),
             (if ((.ready // []) | length) > 0 then "Ready to merge (a ✅ review at the current head; the human merges, nothing to close: each leaves by itself when its pull request merges):\n" + (.ready | map("- \(.ref.short // .id) (\(.ref.url)): \(.title), merge method \(.method // "as labelled"), work bead \(.id)") | join("\n")) + "\n" else empty end),
             (if ((.merged // []) | length) > 0 then "Done, close it (the pull request has merged; run `inbox.sh close <id> --reason \"pull request merged\"`, do not ask the human):\n" + (.merged | map(item("close it")) | join("\n")) + "\n" else empty end),
             (if ((.closed // []) | length) > 0 then "Needs a decision (the pull request was closed without merging, so the work behind it is stuck; route it, do not leave it):\n" + (.closed | map(item("decide what happens next")) | join("\n")) + "\n" else empty end),
             (if ((.held // []) | length) > 0 then "Held (not the human's to do yet; say so, and why):\n" + (.held | map(item(.why)) | join("\n")) + "\n" else empty end),
             (if (.notes // [] | length) > 0 then "Notes:\n" + (.notes | map(note) | join("\n")) + "\n" else empty end)
           end)),
        "Open your reply with this, before anything else (even who you are), naming each pull request or page by its short form as a Markdown link. Retire each note you relay, in the same turn, so it is not shown twice: `bash \($memsh) forget --id <its memoryId> --reason relayed`. A note ending in … is cut: read it in full with `inbox.sh show` first.\n"
      end),
     (if .inbox.you == null then "This is the default human's inbox, and the desk treats the human at the desk as them. After the inbox, tell the human so in your reply, and that they can name themselves for this session (\"it's me, <name>\") to see their own inbox instead; nothing is saved. Always say it: do not leave it out because the inbox is empty or you have much else to report.\n" else empty end)
   end),
  (if (.retroDue // []) | length == 0 then empty
   else "## Retro cycle due\n\n" + (.retroDue | map("- \(.title) (\(.id)): open \(.waitingDays) days, due since \(.dueSince)") | join("\n"))
     + "\n\nTell the human a retro cycle is due, and that nothing starts until they give the go-ahead (a cycle never starts on its own). Close the go-ahead with `inbox.sh close`, giving their OK as the reason.\n" end),
  (if (.wakeFirst // []) | length == 0 then empty
   else "## Wake first\n\nWake first: \(.wakeFirst | map("\(.name) (\(.for))") | join(", ")). Wake each on its roster model, or send it a message if it is already live, at the start of the session. Relay their reports together with the inbox, and don't check GitHub yourself.\n"
   end),
  (if .asks == null then empty
   elif .asks.error then "## Asks between seats\n\nThe open asks could not be read: \(.asks.error). Say so when you reply; don't say there are none.\n"
   else
     def ask: "- \(.title) (\(.id), \(.kind // "ask"), asked by \(.askedBy // "unknown"), with \(.assignee // "no one")\(if .answered then ", answered" else "" end), open \(.age // "for an unknown time")\(if (.blocks // []) | length > 0 then ", blocks \(.blocks | join(", "))" else "" end))";
     "## Asks between seats\n",
     (if ((.asks.errors // []) | length) > 0
      then "**The asks could not be read in full:** \(.asks.errors | join("; ")). Don't say there are none: say what couldn't be read when you reply, and what could.\n"
      else empty end),
     (if (.asks.asks | length) == 0
      then (if ((.asks.errors // []) | length) > 0 then "None could be read.\n" else "No open asks.\n" end)
      else "Oldest first. An answered ask waits for its asker to close it; a return (kind return) waits for you to route it.\n\n" + (.asks.asks | map(ask) | join("\n")) + "\n" end),
     ((.asks.reports // []) as $reports
      | if ($reports | length) == 0 then empty
        else "### Reports to read\n\nSeats left these for you; none needs an answer. Each shows its headline only: read its full text with `ask.sh show` before you relay or retire it. Relay each to the human with the inbox, then retire it in the same turn, so it is not shown twice: `bash \($memsh) forget --id <its id> --reason relayed`.\n\n"
          + ($reports | map("- \(.title)" + (if .bead then " (\(.bead))" else "" end) + ", from \(.askedBy // "a seat") (report \(.id))" + (if (.text | contains("\n")) then ":\n" + (.text | split("\n")[1:] | map(select(. != "")) | map("  " + .) | join("\n")) else "" end)) | join("\n")) + "\n" end)
   end),
  (if .recordSensors == null then empty
   elif .recordSensors.error then "## Record sensors\n\n\(.recordSensors.error): say so when you reply; don't say nothing was counted.\n"
   elif .recordSensors.stale or (.recordSensors.lines | length) > 0 or (.recordSensors.errors | length) > 0
   then "## Record sensors\n",
     (if .recordSensors.stale then "**The patrol may be down:** these counts are \(.recordSensors.ageMinutes) minutes old, over twice its \(.recordSensors.intervalMinutes)-minute interval. Say so when you reply.\n" else empty end),
     ((.recordSensors.lines | map("- \(.sensor): \(.count)" + (if .rose then " (rose from \(.previous))" else "" end)))
       + (.recordSensors.errors | map("- \(.sensor): could not be counted (\(.error))")) | join("\n")) + "\n",
     "Each count is the patrol's last read; the items are in .wheelhouse/record-sensors.json. Relay these to the human at the desk.\n"
   else empty end),
  "## Who you are\n",
  (if .memoryRead == false
    then "**Memory couldn't be read** (ynm or Beads was slow or failed): your identity, handoff notes and Kudos are missing, not empty. Do not use the birth skill and do not write a new identity: you may be an established seat. Say so when you reply, and run `\($memsh) recall --seat \(.seat) --kind identity --limit 1` yourself, or ask the desk to check memory with the doctor skill, before relying on what follows.\n"
  elif .firstWake and .sync.memory == "failed"
    then "**Memory sync failed, showing local state:** nothing about you is in the local copy, which may only mean it has not synced yet. This may not be your first session: do not use the birth skill and do not write a new identity. Say so when you reply, and run `\($memsh) recall --seat \(.seat) --kind identity --limit 1` after a sync by hand, or ask the desk to check memory with the doctor skill, before relying on what follows.\n"
  elif .firstWake
    then "This is your first session as \(.seat): your birth. Before anything else, use the birth skill: read your charter, meet the team, and write who you are, in your own words, pinned in your own namespace, seat/\(.seat).\n"
    else "\(.identity)\n" end),
  "## Your purpose\n", "\(.mandate) (\(.group))\n",
  (if .scratchHome then "Your scratch home: `\(.scratchHome)` (outside every checkout: make your worktrees and scratch files here).\n" else empty end),
  "## Where you left off\n",
  (if .handoff
    then "\(.handoff)\n\nSay where you are picking up when you reply. \(if (.handoff | endswith("…")) then "This note is cut: read it in full first, with `bash \($memsh) recall --seat \(.seat) --kind handoff --limit 1`. " else "" end)Once you have, retire this note so it is not read twice: `\(retire(.handoffId; "picked up"))`.\n"
    elif .memoryRead == false then "Not read: memory couldn't be read (see Who you are), so there may be notes you can't see.\n"
    else "No handoff notes: start fresh.\n" end),
  (if (.facts | length) == 0 then empty
    else "## What the Wheelhouse knows\n", (.facts | map("- " + (. | gsub("\n"; " / "))) | join("\n")) + "\n"
    end),
  "## What you have been thanked for\n",
  (if (.kudos | length) == 0 then "Nothing yet.\n"
    else list(.kudos; "") + "\n\nMention them in a line when you reply.\n" end),
  (if .workRead == false
   then "**The work graph couldn't be read (bd busy):** your record, your work in progress, your retro bead (if you have one) and what is ready are missing, not empty. Say so when you reply, and run `bd list --status in_progress --assignee \(.seat)`, `bd ready --assignee \(.seat)` and `bd ready --unassigned` yourself.\n"
   else empty end),
  "## Your record\n", (list(.record; "Nothing closed yet.") + "\n"),
  (if (.closeNotes | length) == 0 then empty
    else "## Your close notes\n", (.closeNotes | map("- " + (.bead // "?") + ": " + (.note | gsub("\n"; " / "))) | join("\n")) + "\n"
    end),
  "## Waiting for you\n",
  (if .workRead == false then "Couldn't read the work graph (bd busy); run the bd commands above yourself.\n" else
  ((if (.inProgress | length) > 0 then "In progress, yours: " + (.inProgress | join("; ")) + "\n" else "" end)
    + list(.assigned; "Nothing assigned to you.") + "\n"),
  (if (.unassignedReady | length) == 0 then "Ready and unassigned: none."
    else "Ready and unassigned:\n" + (.unassignedReady | map("- " + .) | join("\n")) end) end),
  (if (.retro | length) == 0 then empty
    else "\n## Your retro\n", (.retro | map("- " + .) | join("\n")),
      "\nA retro bead never comes before the bead you were woken or asked for: finish that first. In a Wheelhouse that runs a retro cycle, your retro is opened for you (by the coach, or by the human with --focus retro): then do only the round your bead shows, and report back. Never release one with bd unclaim: if you must stop, reassign it to the coach. If you have a retro skill, it says what to do; if you have none, do not guess at the rounds: leave the bead as it is and tell the desk or the human that your seat has a retro bead but no retro skill.\n"
    end),
  "\nBefore you talk to the human, load the comms skill: every decision goes through your question tool, and every report ends with Status, Work in progress and Your action.\n"
  ] | join("\n") | cap(10000)
