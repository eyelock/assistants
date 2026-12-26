---
"@eyelock-assistants/infra-skills": minor
---

gh-os-repo covers all six security settings of a public repository: it now also turns on Dependabot alerts, CodeQL code scanning default setup and private vulnerability reporting, audits each setting per repository before and after, changes nothing on a repository that is not public, and records the settings in Terraform where the repository is managed by it, saying which two the GitHub provider has no resource for.
