---
"@eyelock-assistants/wheelhouse": patch
---

A Wheelhouse whose work graph runs in bd's proxied-server mode (`dolt_mode: proxied-server` in `.beads/metadata.json`) is no longer slowed or misreported by the plugin. A new helper, `wl_proxied`, reads the mode. There, `wl_queue_enter` takes no turn in the per-Wheelhouse queue: the Dolt server runs calls side by side, and the queue only put them back in single file (8 seats at once: a read's worst 2.89s through the queue, 0.47s without). `wl_dolt_remote` answers `server` without asking bd, which refuses `bd dolt remote list` there. So a session's wake and end skip the work-graph sync instead of reporting a refused check as "bd busy", and the Wheelhouse's scheduled push carries the graph. The doctor's "work graph shared" check reads the remote from the server and looks for a scheduled push that calls `dolt_push`.
