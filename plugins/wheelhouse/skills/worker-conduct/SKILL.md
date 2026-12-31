---
name: worker-conduct
description: How a worker seat of a Wheelhouse (and any seat that builds a bead into a handover, such as a tutor for a docs bead) hands over work - hand over as the constitution's Handing over work says (a draft pull request only through open-pr.sh, never gh pr create by hand, keeping the bead open until it merges; or uncommitted changes, closing the bead once handed over), close a build bead with what actually happened, end a headless run with a report to the desk, and who owns a review fix. Use whenever you commit and are about to open, update or describe a pull request, when you are about to close a build bead, or when a review fix bead arrives for a pull request you wrote. Load seat-conduct as well.
allowed-tools: Bash Read
---

# Worker conduct

What a seat that builds beads shares beyond `seat-conduct` (which it also loads, and whose precedence
rule holds here too: the constitution wins where it differs). A seat's charter says which beads it may
take and what it may not do; this is only how a build is handed over. `<command>` is your seat's
command, `<wheelhouse>` the Wheelhouse's name and `<skills>` the folder holding this skill's folder.

## Handing over

Hand over as your constitution's "Handing over work" says. It names one of two modes:

- **A draft pull request.** Open it only with the `work-graph` skill's `open-pr.sh`
  (`bash <skills>/work-graph/scripts/open-pr.sh --dir <the Wheelhouse's root> --bead <id>`, from the
  repository's worktree), never `gh pr create` by hand. It links the bead's tracker item, sets its
  release and writes the closing link, and refuses a bead with no item unless the bead is labelled
  `housekeeping` or its `repo:` label names a repository in `tracker.json`'s `exempt_repos`. It signs the
  body for you: your byline (`**<Name>** · <wheelhouse> <role> seat`) goes first in the body, whether it
  builds the body or you give it a `--body-file`, and a file you already signed is not doubled. It knows
  who you are from `--actor <command>`, else `BEADS_ACTOR`, else the delegation record of a headless run,
  and refuses, opening nothing, when none names a seat in the roster (a `--dry-run` posts nothing, so it
  is not refused for want of a seat and reports `signer: none`). It also refuses, even on a dry run, a
  title or body holding a local machine path (it names the line), so write repository-relative paths. It
  notes the pull request on the bead (`PR: <url>`, which is how the dispatcher and your wake know it is
  open). The pull request is a draft; a human merges. Keep the bead open until it merges.
- **Uncommitted changes.** Leave the work in your worktree as the constitution says and close the bead
  with what actually happened once it is handed over.

## When the pull request delivers its item

`open-pr.sh` writes the closing link itself. On GitHub that is `Closes` when your bead is the last open one
on the item and `Part of` when others remain, so never write a closing keyword by hand to do its job. But if
your pull request delivers the item (what it asks for is done) while `open-pr.sh` wrote `Part of`, or the work
finished an item no open bead names, say so on the bead and report it to the desk (an `ask:report`, as under
"Ending a headless run"), so the item is closed with the pull request as evidence. A merged pull request that
delivers an item and leaves it open is how a bead is later cut for work already done. Never leave the pull
request naming a different item than the one it delivers.

## Signing off for DCO

A repository checks DCO (Developer Certificate of Origin) when a pull request there runs a DCO check, or its
guides ask for a `Signed-off-by` line. There, commit with `git commit -s`. For commits already made, run
`git rebase --signoff "$(git merge-base origin/<base> HEAD)"`, which signs off your branch's commits without
moving them onto the newer base. If you had pushed them, push the rewritten branch with the
`--force-with-lease` option, which refuses when the remote branch has moved. If the branch
holds a merge commit (the rebase would flatten it) or another author's commit (you would sign it off), ask
the desk first.

## Closing

For a pull request, keep a build bead open until it merges, then close it with what actually happened,
linking the pull request. A review fix is a bead for the pull request's author, so if you wrote the pull
request, the fix bead is yours; the steps are in `seat-conduct`, "A review fix on your pull request". Do
not close a review fix bead before the reviewer is satisfied; who closes it then is in the same section. Your reply on a review thread does not resolve it: the reviewer resolves it after checking your fix or answer (a person's thread is theirs to resolve).

A CI bead (label `source:ci`) with a pull request's URL as its `external_ref` is fixed on that pull
request, whoever wrote it: push to its branch, never run `open-pr.sh`, and leave the bead open. Once your
fix is pushed, note the pull request on the bead yourself (`bd note <id> "PR: <url>" --actor <command>`):
no script does, and that note is how the dispatcher and your wake know the bead is waiting on a merge,
not being worked on. The patrol closes it when the pull request merges. A CI bead with no `external_ref`
is for the default branch and is built like any other bead.

## Ending a headless run

A headless run ends with no one listening for its result. A pull request that opened, or whose head moved, needs
no report from you: where the Wheelhouse's patrol runs a finished-work sensor (`ready-for-review.sh`), it prints
that finish from the record within one patrol tick. Report only what no sensor sees: work that is blocked, failed
or given up, or an item your pull request delivers and leaves open (above). File one report to the desk:
`bash <skills>/work-graph/scripts/ask.sh open --kind report --to <wheelhouse> --from <command> --repo <repo> --bead <bead> --title <title> --description <text>`
(a report goes to the desk, whose command is `<wheelhouse>`; it is a ynm note, not a bead, and the desk retires it
once relayed), the title naming the bead and the description naming the bead and what stopped it, or the item to close and the
pull request. Do it once.
Where the Wheelhouse has no such sensor, a finished pull request is still reported this way, with the pull request
as a link and its head commit.

## Asks

At each natural break (after closing or handing back a bead, and before picking up the next) run
`bash <skills>/work-graph/scripts/ask.sh show`. `ask.sh` lives in the `work-graph` skill, never a
Wheelhouse's own `scripts/`. `seat-conduct` says what each kind of ask is.
