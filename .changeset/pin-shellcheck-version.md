---
"@eyelock-assistants/dev-skills": patch
---

CI pins shellcheck to v0.12.0 in the Check job, so a newer "stable" release cannot turn that job red on scripts no pull request touched. The plugin scripts jobs are not pinned: ubuntu runs the runner's shellcheck (0.11.0) and macOS runs whatever brew installs (latest). The scripts are fixed for the SC2337 and SC2115 findings 0.12.0 brought.
