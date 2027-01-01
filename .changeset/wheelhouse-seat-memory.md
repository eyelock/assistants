---
"@eyelock-assistants/wheelhouse": patch
---

A new Wheelhouse, and a new seat, is set up with memory of its own from the first session (assistants [#620](https://github.com/eyelock/assistants/issues/620)). `ynm client install ynh` writes `ynm hook session-start` with no namespace, so a seat set up that way started with every seat's notes. The new `add-seat` script `ynm-setup.sh` installs ynm in a harness with exactly one start hook, which loads `seat/<command>`, `common` and your own notes; `create-wheelhouse`, `add-seat`, the tutorial, the README and the doctor's fixes use it. The wake now tells a seat to save "remember this" in its own namespace. Needs ynm 0.6.7 or later.

**Existing Wheelhouses:** run `bash <plugin>/skills/add-seat/scripts/ynm-setup.sh` at the Wheelhouse root, and once with `--harness harnesses/<command>` for each seat; commit the manifests and `git add -f .ynm/config.json`; refresh the installed seats, accept the changed hooks with `ynh trust accept`, and restart their sessions. A note already saved without a seat's namespace stays where it is.
