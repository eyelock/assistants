---
"@eyelock-assistants/wheelhouse": minor
---

Model tiers resolve through ynh (assistants #443). The roster names each seat's tier word only (`fast`, `balanced` or `deep`), and `models.tiers` and the `wl_tiers` jq definition are gone: ynh resolves a tier to the vendor's model from the adapter's row, the harness's `model_tiers` and the user's config. `model.sh` prints the seat's tier word in the `value` and `flag` formats (a per-vendor `models.<vendor>` override stays and passes as a direct model value), and its `json` format adds `resolved`, the model `ynh info --format json` gives the seat's harness. The doctor's new `model drift` check calls `ynh info --format json` for each seat and warns when the harness's `default_model`, or the desk's `delegates_to` entry, resolves to a different tier or model than the roster names, and when a seat's tier has no model on its vendor; a new `roster model tiers` check flags a roster that still names `models.tiers`.

Migration: the plugin's `fast` meant Sonnet and ynh's `fast` means Haiku, so a roster (and a starter-team seat) relying on `fast` for Sonnet moves to `balanced`. Remove `models.tiers` from the roster; to change what a tier means for a vendor use the harness's `model_tiers` or ynh's config. Needs ynh 0.18.1 or later (capabilities 0.12.0 for the tier fields in `ynh info`).
