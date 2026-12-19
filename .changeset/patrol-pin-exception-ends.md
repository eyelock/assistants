---
"@eyelock-assistants/wheelhouse": minor
---

The patrol reports a pin at a develop commit (no release tag) as `pin-bump-due` once its repository has a release at or above a version the Wheelhouse sets in `wheelhouse.json` under `pin_exceptions` (`{"<owner>/<name>": {"from": "0.6.0", "prefix": "v"}}`; the prefix must match the repository's release tags, `@eyelock-assistants/wheelhouse@` for the wheelhouse plugin), so a time-boxed exception no longer ends unnoticed. With no setting, such a pin is still skipped (assistants #481).
