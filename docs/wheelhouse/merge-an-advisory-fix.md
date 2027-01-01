# Merge a private advisory fix

You are an admin of the repository, with a draft security advisory whose temporary private fork holds the fix in
pull requests that have been reviewed. This takes the fix to merged with the advisory page's own **Merge pull
requests** button, which can refuse with "These changes may only be merged by someone that can bypass branch
protections". The `work-graph` skill's `merge-advisory.sh` opens the bypass for as long as the click takes and puts
it back.

The button merges every open private pull request, so each one needs a `--head` naming the commit it is at. The run
stops if one does not, whether it finds it before **READY**, during the wait or after the merge.

**A person runs it, at a terminal.** It refuses without one, and in a delegated seat run. While it waits, every
account with the admin role can push past the opened rulesets, seats that share your account included.

## Run it

Take the command from the reviewer's merge ask, which names the script's full path and one `--head` for each pull
request, or write it yourself:

```bash
bash <skills>/work-graph/scripts/merge-advisory.sh --repo <owner/name> --ghsa <GHSA-id> \
  --head <base branch>=<reviewed 40-character sha> --dry-run
```

`--dry-run` reads and prints what would change. Run it again without it:

1. Type `open`. It marks draft private pull requests ready, records each ruleset it is about to change, sets the
   admin bypass to `always` and reads it back.
2. When it says **READY**, reload the advisory page and click **Merge pull requests**.
3. It waits for every `--head` to be merged, then restores each ruleset and reads it back.
4. If a private pull request is still open, type `close`: GitHub refuses to publish an advisory while its fork has
   open pull requests.

Releasing, back-merging and publishing the advisory are still yours.

## Options

| Option | Effect |
|---|---|
| `--minutes <n>` | How long to wait for the merge: 15 by default, 60 at most. |
| `--open-all` | Also open rulesets that only forbid deletion, force-push or creation. Use it only if the page still refuses. |
| `--dry-run` | Read and print; change nothing. |
| `--restore` | Put back what an earlier run changed and could not prove restored. |

## If it stops

| Exit | Meaning | Do |
|---|---|---|
| 1 | Refused or failed. Anything it opened is restored. | Fix what it names and run it again. |
| 3 | The time limit passed with no merge of every branch. Restored. | Run it again; a branch already merged is skipped. |
| 4 | A ruleset was **not** proven restored. | Run the same `--repo` and `--ghsa` with `--restore`, or edit the ruleset's bypass list in the repository's settings. If it cannot read its record, it keeps the file: check the bypass lists, then delete it. |
| 130, 143, 129 | Interrupted. Restored. | Run it again. |

A run that is killed outright, or a machine that stops, restores nothing. What it was about to change is kept under
`~/.local/state/wheelhouse/advisory-merge/` (or `$XDG_STATE_HOME`); run `--restore` on that machine.
While a record is there, no run starts for that repository, whichever advisory it is for; the refusal names the
`--restore` command.

If you already pushed the reviewed commits to the branches yourself, run it with the same `--head`s: it changes no
ruleset and only closes the private pull requests.

## What it does not cover

- Rulesets set by an organization, which it refuses to start with.
- Classic branch protection, which it neither reads nor changes.
- Its ruleset behaviour is tested against a stand-in for GitHub only. It has not been proven on a live or scratch
  repository, so it is not known whether a ruleset that only forbids deletion and force-push must also open.
