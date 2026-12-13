# The detail of each error item in a patrol's JSON list, joined for one line.
[.[] | select(.kind == "error") | (.detail // .repo // "error")] | join("; ")
