---
"@eyelock-assistants/wheelhouse": minor
---

The doctor checks a Wheelhouse's telemetry when it opted in (`wheelhouse.json` holds `telemetry.relay_port`): ynr at 0.6.0 or later, the standing relay running on the configured port, the key file present with mode 0600 and outside the repository and the spool, `ynh run`'s relay endpoint matching, and `ynr doctor`'s unknown vendor attribute names as a warning. A Wheelhouse that did not opt in gets no telemetry check and no warning. The doctor also knows the `telemetry` key of `wheelhouse.json`, which it used to report as unknown. Closes #100.
