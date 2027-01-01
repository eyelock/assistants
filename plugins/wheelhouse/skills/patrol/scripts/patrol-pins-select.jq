# The GitHub git includes pinned to a full commit, in one manifest. Input: the manifest.
# $seat, $m: the seat and manifest path. Output: one tab-separated row for each include:
# url, pin, seat, manifest.
.. | objects | select(has("git") and has("ref"))
  | select((.git | type == "string") and (.ref | type == "string"))
  | select((.git | test("^https://github\\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")) and (.ref | test("^[0-9a-f]{40}$")))
  | [.git, .ref, $seat, $m] | @tsv
