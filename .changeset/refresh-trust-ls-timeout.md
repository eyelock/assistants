---
"@eyelock-assistants/wheelhouse": patch
---

`refresh` no longer reports "ynh trust ls gave no listing: trust not checked" for a listing that works. The full `ynh trust ls --format json` takes about 40 seconds with a full roster and was cut off by the 30-second `WL_YNH_SECS` limit, so changed seats went unreported. It now has its own limit, `WL_TRUST_SECS` (120), and a listing that times out or does not parse is a failure (`failed` true, exit 3), not a note.
