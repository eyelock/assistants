---
"@eyelock-assistants/wheelhouse": patch
---

vet-skill says which SkillSpector baseline an accepted finding goes in. Under the include gate, an included skill's rule goes in the included baseline at the staged path `<org>/<repo>/<sha12>/<skill>/<file>`. Without the gate it goes in `.skillspector-baseline.yaml` with a path relative to the scanned skill folder, not to the repository root, and the scan is run with that baseline.
