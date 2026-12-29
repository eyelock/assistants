---
"@eyelock-assistants/wheelhouse": patch
---

`refresh` now acts on seats ynh lists as `accepted (content changed)`, which it used to ignore, so their next unattended runs opened at permission `none`. From a clean checkout on `origin/main` it accepts them itself with `ynh install --trust` when only instructions, skills, agents or rules changed. A change to what a seat runs or may reach, a new include source, an unpinned include, an include or symlink that leads outside the checkout or to what git ignores, a seat with slash commands, or a delegating seat while any seat needs a person is still listed for a person, with why. `"refresh_accept": "all"` in `wheelhouse.json` accepts every change. The report's new `acceptance` object lists each acceptance and each held seat.

**Upgrading:** this is on by default. A merged `main` is not proof that a person reviewed it where seats share one GitHub account and merge guards only log.
