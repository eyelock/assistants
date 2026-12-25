---
"@eyelock-assistants/wheelhouse": minor
---

**Breaking:** a Wheelhouse's own shared skills, the roster among them, now live in `.agents/skills/`, not in a root `skills/` folder, and each seat's `../..` include takes `"path": ".agents"`. The scripts, sensors, guards and `create-wheelhouse` read only the new place: there is no fallback, and the doctor fails on a leftover root `skills/` or a missing roster. To move an existing Wheelhouse, follow "The Wheelhouse's shared skills" in the plugin's README in one commit, with no seat running.
