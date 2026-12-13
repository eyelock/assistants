# One pin-bump-due for each repository, pin and newer tag. Input: the rows (slurped), each
# {seat, repo, pinned, pinned_tag, tag, commit, manifest}.
group_by([.repo, .pinned, .tag])[]
  | {kind: "pin-bump-due", repo: .[0].repo, url: ("https://github.com/" + .[0].repo), pinned: .[0].pinned,
     pinned_tag: .[0].pinned_tag, tag: .[0].tag, commit: .[0].commit,
     seats: (map(.seat) | unique), manifests: (map(.manifest) | unique), title: ("Bump " + .[0].repo + " pin to " + .[0].tag)}
