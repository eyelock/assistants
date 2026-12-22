# Release pipeline shape (general)

Distilled from a working TestFlight pipeline. Adapt names to the project.

## Why it is shaped this way

- **Run the release on a push to the main branch, not on a tag.** A tag pushed with `GITHUB_TOKEN` does not trigger another workflow, so a tag-triggered build silently never runs. Push the tag at the end, as a record of what shipped.
- **A cheap Linux job decides before a macOS job starts.** macOS minutes cost far more; most merges are docs or chores and need no build.
- **Tag only after the upload succeeds**, or the next version is computed from a release that does not exist.
- **Stop at TestFlight.** A bad TestFlight build costs nothing and is replaced by the next. Submitting for review is a one-way door and stays a human decision, as do "What to Test" and "What's New".
- **Gate the macOS half behind a repository variable** (not a secret: the `secrets` context is unavailable in a job-level `if`), so the workflow can merge before credentials exist.
- Version from Conventional Commit PR titles when the repo squash-merges, so the title is the commit.

## Credentials

| Secret | What it is |
| --- | --- |
| Distribution certificate, `base64` of the `.p12`, plus its password | Export *with its private key*; a `.p12` without one is a common mistake |
| App Store Connect key id | The key's ten-character id |
| Issuer id | The team's issuer UUID |
| Private key (`AuthKey_*.p8`) | Downloadable **once** |

Use a **Team** key, not an Individual one. Provisioning profiles are not secrets: `xcodebuild -allowProvisioningUpdates` with the same API key fetches them. Import the certificate into a keychain that dies with the runner.

## When a merge did not produce the build you expected

| You see | Why |
| --- | --- |
| No release job | Only quiet change types merged (docs, chore, ci, test, style, refactor) |
| macOS job skipped | The gate variable is not `true` |
| Version did not bump as expected | The PR *title* decided it, not the branch commits |
| Upload rejected for a missing API declaration (ITMS-91053) | Add a privacy manifest (`PrivacyInfo.xcprivacy`) declaring required-reason APIs |

First-time setup, step by step: `first-release.md`. Helper scripts in `../scripts/` (App Store Connect API helper, revoking development certificates, setting What to Test, offering a build to external testers) need `PyJWT` and an API key.
