---
"@eyelock-assistants/wheelhouse": patch
---

`seat-conduct` carries two changes ynw made after the plugin copy was cut (assistants #486). Under "Hand work back": `ask.sh return` refuses a bead you do not hold, so a bead you were pointed at and never claimed is claimed first and then returned (not an `ask:report`); a seat whose charter forbids claiming tells the desk with an `ask:report` naming the bead; and a seat says it handed the bead back and stops, without offering to do the work later. The description now names the triggers its eval missed (load it first, before any Bash command or write; notes on a bead; making a worktree to fix or test a branch; never `git stash`; the `miss:<kind>` label) and what it is not for (wake, add-seat, a retro's rounds, release planning). Carrying the 105 ynw eval cases over is left for a follow-up.
