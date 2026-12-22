# termq-docs

A [ynf](https://github.com/eyelock/ynf) factory for small documentation fixes to
[TermQ](https://github.com/eyelock/TermQ). It takes issues labelled `ynf:docs` and opens draft pull
requests that touch only the help pages and the README. **Its lane is switched off.**

| File | Holds |
|---|---|
| `.agents/factory/factory.yaml` | The repositories the factory works on |
| `.agents/factory/lanes.yaml` | The lane: which tickets, which harness, what happens next |
| `.agents/harness/plugin.json` | The harness the lane runs |

## Before switching it on

1. ynf must be able to read a factory from a folder: [ynf #301](https://github.com/eyelock/ynf/issues/301).
   Today it looks only at the root of a repository.
2. Create the `ynf:docs`, `ynf:working`, `ynf:proposed` and `ynf:needs-human` labels on eyelock/TermQ.
3. Build the harness image, from the root of this repository:

   ```bash
   ynh image termq-docs --from . --path factories/termq-docs --trust --entrypoint agent \
     --tag termq-docs-harness:pilot
   ```

4. Set `enabled: true` in a pull request. ynf reads the default branch, so a change takes effect
   when it is merged.
