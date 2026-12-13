# Review fixes: the `miss:` labels

This is the one copy of the `miss:` list. The retro and coach skills, where a Wheelhouse has them, read
the labels it names. Changing the list is a change to this file, through the coach and a human. The
reviewer's charter says who files and closes a review fix; `seat-conduct` says what its author does.

## Why a fix was needed (the `miss:` label)

Every review fix the reviewer files carries the label `review-fix` (the label the retro health check and
the coach's cycle report select on, so a fix without it drops out of the retro), its `repo:` label and its
pull request as `external_ref`, and, as well, exactly one of these `miss:` labels, the closest fit, so each
seat's retro can see which kinds of miss come back. Label only fixes you file from now on; do not
back-label old ones.

- `miss:done-when`: the change does not show what the bead's Done-when asks for (a live run, a check, a named output).
- `miss:docs-drift`: docs, help text, code comments or release notes are left saying the old thing, or leave out the change.
- `miss:coverage`: a case the change should cover is missing (a vendor, path, caller, flag or test).
- `miss:wrong-claim`: something the pull request states is untrue (in its body, notes, docs or test names).
- `miss:branch`: CI red, a conflict, a rebase, or something committed that should not be (a binary, say).
- `miss:other`: none of these fits; the bead says in one line what kind it is.

The author comments one line on the fix bead, `missed because ...`; if they think the label is wrong, they
say so there, and the reviewer may relabel.
