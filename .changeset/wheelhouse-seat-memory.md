---
"@eyelock-assistants/wheelhouse": patch
---

A new Wheelhouse, and a new seat, is set up with memory of its own from the first session (assistants [#620](https://github.com/eyelock/assistants/issues/620)). `ynm client install ynh` writes `ynm hook session-start` with no namespace, so a seat set up that way started with every seat's notes. The new `add-seat` script `ynm-setup.sh` installs ynm in a harness with exactly one start hook, which loads `seat/<command>`, `common` and the `user` notes; `create-wheelhouse`, `add-seat`, the tutorial, the README and the doctor's fixes use it. The wake now tells a seat to save "remember this" in its own namespace. Needs ynm 0.6.7 or later.

**Known limits:** Until wheelhouse 0.6.0 puts the Wheelhouse's name in each namespace, don't use one seat name in two Wheelhouses on the same machine: their personal notes for that name (what a seat is told to remember) share one namespace. The user's notes load as `user`, every `user/` namespace, so in a memory store several people share a seat can load another person's `user/` notes, until 0.6.0 loads only your own.

**Existing Wheelhouses:** run `bash <plugin>/skills/add-seat/scripts/ynm-setup.sh` at the Wheelhouse root, and once with `--harness harnesses/<command>` for each seat; commit the manifests and `git add -f .ynm/config.json`; refresh the installed seats, accept the changed hooks with `ynh trust accept`, and restart their sessions. A note already saved without a seat's namespace stays where it is.
