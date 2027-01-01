---
"@eyelock-assistants/wheelhouse": patch
---

`wake.sh`, `ask.sh show` and `inbox.sh show` pass large values to `jq` as files read from pipes, not as arguments. Linux refuses one argument over 131072 bytes, so a desk wake with many asks failed there (assistants #544).
