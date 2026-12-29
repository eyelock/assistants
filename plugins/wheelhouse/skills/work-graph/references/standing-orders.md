# Standing orders

A standing order is a person's permission, given ahead of time, for seats to merge, tag or publish
(assistants #565). It is a record in the Wheelhouse's repository, `standing-orders.json` at its root,
not a bead and not a note.

> A standing order records a person's permission. `merge-by-order.sh` merges only what an order in force covers, at the commit it checked. The guard refuses a direct merge that it recognizes, to catch a mistake. Neither one stops a seat that sets out to go around them: seats hold a credential that can merge. In log mode the guard only records.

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
| `conditions` | what must hold, from `review-at-head` (see [The review condition](#the-review-condition)) and `green-checks` (there are checks, and each passed or was skipped); `[]` for none |
| `ends` | when it stops, in UTC: `2027-01-01T18:00:00Z` |

Every field is required. An order with one missing or not understood is ignored, and says so.

## The review condition

`review-at-head` reads the reviews of the pull request's current head by an `OWNER`, `MEMBER` or
`COLLABORATOR` of its repository; anyone else's are ignored. The latest of those that holds `✅`, `❌`
or `❓` must give its verdict as this line, on its own:

```text
**Verdict: ✅ ready to merge**
```

A verdict quoted, negated or followed by more words on its line does not count.

Seats share one GitHub account, so the condition cannot tell a reviewer's `✅` from the author's: a
seat that wrote the pull request can post that line itself. It shows that the line was posted at this
head, not who reviewed it.

## Proposing one

A seat proposes an order in a pull request, from the person's own message: quote their words, and
copy no permission they did not give. **It is in force only once a person merges it.** An order given
in chat is not in force until then. Withdrawing one is another merge that removes it.

## Who reads it

- `<skills>/work-graph/scripts/orders.sh` reads the file from `origin/main`, after fetching it, never
  from a working tree or a local branch. No file gives no orders. A file that can't be fetched or read,
  or an order past its end time, gives no permission. Replace refs (`git replace`) are ignored.
- The desk's and the releaser's wakes show the orders in force.
- `merge-by-order.sh` (below) makes the merges an order covers.

## Merging under an order

```bash
bash <skills>/work-graph/scripts/merge-by-order.sh https://github.com/<owner>/<repo>/pull/<number>
```

Run it from the Wheelhouse, or give `--dir <wheelhouse>`. `--dry-run` does every check and merges
nothing. It takes the one URL and nothing else to pass on to `gh`. It:

1. refuses the Wheelhouse's own repository, where orders are put in force, and a pull request that is a
   draft or not open;
2. reads the orders through `orders.sh`, and takes one that lists `merge`, the repository, and whose
   conditions hold at the head commit;
3. takes the merge method from the pull request's merge label (`merge_labels` in `wheelhouse.json`), and
   refuses with none or more than one;
4. runs `gh pr merge <URL>` with that method and `--match-head-commit <the commit it checked>`, so a
   push after the check makes the merge fail. It never passes `--admin` or `--auto`. On a branch that
   requires a merge queue, `gh` queues the pull request, or turns on auto-merge, instead of merging;
5. prints the order it used, and records the order, pull request, commit and seat in
   `.wheelhouse/merge-by-order.log`. If it cannot write the log, it does not merge.

The guard covers no merge: it refuses a `gh pr merge` or `merge_pull_request` that it sees, whatever an
order says, and does not read inside this script. Nothing carries out a `tag` or `publish` order yet:
orders may list them and the wakes show them, and the guard objects to a tag push or a publish that it
recognizes, whatever an order says.

## What an order depends on

An order is a record that the script obeys. It is not a lock. A seat that sets out to go around it can,
for example by:

- calling `gh` or GitHub's API in a way the guard does not recognize, such as from inside a script or
  `gh api`;
- changing what the reader trusts: the checkout's git configuration (where `origin` leads) or objects,
  or `--dir` pointing at another repository;
- putting an order on `main` without a person: by a push or a `gh api` write where `main` does not
  require a pull request, or by merging its own pull request there.

In `log` mode the guard records what it objects to and the command runs.
