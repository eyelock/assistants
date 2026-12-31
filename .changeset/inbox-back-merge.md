---
"@eyelock-assistants/wheelhouse": patch
---

inbox.sh show lists a ready back-merge under Ready to merge (assistants #577): it reads a work bead's last `PR:` note, not its first, and ready-for-merge.sh writes a `PR: <url>` line with the verdict when the bead's last one names another pull request, as a back-merge's release bead does.
