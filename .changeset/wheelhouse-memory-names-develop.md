---
"@eyelock-assistants/wheelhouse": minor
---

The parts of the plugin that only `develop` has use the new memory names too: the retro health check (which also reads notes not yet moved), the forced-start report, the `retro`, `coach` and `wake` skills' text, and `wake.sh --set` (assistants [#617](https://github.com/eyelock/assistants/issues/617)). The prepared brief needs no hook of its own: the one `ynm-setup.sh` writes loads what it needs, and the doctor's brief check covers only ynm's configuration and version (ynm 0.8.1 or later). The brief wake's `ynm context` line names the namespaces on the seat's own hook. `wake.sh --set` reads a hook line's quotes and `$(id -un)`, and its `YNM_CONTEXT_NAMESPACES` when the line has no `--namespace` (assistants [#620](https://github.com/eyelock/assistants/issues/620)).

ynm 0.8.1 or later is now needed (0.6.0 asked for 0.8.0): this version's wake runs its memory recalls side by side, and on 0.8.0 they can lock each other out while the index is built, so a seat cannot read its memory (ynm #350).
