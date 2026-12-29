# What delegate-runs.sh prints and remembers. $runs is `ynh ps --all --owner`, $own the owner's own row and
# $old the memory, or null on the first run.
[$runs.sessions[] | select(.status == "ended" or .status == "dead" or .status == "orphaned")] as $stopped
| [$own.sessions[].open_questions // [] | .[]] as $open
| ($old.ended // []) as $seen
| ($old.asked // []) as $asked
| {
    state: {
      ended: ($seen + [$stopped[].session_id] | unique),
      asked: ($asked + [$open[] | "\(.handle)@\(.asked_at)"] | unique)
    },
    news: (
      [if $old == null then empty else $stopped[] end
       | select(.session_id as $id | $seen | index($id) | not)
       | {kind: "delegate-ended", harness, status, session_id} + (if .bead then {bead} else {} end)]
      + [$open[]
         | select("\(.handle)@\(.asked_at)" as $k | $asked | index($k) | not)
         | {kind: "delegate-question", delegate, handle, question, asked_at}]
    )
  }
