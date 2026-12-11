---
"@eyelock-assistants/dev-skills": patch
---

CI pins shellcheck to v0.12.0 in the Check job, the same version the macOS plugin-scripts job runs, so a newer "stable" release cannot turn either job red on scripts no pull request touched. The scripts are fixed for the SC2337 and SC2115 findings 0.12.0 brought.
