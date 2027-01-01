---
"@eyelock-assistants/wheelhouse": minor
---

The `work-graph` skill ships `merge-advisory.sh`, which a person runs to merge the fix in a security advisory's temporary private fork: it reads the rulesets in the way from the live API, opens their admin bypass, waits for the advisory page's merge button, restores the bypass actors and reads them back, and closes private pull requests left open. It has been tested against a stand-in for GitHub only.
