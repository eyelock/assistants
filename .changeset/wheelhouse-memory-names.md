---
"@eyelock-assistants/wheelhouse": minor
---

Every memory name now carries the Wheelhouse's name, so two Wheelhouses with a seat of the same name are kept apart (assistants [#617](https://github.com/eyelock/assistants/issues/617)). Names are `wheelhouse/<name>/seat/<seat>`, `wheelhouse/<name>/human/<human>`, `wheelhouse/<name>/shared` and `wheelhouse/<name>/roadmap`, where `<name>` is the desk's `labels.wheelhouse`, and one function builds them all. Facts and events are saved in the shared namespace. `add-seat`'s `ynm-setup.sh` sets each harness to save in its own namespace (`YNM_NAMESPACE`), to load only its own, shared and your own notes (`YNM_CONTEXT_NAMESPACES`, `@me`), and writes the desk's label on each seat, and pins a ynm include that has no `ref` to the installed ynm's release commit. The doctor reports a harness whose hook flags and load setting name different lists. Needs `ynm` 0.8.0 or later.

**Existing Wheelhouses:** give the desk a `labels.wheelhouse` if it has none. With the seats stopped and the memory stores backed up, run `ynm-setup.sh` for the desk and each seat, run the `ynm move` commands it prints (dry runs without `--yes`), then `ynh update` and `ynh trust accept`. Until the notes are moved, session start does not load them; the wake and the doctor say so.
