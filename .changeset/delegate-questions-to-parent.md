---
"@eyelock-assistants/wheelhouse": patch
---

A delegate's question goes to its parent, never a dialog (assistants #520). A remote app may not show ynh's elicitation dialog, which left the person blocked. The desk `create-wheelhouse` writes now sets `delegate_questions: "model"`, `add-seat`'s `waker.sh write` sets it on the waker (the desk or the dispatcher) when unset, and the comms skill says the parent answers the question or asks the person with the question tool.

Existing Wheelhouses: add `"delegate_questions": "model"` to the `.agents/harness/plugin.json` of every harness with `delegates_to` (needs ynh 0.18.0 or later), commit, refresh the installed seats and restart their sessions. The key itself needs no `ynh trust accept`: neither the trust digest nor the content digest covers it.

Taking this version does need it, from ynh 0.19.0: the `comms`, `add-seat` and `create-wheelhouse` skills changed, so run `ynh trust accept` for every seat whose wheelhouse include takes any of them, whether or not its manifest gained the key. Until accepted again, such a seat opens with no auto-approval and no MCP pre-approval.
