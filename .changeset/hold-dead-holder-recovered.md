---
"@eyelock-assistants/wheelhouse": patch
---

A seat's session hold no longer needs forcing when its run ended without a handoff or died on a usage limit: the hold records the holder's ynh session id (`YNH_SESSION_ID`), and a later start that finds that session absent from `ynh ps` takes the hold back itself (`session.recovered`, a comment on the session bead, "Dead hold taken back" in the wake). A holder still listed by `ynh ps` is still refused, and when liveness cannot be told (no ynh, `ynh ps` failing, a hold with no ynh id) the start is refused as before and `wake.sh --force` stays. A session-end hook does not run when a run is killed (a usage limit, a crash, the session closed), so nothing released the hold; recovery at the next start covers every such exit (assistants #440).
