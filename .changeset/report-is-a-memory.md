---
"@eyelock-assistants/wheelhouse": minor
---

`ask.sh open --kind report` no longer creates a bead: it writes one ynm memory of kind `report` in the desk's namespace, tagged with the bead it concerns (`--bead`), the way `inbox.sh note` writes a human's note, and takes no `--blocks`, `--priority` or other addressee. `memory.sh` gains the `report` kind. `ask.sh show --all` (and the desk's own `--seat`) prints the unread reports as `reports` beside the asks, names a failed read in `errors` (exit 3), and works with none present; the desk's wake lists them under "Reports to read" with the `memory.sh forget` command that retires each once relayed. The other kinds, and report beads made before this, are unchanged. A worker's report on a pull request that opened or whose head moved is not needed, since `ready-for-review.sh` prints it from the record (assistants #459).
