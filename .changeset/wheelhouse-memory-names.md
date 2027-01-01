---
"@eyelock-assistants/wheelhouse": minor
---

Every memory name now carries the Wheelhouse's name, so two Wheelhouses with a seat of the same name are kept apart (assistants [#617](https://github.com/eyelock/assistants/issues/617)). Names are `wheelhouse/<name>/seat/<seat>`, `wheelhouse/<name>/human/<human>`, `wheelhouse/<name>/shared` and `wheelhouse/<name>/roadmap`, where `<name>` is the desk's `labels.wheelhouse`, and one function builds them all. Facts and events are saved in the shared namespace. `add-seat`'s `ynm-setup.sh` sets each harness to save in its own namespace (`YNM_NAMESPACE`), to load only its own, shared and your own notes (`YNM_CONTEXT_NAMESPACES`, `@me`), and writes the desk's label on each seat, and pins a ynm include that has no `ref` to the installed ynm's release commit. The doctor reports a harness whose hook flags and load setting name different lists. Needs `ynm` 0.8.0 or later.

**Existing Wheelhouses:** give the desk a `labels.wheelhouse` if it has none. With the seats stopped and the memory stores backed up, run `ynm-setup.sh` for the desk and each seat, run the `ynm move` commands it prints (dry runs without `--yes`), then `ynh update` and `ynh trust accept`. Until the notes are moved, session start does not load them; the wake and the doctor say so.

**Which Wheelhouses these steps are for:** one that pins a release of the plugin. Neither of the two Wheelhouses in use today can move to 0.6.0 as released from `main`: both pin a `develop` commit, and both wait for the `develop` commit carrying the same change. 0.6.0 lacks `develop`'s skills (such as `retro` and `seat-conduct`) and its roster place, so their seats would not assemble and their desks would wake without a wake block.

**Known limit:** a live seat session has not been tried with the new names. One `ynh trust accept` at a desk is expected to cover its seats; a person has not yet tried it.
