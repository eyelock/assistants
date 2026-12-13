---
"@eyelock-assistants/wheelhouse": minor
---

The work-graph skill's `open-pr.sh` now does what a Wheelhouse's own copy did, so a Wheelhouse can run on the plugin's. It signs the body with the opening seat's byline as its first line (`--actor`, else `BEADS_ACTOR`, else the delegation record; the seat must be in the roster, whose top-level `wheelhouse` names the Wheelhouse in the byline), builds the body from the bead when no `--body-file` is given, refuses a title or body holding a local machine path (the new `no-local-paths.sh`, beside it), targets `hotfix/<release>` or, for a bead labelled `hotfix`, `main`, checks that `gh` printed a pull request URL, and retries the `PR:` note, exiting 3 if it still fails. Nothing in either script names a particular Wheelhouse.
