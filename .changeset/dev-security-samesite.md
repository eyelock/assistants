---
"@eyelock-assistants/dev-skills": patch
---

dev-security no longer asks for `SameSite=Strict` on every cookie: sign-in that returns from another site needs `Lax`. It also says to clear a cookie with the attributes it was set with.
