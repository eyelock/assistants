---
"@eyelock-assistants/wheelhouse": minor
---

A reviewed pull request no longer makes a merge bead. `ready-for-merge.sh` still sets the merge label and takes the pull request out of draft, but now writes the verdict as one note on the work bead, `review <sha7> ✅ merge:<method>`, and refuses a second ✅ at the same head. `inbox.sh show` lists every open work bead whose latest review note is ✅ at its pull request's current head under a new `ready` list ("Ready to merge" in the desk's wake), each with its link and merge method; a moved head, a draft or a conflict holds it, and it leaves by itself when the work bead closes on the merge. `report.sh` reads a pull request's stage (ready to merge, fix needed, awaiting a decision) from the latest review note, still falling back to old review and merge beads, and the `ready-without-ask` record sensor counts a ✅ note as covering a pull request. `inbox.sh assign --kind merge` and decision beads are unchanged.
