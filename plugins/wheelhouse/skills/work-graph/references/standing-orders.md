# Standing orders

A standing order is a person's permission, given ahead of time, for seats to merge, tag or publish
(assistants #565). It is a record in the Wheelhouse's repository, `standing-orders.json` at its root,
not a bead and not a note.

```json
{
  "orders": [
    {
      "date": "2026-12-29",
      "words": "Merge anything green with a ready verdict until Friday.",
      "actions": ["merge"],
      "repos": ["acme/tool"],
      "conditions": ["review-at-head", "green-checks"],
      "ends": "2027-01-01T18:00:00Z"
    }
  ]
}
```

| Field | What it holds |
|---|---|
| `date` | when the person gave it |
| `words` | their own words, quoted |
| `actions` | any of `merge`, `tag`, `publish` |
| `repos` | the repositories it covers, each `owner/name` |
| `conditions` | what must hold, from `review-at-head` (the latest verdict on the pull request's current head is `✅ ready to merge`) and `green-checks` (there are checks, and each passed or was skipped); `[]` for none |
| `ends` | when it stops, in UTC: `2027-01-01T18:00:00Z` |

Every field is required. An order with one missing or not understood is ignored, and says so.

## Proposing one

A seat proposes an order in a pull request, from the person's own message: quote their words, and
copy no permission they did not give. **It is in force only once a person merges it.** An order given
in chat is not in force until then. Withdrawing one is another merge that removes it.

## Who reads it

- `<skills>/work-graph/scripts/orders.sh` reads the file from `origin/main`, after fetching it, never
  from a working tree or a local branch. No file gives no orders. A file that can't be fetched or read,
  or an order past its end time, gives no permission.
- The desk's and the releaser's wakes show the orders in force.
- The guard's `outward` rule lets `gh pr merge <number> -R <owner>/<repo>` (or with the pull request's
  URL) and GitHub's `merge_pull_request` run when an order covers it, and names the order; otherwise it
  objects. It does not cover `--admin` or `--auto`, or a merge in the Wheelhouse's own repository,
  where orders are put in force. It does not yet let a tag or a publish run: it objects to both,
  whatever an order says.
