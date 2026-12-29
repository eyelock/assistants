---
"@eyelock-assistants/wheelhouse": minor
---

`create-wheelhouse` writes a starter `wheelhouse.json` with the guards in `log` mode (`guards.mode`), an empty `shared_checkouts` list and `protected_branches` naming the first branch, and gives the desk's include of the plugin `"hooks": true`, so a new Wheelhouse has its guards and rule sensors from its first commit and passes `ynh check` with nothing declared by hand (assistants #317). A new test runs the starter file through every rule sensor. A new how-to, `docs/wheelhouse/adopt-guards-and-sensors.md`, takes an existing Wheelhouse through the same steps: pin the include, add `"hooks": true`, fill `wheelhouse.json`, commit a baseline, start each guard in `log` mode, then turn each to `block`.
