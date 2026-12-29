---
"@eyelock-assistants/wheelhouse": minor
---

Two record sensors show work that no seat can pick up. `issue-without-bead` counts open issues in a repository's lowest open release milestone that no bead has as its `external_ref`; a milestone whose description starts with `PARKED` is left out. `bead-not-dispatchable` counts ready build beads that `open-pr.sh` would refuse for their tracker item or release, which is the programme manager's to fix. Those refusals moved into `open-pr-item.sh`, which both use. Each seat that includes the plugin's sensors needs `ynh trust accept` once.
