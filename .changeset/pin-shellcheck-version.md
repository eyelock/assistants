---
"@eyelock-assistants/dev-skills": patch
---

CI pins shellcheck to v0.11.0 (the last version it was green on) in the Check job, so a newer "stable" release (0.12.0, which brought SC2337 and an SC2115) cannot turn the job red on scripts no pull request touched.
