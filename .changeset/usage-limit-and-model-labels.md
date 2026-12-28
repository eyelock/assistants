---
"@eyelock-assistants/wheelhouse": minor
---

The waker's rules for a bead's model and for a usage limit (assistants #444). A bead may carry `model:<tier>` and `effort:<level>` labels, set by a human or by the designer; whoever wakes a seat for it passes them on the `delegate_to_<seat>` call, and with no label the seat's roster tier applies. A new `usage-limit.sh` (work-graph skill) handles a delegation that failed with reason `usage_limit`: it releases the seat's session hold (`session.sh release --stopped`, which leaves a live holder's alone), records `resets_at` on the bead and reports to the desk; its `check` refuses a wake until the reset has passed, or, when the vendor gave no time, until `clear`. No retry, no tier change, never another vendor.

The doctor's new `waker rules` check warns when the desk's constitution or the dispatcher's charter lacks the rule, so an existing Wheelhouse adds it to both (the create-wheelhouse desk section and the dispatcher starter template word it). ynh reports `usage_limit` from v0.20.0, which is not released yet: on an older ynh such a stop is a plain failure and nothing here runs.
