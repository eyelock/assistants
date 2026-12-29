# What changed between two snapshots' repositories. Inputs on stdin, in turn:
# $old (a snapshot, with .repos), $now (repositories), $askold and $asknow.
# A repository the last run never saw is a baseline: nothing in it is reported.
# A pull request or issue the last run never saw is reported as it is now: opened,
# merged or closed. One merged or closed before the last run read the repository
# (less 5 minutes, for GitHub's search index) is not news: it only came back into
# the recently updated window. The first run after a snapshot that did not hold
# every open item (no .read) reports only the open ones made since that run.

input as $old | input as $now | input as $askold | input as $asknow |

# Whether the time $t is at or after $since (seconds); true when either is unknown.
def since($t; $since):
  $t == null or $since == null or ($t | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) >= $since - 300;

def pr($r; $n; $p): {repo: $r, number: ($n | tonumber), title: $p.title, url: $p.url};

def pr_changes($r; $n; $was; $is; $last; $all):
  pr($r; $n; $is) as $base
  | if $was == null and $is.state != "OPEN" and (since($is.closedAt; $last) | not) then empty
    elif $was == null and $is.state == "OPEN" and ($all | not) and (since($is.createdAt; $last) | not) then
      (if $is.stalled == true then $base + {kind: "pr-stalled"} else empty end)
    elif $was == null then
      if $is.state == "MERGED" then $base + {kind: "pr-merged", mergeCommit: $is.mergeCommit}
      elif $is.state == "CLOSED" then $base + {kind: "pr-closed"}
      else ($base + {kind: "pr-opened", draft: $is.draft, base: $is.base}),
        (if $is.stalled == true then $base + {kind: "pr-stalled"} else empty end) end
    else
      (if $was.state != "MERGED" and $is.state == "MERGED" then $base + {kind: "pr-merged", mergeCommit: $is.mergeCommit}
       elif $was.state == "OPEN" and $is.state == "CLOSED" then $base + {kind: "pr-closed"}
       elif $was.state != "OPEN" and $is.state == "OPEN" then $base + {kind: "pr-reopened"}
       else empty end),
      (if $is.state == "OPEN" then
        (if $was.draft != true and $is.draft == true then $base + {kind: "pr-draft"}
         elif $was.draft == true and $is.draft != true then $base + {kind: "pr-ready"}
         else empty end),
        (if $was.base != $is.base then $base + {kind: "pr-retargeted", from: $was.base, to: $is.base} else empty end),
        (if $was.merge != "DIRTY" and $is.merge == "DIRTY" then $base + {kind: "pr-dirty"} else empty end),
        (if $was.ci != "failure" and $is.ci == "failure" then $base + {kind: "pr-ci-red"}
         elif $was.ci == "failure" and $is.ci == "success" then $base + {kind: "pr-ci-green"}
         else empty end),
        (if $was.stalled != true and $is.stalled == true then $base + {kind: "pr-stalled"} else empty end)
       else empty end)
    end;

def issue_changes($r; $n; $was; $is; $last; $all):
  {repo: $r, number: ($n | tonumber), title: $is.title, url: $is.url} as $base
  | if $was == null and $is.state != "OPEN" and (since($is.closedAt; $last) | not) then empty
    elif $was == null and $is.state == "OPEN" and ($all | not) and (since($is.createdAt; $last) | not) then empty
    elif $was == null then
      (if $is.state == "OPEN" then $base + {kind: "issue-opened"} else $base + {kind: "issue-closed", reason: $is.reason} end)
    elif $was.state == "OPEN" and $is.state != "OPEN" then $base + {kind: "issue-closed", reason: $is.reason}
    elif $was.state != "OPEN" and $is.state == "OPEN" then $base + {kind: "issue-reopened"}
    else empty end;

def ci_changes($r; $was; $is):
  {repo: $r, branch: $is.branch, url: $is.url} as $base
  | if $was == null or $was.branch != $is.branch then empty
    elif $was.state != "failure" and $is.state == "failure" then $base + {kind: "ci-red"}
    elif $was.state == "failure" and $is.state == "success" then $base + {kind: "ci-green"}
    else empty end;

# An open ask whose age passed the threshold since the last patrol, reported once: it stays marked
# overdue in the snapshot while it is open. $asknow is null when asks were not read; $askold is null
# when the last snapshot had none, which makes this run their baseline.
def ask_changes:
  if $asknow == null or $askold == null then empty
  else $asknow | to_entries[]
    | select(.value.overdue == true and (($askold[.key] // {}).overdue != true))
    | {kind: "ask-overdue", id: .key} + (.value | del(.overdue))
  end;

[ $now | to_entries[] | .key as $r | .value as $is | (($old.repos // {})[$r]) as $was
  | select($was != null)
  | ($was.read // $old.at) as $last | ($was.read != null) as $all
  | ($is.prs | to_entries | sort_by(.key | tonumber)[] | pr_changes($r; .key; $was.prs[.key]; .value; $last; $all)),
    ($is.issues | to_entries | sort_by(.key | tonumber)[] | issue_changes($r; .key; $was.issues[.key]; .value; $last; $all)),
    ci_changes($r; $was.ci; $is.ci) ]
+ [ ask_changes ]
