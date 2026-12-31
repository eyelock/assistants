# Review fixes: one round bead, and the `miss:` kinds

This is the one copy of the `miss:` list and of the shape of a review round's bead. The retro and coach
skills, where a Wheelhouse has them, read what it names. Changing it is a change to this file, through the
coach and a human. The reviewer's charter says who files and closes a round bead; `seat-conduct` says
what its author does.

## One bead for each ❌ round

A ❌ review round files at most one bead, however many findings it has, titled
`<repo> #<n> review fixes at <sha7>` (the pull request's head the review read). It is created already
assigned to the pull request's author, with:

- the label `review-fix` (the label the retro health check and the coach's cycle report select on, so a
  round bead without it drops out of the retro), its `repo:` label, and the pull request's URL as
  `external_ref`;
- one `miss:<kind>` label for each distinct kind among its findings (the kinds are below);
- a checklist as its body: one line for each finding, `- [ ] miss:<kind> <the finding> ([comment](<review comment link>))`.

No `discovered-from` dependency: the `external_ref` and the work bead's review note link them. A later ❌
round on the same pull request is a new round bead at its new head.

The author claims it, pushes, and posts one comment: the commit, then one line `missed because ...` for
each checklist item, in checklist order. The reviewer re-checks each item, resolves the review
threads that are settled and its to resolve (the `work-graph` skill's "Resolve review threads"), and once
satisfied the bead is closed as below.

## Who closes it

The author holds the claim, so `bd close` refuses every other seat without `--force`. Whether the
reviewer may force it is the Wheelhouse's choice, written in `wheelhouse.json`'s `sanctioned_force` and
described in its constitution. A new Wheelhouse does not list it.

- **The reviewer's forced close is listed:** the reviewer closes the bead with `--force`, with a reason
  saying what they re-checked.
- **It is not listed:** no seat forces. The reviewer comments `accepted at <sha7>` on the round bead and
  asks the author to close it (an `ask:request`). The author, who holds the claim, then closes it with a
  reason naming the commit and the acceptance.

Either way the author never closes it before the reviewer is satisfied.

Worked example, a round with two findings on `ynh #636` at `abc1234`:

```
title:        ynh #636 review fixes at abc1234
assignee:     the pull request's author
external_ref: https://github.com/eyelock/ynh/pull/636
labels:       review-fix, repo:ynh, miss:docs-drift, miss:coverage
body:
  - [ ] miss:docs-drift the README still says --end pushes ([comment](https://github.com/eyelock/ynh/pull/636#discussion_r1))
  - [ ] miss:coverage no test for the empty-list case ([comment](https://github.com/eyelock/ynh/pull/636#discussion_r2))
```

The author's one comment:

```
Fixed in ynh #636 commit def5678.
missed because I changed the code and searched only the diff's files for the old wording
missed because I tested the full list and never the empty one
```

That is one bead, two checklist items, two `miss:` labels and one comment. The retro counts two misses
(one `miss:docs-drift`, one `miss:coverage`), one for each checklist line.

## The kind of each miss (`miss:`)

Each checklist item names exactly one of these kinds, the closest fit, and the round bead carries one label
for each distinct kind, so each seat's retro can see which kinds of miss come back. Label only what you
file from now on; do not back-label old beads. A review fix filed before round beads, one bead for one
finding with a `miss:` label and no checklist, is counted once, by its label.

- `miss:done-when`: the change does not show what the bead's Done-when asks for (a live run, a check, a named output).
- `miss:docs-drift`: docs, help text, code comments or release notes are left saying the old thing, or leave out the change.
- `miss:coverage`: a case the change should cover is missing (a vendor, path, caller, flag or test).
- `miss:wrong-claim`: something the pull request states is untrue (in its body, notes, docs or test names).
- `miss:branch`: CI red, a conflict, a rebase, or something committed that should not be (a binary, say).
- `miss:other`: none of these fits; the bead says in one line what kind it is.

If the author thinks a kind is wrong, they say so on that item's `missed because` line, and the reviewer may
relabel.
