---
"@eyelock-assistants/apple-calendar": patch
"@eyelock-assistants/assistants-dev": patch
"@eyelock-assistants/david": patch
"@eyelock-assistants/github": patch
"@eyelock-assistants/gmail": patch
"@eyelock-assistants/google-calendar": patch
"@eyelock-assistants/google-drive": patch
"@eyelock-assistants/imessage": patch
"@eyelock-assistants/planner": patch
"@eyelock-assistants/researcher": patch
"@eyelock-assistants/respond": patch
"@eyelock-assistants/slack": patch
"@eyelock-assistants/sweep": patch
"@eyelock-assistants/tester": patch
"@eyelock-assistants/triage-skills": patch
---

The ynh harnesses move from `ynh/` to `harnesses/`. Install or include one with `--path harnesses/<name>`, or `"path": "harnesses/<name>"`. A harness installed from `ynh/<name>` on a branch must be installed again from the new path; a reference pinned to an earlier tag or commit still works. The scripts, indexes and docs use the new folder.
