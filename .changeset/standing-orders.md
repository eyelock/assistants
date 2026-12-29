---
"@eyelock-assistants/wheelhouse": minor
---

Standing orders record merge and release permission in the Wheelhouse's repository (assistants #565). An order in `standing-orders.json` has the date, the person's words, the actions (`merge`, `tag`, `publish`), the repositories (`owner/name`), the conditions (`review-at-head`, `green-checks`) and an end time. The new `work-graph` script `orders.sh` reads it from `origin/main` after a fetch, never from a working tree; an order past its end time, or incomplete, has no effect, and a file that cannot be read gives no permission. The desk's and the releaser's wakes show the orders in force. The guard's `outward` rule lets a `gh pr merge` that names its repository, or `merge_pull_request`, run when an order covers it, and names that order; `--admin`, `--auto` and merges in the Wheelhouse's own repository are never covered, and tags and publishes are still refused.
