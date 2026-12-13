"# Health: \(.seat), \(.week)\n",
(.checks | group_by(.group) | sort_by(if .[0].group == "record" then 0 else 1 end)[]
  | (if .[0].group == "record" then "## Record is true\n" else "## Tools work\n" end),
    (map("- \(.status | ascii_upcase) \(.name): \(.reason)") | join("\n")) + "\n"),
(if .beads == null then "## Beads since \(.since)\n\nCould not read the work graph: \(.beads_error)\n"
 elif (.beads | length) == 0 then "## Beads since \(.since)\n\nNone assigned to or created by \(.seat).\n"
 else "## Beads since \(.since), assigned or created (\(.beads | length))\n\n" + (.beads | map("- \(.id) [\(.status)] \(.role): \(.title)") | join("\n")) + "\n" end),
(if .review_fixes == null then "## Review fixes since \(.since)\n\nCould not read the work graph: \(.review_fixes_error)\n"
 elif (.review_fixes | length) == 0 then "## Review fixes since \(.since)\n\nNo review fixes for \(.seat).\n"
 else "## Review fixes since \(.since), by miss: label\n\n" + (.review_fixes | to_entries | sort_by(.key)
   | map("### \(.key) (\(.value | length))\n" + (.value | map("- \(.id): \(.title)" + (if .missed_because == "" then "" else "\n  " + .missed_because end)) | join("\n"))) | join("\n\n")) + "\n" end),
(if .ok then "Nothing failed." else "Failed: \([.checks[] | select(.status == "fail") | .name] | join(", "))." end)
