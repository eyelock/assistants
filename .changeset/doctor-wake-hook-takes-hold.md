---
"@eyelock-assistants/wheelhouse": patch
---

The doctor gains the check "wake hooks take the session hold" (an error), and the `no-forked-scripts` rule sensor reports it. A seat's session-start hook that runs any `wake.sh` other than the installed wake skill's (for example a copy kept in the Wheelhouse's `scripts/`) never takes the seat's session hold, so a second session of that seat starts without being refused. That is what let Gahan's retro and a dispatch both start at 14:31 on 2026-12-12: `session.sh take` is atomic (three simultaneous takes against real bd gave one `held` and two `refused`, ten rounds out of ten), but ynw's hooks ran a copy of `wake.sh` that predates `session.sh`. The sensor fixtures' hooks now name the installed `wake.sh`. Closes #406.
