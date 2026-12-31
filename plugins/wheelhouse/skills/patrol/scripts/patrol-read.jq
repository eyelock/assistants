# One repository's state, from gh's JSON: {prs, issues, ci}, pull requests and
# issues keyed by number. Inputs on stdin, in turn: the pull requests, issues and
# runs; arguments $branch, $stale and $read, when the read began (patrol.sh).

# A check's outcome: failure, pending, success, or null when it says nothing.
def outcome:
  if .__typename == "StatusContext" or (.state? != null and .status? == null) then
    {"SUCCESS": "success", "FAILURE": "failure", "ERROR": "failure", "PENDING": "pending", "EXPECTED": "pending"}[.state // ""]
  elif (.status // "") != "COMPLETED" and (.status // "") != "completed" then "pending"
  else
    ((.conclusion // "") | ascii_upcase) as $c
    | if ["SUCCESS", "SKIPPED", "NEUTRAL"] | index($c) then "success"
      elif ["FAILURE", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE"] | index($c) then "failure"
      else null end
  end;

# Many outcomes as one: any failure fails, else any pending is pending.
def overall:
  map(outcome) | map(select(. != null))
  | if length == 0 then null
    elif index("failure") then "failure"
    elif index("pending") then "pending"
    else "success" end;

# The newest result of each check: a run that a later one superseded (a cancelled
# or failed one, then a pass) says nothing. A check is a status context, or a job
# of a workflow for one event (patrol.sh adds .event where it decides the result).
# A run not yet started has no start time and is the newest; a tie keeps both.
def newest:
  def began:
    (.startedAt // "") as $t
    | if ($t == "" or ($t | startswith("0001"))) and outcome == "pending" then "9" else $t end;
  group_by([.context, .workflowName, .name, .event])
  | map((map(began) | max) as $last | map(select(began == $last)))
  | add // [];

# A draft, green on CI, whose last commit is older than $stale minutes and
# newer than its last review (or that has no review): nobody has looked at it.
def stalled($ci):
  (.commits // [] | map(.committedDate // empty) | max) as $push
  | (.reviews // [] | map(.submittedAt // empty) | max) as $review
  | .isDraft == true and .state == "OPEN" and $ci == "success" and $push != null
    and (now - ($push | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601)) > ($stale * 60)
    and ($review == null or $review < $push);

input as $prs | input as $issues | input as $runs
| {
  read: $read,
  prs: ($prs | map({key: (.number | tostring), value: {
    title, url, state, draft: .isDraft, base: .baseRefName, merge: .mergeStateStatus,
    mergeCommit: (.mergeCommit.oid? // null),
    head: (.headRefOid // null), createdAt, closedAt,
    ci: (if .state == "OPEN" then (.statusCheckRollup // [] | newest | overall) else null end),
    stalled: stalled(if .state == "OPEN" then (.statusCheckRollup // [] | newest | overall) else null end)
  }}) | from_entries),
  issues: ($issues | map({key: (.number | tostring), value: {title, url, state, reason: (.stateReason // null), createdAt, closedAt}}) | from_entries),
  ci: ($runs | group_by(.workflowName) | map(first) as $latest
       | {branch: $branch, state: ($latest | overall),
          url: (($latest | map(select(outcome == "failure")) | first // $latest[0] // {}).url // null)})
}
