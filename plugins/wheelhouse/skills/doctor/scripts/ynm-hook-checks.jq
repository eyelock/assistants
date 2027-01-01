# One object for a harness: its ynm session-start invocations (profiles' too), each with the namespaces it
# names (their shares cut off) and its --memory size. A command is split at ; & | so that a chained
# invocation does not borrow another's flags. The invocation ends at anything that is not part of the word,
# so one wrapped in $( ), ( ), quotes or backticks, or followed by a redirect, is found.
# Run as: jq -c --arg cmd <command> -f ynm-hook-checks.jq <harness manifest>
def calls: [.[]?.command // empty | splits("[;&|\n]+") | select(test("ynm\\s+hook\\s+session-start(?![A-Za-z0-9_-])"))
  | { ns: [scan("--namespace(?:\\s+|=)(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027`()<>]+)") | .[0]
             | gsub("^[\"\u0027]|[\"\u0027]$"; "") | sub("=[0-9]+%$"; "")],
      size: ([scan("--memory(?:\\s+|=)[\"\u0027]?([A-Za-z0-9_-]+)") | .[0]] | last) }];
(.hooks.on_session_start | calls) as $base
| ($base + [(.profiles // {})[] | .hooks.on_session_start | calls | .[]]) as $all
| ([$base[].ns[]] | unique) as $load
| { hooks: ($base | length),
    bare: ($all | any(.ns == [])),
    own: ($load | any(. == "seat/" + $cmd)),
    others: ([$all[].ns[] | select((. == "seat" or startswith("seat/")) and . != "seat/" + $cmd
               and (startswith("seat/" + $cmd + "/") | not))] | unique),
    common: ($load | any(. == "common")),
    user: ($load | any(. == "user" or startswith("user/"))),
    nosize: ($base | any(.size == null)),
    badsize: ([$all[].size | select(. != null and (IN("small", "medium", "large") | not))] | unique) }
