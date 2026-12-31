---
"@eyelock-assistants/wheelhouse": patch
---

A wake no longer tells an established seat that it is its first session because its memory is large (assistants #573). The wake read the seat's memory with one recall, which returns at most 200 memories, so a namespace full of others (the desk's reports) left out the identity, and the handoff notes with it. It now makes one recall for each kind it shows, side by side.
