---
"@eyelock-assistants/wheelhouse": minor
---

The parts of the plugin that only `develop` has use the new memory names too: the retro health check (which also reads notes not yet moved), the forced-start report, the `retro`, `coach` and `wake` skills' text, and `wake.sh --set` (assistants [#617](https://github.com/eyelock/assistants/issues/617)). The prepared brief no longer needs a hook of its own: the one `ynm-setup.sh` writes loads what it needs, and the doctor's brief check now covers only ynm's configuration and version (ynm 0.8.0 or later). `wake.sh --set` reads a hook line's quotes and `$(id -un)`, and its `YNM_CONTEXT_NAMESPACES` when the line has no `--namespace` (assistants [#620](https://github.com/eyelock/assistants/issues/620)).
