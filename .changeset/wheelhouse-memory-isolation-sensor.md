---
"@eyelock-assistants/wheelhouse": patch
---

A new blocking rule sensor, `memory-isolation`, proves under `ynh check` that each seat, and the desk, starts with its own notes and the shared ones and no other seat's (assistants [#619](https://github.com/eyelock/assistants/issues/619)). It plants codewords in a scratch store and runs each harness's own `ynm hook session-start` commands at the three block sizes, with no model.

**Existing Wheelhouses:** `ynh check` now needs `ynm` 0.6.7 or later on the `PATH`, in CI too, and fails for a harness whose ynm start hook has no namespace or that has none (fix: `add-seat`'s `ynm-setup.sh`). Every seat that includes the plugin carries the sensor, so accept the changed trust once with `ynh trust accept`.
