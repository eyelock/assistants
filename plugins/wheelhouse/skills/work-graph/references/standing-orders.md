# Standing orders

A standing order is a person's permission, given ahead of time, for seats to merge, tag or publish
(assistants #565). It is a record in the Wheelhouse's repository, `standing-orders.json` at its root,
not a bead and not a note.

```json
{
  "orders": [
    {
      "date": "2026-12-29",
      "words": "Merge anything green with a ready verdict until Friday.",
      "actions": ["merge"],
      "repos": ["acme/tool"],
      "conditions": ["review-at-head", "green-checks"],
      "ends": "2027-01-01T18:00:00Z"
    }
  ]
}
```

| Field | What it holds |
|---|---|
| `date` | when the person gave it |
| `words` | their own words, quoted |
| `actions` | any of `merge`, `tag`, `publish` |
| `repos` | the repositories it covers, each `owner/name` |
| `conditions` | what must hold, from `review-at-head` (see [The review condition](#the-review-condition)) and `green-checks` (there are checks, and each passed or was skipped); `[]` for none |
| `ends` | when it stops, in UTC: `2027-01-01T18:00:00Z` |

Every field is required. An order with one missing or not understood is ignored, and says so.

## The review condition

`review-at-head` reads the reviews of the pull request's current head by an `OWNER`, `MEMBER` or
`COLLABORATOR` of its repository; anyone else's are ignored. The latest of those that holds `✅`, `❌`
or `❓` must give its verdict as this line, on its own:

```text
**Verdict: ✅ ready to merge**
```

A verdict quoted, negated or followed by more words on its line does not count.

Seats share one GitHub account, so the condition cannot tell a reviewer's `✅` from the author's: a
seat that wrote the pull request can post that line itself. It shows that the line was posted at this
head, not who reviewed it.

## Proposing one

A seat proposes an order in a pull request, from the person's own message: quote their words, and
copy no permission they did not give. **It is in force only once a person merges it.** An order given
in chat is not in force until then. Withdrawing one is another merge that removes it.

## Who reads it

- `<skills>/work-graph/scripts/orders.sh` reads the file from `origin/main`, after fetching it, never
  from a working tree or a local branch. No file gives no orders. A file that can't be fetched or read,
  or an order past its end time, gives no permission. Replace refs (`git replace`) are ignored.
- The desk's and the releaser's wakes show the orders in force.
- The guard's `outward` rule lets `gh pr merge <number> -R <owner>/<repo>` (or with the pull request's
  URL) and GitHub's `merge_pull_request` run when an order covers it, and names the order; otherwise it
  objects. It does not cover a merge in the Wheelhouse's own repository, where orders are put in force.
  It covers only what it knows: `gh` with nothing before it (no variable or wrapper), one pull
  request, the repository named once, and `--squash`, `--merge`, `--rebase`, `--delete-branch` (or
  `-s`, `-m`, `-r`, `-d`), `--body`, `--body-file`, `--subject`, `--author-email` and
  `--match-head-commit` with a value the shell does not expand. Anything else, `--admin` and `--auto`
  in any form and a command substitution included, is refused. It does not yet let a tag or a publish run: it objects to both,
  whatever an order says.
- The guard's `outward` rule also refuses the commands that change where, or how, the Wheelhouse's
  `origin` is fetched: `git remote set-url`, `add`, `remove` or `rename` of `origin`, and a `git config`
  write of `remote.origin.*`, `url.*`, `include.*`, `includeIf.*`, `http.*` (a proxy, or certificate
  checking), `core.sshCommand` or `core.gitProxy`, or `git config --edit`, in the Wheelhouse's
  repository (found from `cd`, `-C`, `--git-dir` or `GIT_DIR` on the command), or anywhere with
  `--global`, `--system` or `--file`. A `git config` option, git option or directory it cannot read
  counts against the command.

Every guard rule reads a command after the same clean-up: continued lines are joined, and redirects
are set apart from the arguments.

## What an order depends on

The orders are only as safe as these. None of them is something the reader can check.

- **`main` requires a pull request.** Without that rule a seat can put an order on `main` itself, by a
  push or by a `gh api` write of `standing-orders.json`, and the guard does not object to the latter.
- **Nobody rewrites the checkout's git files.** The reader trusts the Wheelhouse's git configuration and
  objects. The guard reads command lines, so it does not catch an edit of `.git/config` or of the user's
  git configuration by a shell redirect, an editor or a script, a command inside a script, `bash -c` or a git
  alias already configured, a `GIT_*` or proxy variable set in the environment by an earlier command, or a
  forged object file.
- **The guard is in `block` mode.** In `log` mode it records what it objects to and the command runs.
