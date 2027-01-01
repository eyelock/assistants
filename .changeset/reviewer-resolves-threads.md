---
"@eyelock-assistants/wheelhouse": patch
---

A reviewer now resolves each settled review thread before a ready verdict, taking the pull request out of draft or asking for a merge: its fix checked, no code change needed, or its finding no longer applying. It resolves its own, other review seats' and bots' threads and leaves a person's for them, so in a repository that requires resolved threads a seat's finding no longer blocks the merge once settled. The `work-graph` skill's "Resolve review threads" has the two commands, and the review-fix steps say the author's reply does not resolve a thread. An existing Wheelhouse gets the rule through these skills; its reviewer charter is its own copy of the starter-team template and is not rewritten.
