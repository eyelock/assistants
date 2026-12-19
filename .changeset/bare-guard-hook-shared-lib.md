---
"@eyelock-assistants/wheelhouse": patch
---

`add-bare-guard-hook.sh` now follows the other scripts' conventions: it sources `wheelhouse-lib.sh` (`need`, `die`), prints its header as usage on a bad vendor or folder, and refuses an unknown option with exit 2. A missing `jq` now exits 3, as in the other scripts (it was 2).
