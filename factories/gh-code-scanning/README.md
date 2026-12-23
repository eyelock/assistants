# gh-code-scanning

A [ynf](https://github.com/eyelock/ynf) factory that fixes GitHub code scanning alerts, then improves
the skills so agents stop writing the same mistakes. **Both lanes are switched off.**

| Lane | A ticket is | Harness | Opens |
|---|---|---|---|
| `fix` | one kind of problem in one repository, labelled `ynf:code-scanning` | that repository's own | a draft fix |
| `learn` | a period, labelled `ynf:learn`: "Learn from the fixes merged between 2026-12-16 and 2026-12-23, top 10" | this folder's | a draft change to the skills in this repository |

`learn` records what it taught, and what it left out, in
[`lessons/gh-code-scanning.yaml`](../../lessons/gh-code-scanning.yaml). It may change only skills, that record and changesets.
A repository gets a better skill when its harness moves to the new version.

## Before switching it on

1. The `fix` lane's repository needs a harness at its root with a `code-scanning-fix` focus and a `security` profile.
2. Create the labels `ynf:code-scanning` and `ynf:learn`.
3. Give ynf `GH_READ_TOKEN`, a token that can only read, for `learn`.
4. Set `enabled: true` in a pull request. ynf reads the default branch.
