---
"@eyelock-assistants/wheelhouse": patch
---

The doctor fails on any roster seat that `ynh trust ls --format json` lists as unavailable, naming ynh's problems for each, instead of passing while every seat cannot start (assistants #491). A ynh that gives no readable answer is a warning. The check is skipped where ynh is not installed.
