# One object for a harness: its ynm session-start invocations (profiles' too), each with the namespaces it
# names (their shares cut off), its --memory size and the session settings written before it. A command is
# split at ; & | so that a chained invocation does not borrow another's flags. The invocation ends at
# anything that is not part of the word, so one wrapped in $( ), ( ), quotes or backticks, or followed by a
# redirect, is found. $own, $shared and $roadmap are the namespaces wheelhouse-lib.sh's wl_namespace gives,
# $humans the prefix of the humans' ones, and $w the Wheelhouse's name (empty when it has none).
# Run as: jq -c --arg cmd <command> --arg w <name> --arg own <ns> --arg shared <ns> --arg roadmap <ns>
#   --arg humans <ns prefix>
#   -f ynm-hook-checks.jq <harness manifest>
def unquoted: gsub("^[\"\u0027]|[\"\u0027]$"; "");
def noshare: sub("=[0-9]+%$"; "");
def setting($n): [scan("(?:^|[\\s(\"\u0027])" + $n + "=([^\\s;&|\"\u0027)`]+)") | .[0]] | last;
def list: if . == null then null else [splits("[, ]+") | select(. != "") | noshare] end;
def calls: [.[]?.command // empty | splits("[;&|\n]+") | select(test("ynm\\s+hook\\s+session-start(?![A-Za-z0-9_-])"))
  | { ns: [scan("--namespace(?:\\s+|=)(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027`()<>]+)") | .[0]
             | unquoted | noshare],
      size: ([scan("--memory(?:\\s+|=)[\"\u0027]?([A-Za-z0-9_-]+)") | .[0]] | last),
      save: setting("YNM_NAMESPACE"),
      load: (setting("YNM_CONTEXT_NAMESPACES") | list) }];
# A namespace only this seat, or everybody in this Wheelhouse, may load. ynm matches by prefix, so a
# shorter name above any of these (seat, wheelhouse, wheelhouse/<w>) loads other seats' notes.
def allowed: . == $own or startswith($own + "/") or . == $shared or . == $roadmap
  or startswith($humans);
def old: "seat/" + $cmd;
def another: (. == "seat" or startswith("seat/") or . == "wheelhouse" or startswith("wheelhouse/"))
  and (allowed or . == old | not);
(.hooks.on_session_start | calls) as $base
| ($base + [(.profiles // {})[] | .hooks.on_session_start | calls | .[]]) as $all
| ([$base[].ns[]] | unique) as $load
| (.mcp_servers.ynm? // null) as $server
| { hooks: ($base | length),
    bare: ($all | any(.ns == [])),
    own: ($load | any(. == $own)),
    oldnames: ([$all[] | .ns[], (.load // [])[] | select(. == old or . == "roadmap" or . == $w)]
               + [$server.env.YNM_NAMESPACE? | select(. == old)] | unique),
    others: ([$all[] | .ns[], (.load // [])[], (.save // empty) | select(another)]
             + [($server.env.YNM_CONTEXT_NAMESPACES? // empty | list | .[]) | select(another)] | unique),
    common: ($load | any(. == "common")),
    shared: ($load | any(. == $shared)),
    me: ($load | any(. == "@me")),
    people: ([$all[] | .ns[], (.load // [])[] | select(. == "user" or startswith("user/"))] | unique),
    unsaved: ([ $all[] | select(.save != $own or .load == null) | "hook line" ]
              + (if $server == null then [] else
                  (if $server.env.YNM_NAMESPACE? != $own or (($server.env.YNM_CONTEXT_NAMESPACES? // "") == "")
                   then ["ynm server"] else [] end) end) | unique),
    # Flags and setting naming different lists: the start block loads the flags, a recall the setting.
    differs: ((($server.env.YNM_CONTEXT_NAMESPACES? // "") | if . == "" then null else list end) as $env
              | [ $all[] | select(.ns != []) | (.ns | unique) as $flags
                  | (if .load != null and (.load | unique) != $flags then "hook line" else empty end),
                    (if $env != null and ($env | unique) != $flags then "ynm server" else empty end) ] | unique),
    inherited: ([.env_passthrough[]? | select(. == "YNM_NAMESPACE" or . == "YNM_CONTEXT_NAMESPACES")]),
    nosize: ($base | any(.size == null)),
    badsize: ([$all[].size | select(. != null and (IN("small", "medium", "large") | not))] | unique) }
