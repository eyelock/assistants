---
"@eyelock-assistants/wheelhouse": patch
---

The Wheelhouse guard hook (`hooks/guard.sh`) is steadier. Its `guard.log` is bounded: past `WHEELHOUSE_GUARD_LOG_MAX` bytes (default 1 MiB) it moves to `guard.log.1`. Here-document body lines (for example `gh pr merge 12` quoted in a `bd comments add` heredoc) are no longer read as commands, so they raise no false objection. With no seat label and no `wheelhouse.json` the hook logs an objection and lets the call run, instead of blocking.
