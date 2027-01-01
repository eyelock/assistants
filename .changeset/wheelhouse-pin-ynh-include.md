---
"@eyelock-assistants/wheelhouse": patch
---

The desk template and the tutorial pin the `https://github.com/eyelock/ynh` include to the commit of ynh v0.19.5 with `path: skills`, so `ynh check .` is not refused at a new desk and ynh's own sensors stay out of it (assistants [#624](https://github.com/eyelock/assistants/issues/624)). An existing desk can make that include match: add the `ref` and `"path": "skills"`, and drop the `skills/` prefix from `pick`.
