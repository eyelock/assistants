---
"@eyelock-assistants/wheelhouse": minor
---

A session end no longer leaves a hold that needs `wake.sh --force` when bd is too busy to release it (assistants #454, narrowing #440). `wake.sh --end` first runs the new `session.sh ended`, which makes no `bd` call and writes the session's token to `.wheelhouse/sessions/<seat>.ended` (the folder holds its own `.gitignore`, so git ignores it). A later `session.sh take` that finds the hold's token in that file takes the hold without `--force`, comments on the session bead which session it replaced, and the wake shows **Hold taken from an ended session**. A live holder's token is not in the file, so it is still refused; a session that holds again removes its own token, so a resumed session is not taken for an ended one; a vendor with no session token writes no marker and behaves as before; `--force` stays for when liveness cannot be told.
