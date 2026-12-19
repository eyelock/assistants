# The release a pinned commit is behind, if any. Input: the text of `git ls-remote --tags <url>`.
# $pin: the pinned commit (40 hex). Output: {pinned_tag, tag, commit} when the repository has a
# release newer than the one the pin is at, else null.
#
# A release tag ends in X.Y.Z after an optional prefix that does not end in a digit or a dot (v1.2.3,
# @scope/name@1.2.3): a tag with anything after the version (-rc.1) is no release. A tag's commit is
# its peeled commit (the annotated tag's ^{} line), never the tag object. Only releases of the pin's
# own family (the same prefix) count, since a repository can tag several packages. A pin at no
# release tag (a branch head's commit) is ordered against nothing here, so it is null.
def releases:
  split("\n") | map(select(length > 0) | split("\t"))
  | map({sha: .[0], ref: (.[1] | sub("^refs/tags/"; ""))})
  | map(. + {peeled: (.ref | endswith("^{}"))} | .ref |= sub("\\^\\{\\}$"; ""))
  | group_by(.ref)
  | map(. as $g | {tag: $g[0].ref, commit: (($g | map(select(.peeled)) | .[0]) // $g[0]).sha})
  | map(. + (.tag | capture("^(?<prefix>(?:.*[^0-9.])?)(?<v>[0-9]+\\.[0-9]+\\.[0-9]+)$") | {prefix, v: (.v | split(".") | map(tonumber))}));
# $exc: this repository's pin exception, {prefix, from} (null when the Wheelhouse sets none). A pin at
# no release is then due once the repository has a release of that prefix at or above `from`: the
# exception ends there. pinned_tag is "" for such a pin.
releases as $all
| ($all | map(select(.commit == $pin)) | max_by(.v)) as $at
| if $at == null then
    if $exc == null then null
    else ($exc.from | split(".") | map(tonumber)) as $from
      | ($all | map(select(.prefix == ($exc.prefix // "v") and .v >= $from)) | max_by(.v)) as $end
      | if $end == null then null else {pinned_tag: "", tag: $end.tag, commit: $end.commit} end
    end
  else ($all | map(select(.prefix == $at.prefix)) | max_by(.v)) as $latest
    | if $latest.v > $at.v then {pinned_tag: $at.tag, tag: $latest.tag, commit: $latest.commit} else null end
  end
