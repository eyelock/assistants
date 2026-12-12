---
"@eyelock-assistants/wheelhouse": minor
---

Four more rule sensors under `sensors/rules/`, in the same shape as the first five, each with a tripping fixture and offline tests. `seat-skills-match-role` fails when a seat's manifest `pick`s a skill its group's list in the roster's `skills.groups` (desk, crew, standing, workers) does not name, nor the seat's own `skills`; `add-seat` documents the lists. `facts-single-source` fails when the constitution or a charter restates the count or the wording of the sanctioned `--force` cases that `wheelhouse.json` holds in `sanctioned_force`; other keys may be added later from real drift. `prose-budget` fails when the constitution or a charter has more words than `budgets.constitution_words` or `budgets.charter_words`, declared with `ratchet: count`. `guards-not-relaxed` reports a guard in `log` mode (`guards.mode` or `guards.overrides`) and is advisory: it does not block. `ynh check --calibrate` reports all four calibrated.
