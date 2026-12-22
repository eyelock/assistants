---
name: testflight-release
description: Ship an iOS app to TestFlight from CI - first-release setup (app record, distribution certificate, App Store Connect API key, secrets, becoming a tester), pipeline shape, version and build numbers, why a merge did not produce a build, and helper scripts for What to Test, external testers and revoking development certificates. Use when setting up or debugging a release pipeline, or when a merge did not produce the build you expected.
---

# Releasing to TestFlight

Read `reference/first-release.md` for the step-by-step setup and `reference/release-pipeline.md` for why the pipeline is shaped as it is, the credentials, and a table of "I merged and no build appeared".

## Rules

1. Run the release on a push to the main branch, not on a tag (a tag pushed with `GITHUB_TOKEN` triggers nothing).
2. Stop at TestFlight. Submitting for review is a one-way door and stays a human decision.
3. Account values (team id, key id, issuer id, tester emails) live in a gitignored local config or CI variables, never in committed files. Refer to people by role. A team id is not a credential, but it stays out of the repo.
4. A release that fails on Apple's side: use `appstore-processing-errors`.
5. **Build with the newest SDK, on the runner that has it.** A TestFlight copy built with an older SDK than the device ran in compatibility mode on a new foldable iPhone: one iPhone-shaped window, none of the app's open, closed, wide or vertical layouts, while a local build with the newer SDK showed them all. The fix was to run the release job on the hosted `xcode-27` runner (Xcode 27.1) instead of `macos-26`. Apple's upload warning ("built with the iOS 26.5 SDK") was the early sign. Check the SDK in the release log, and add the label to `.github/actionlint.yaml`, because actionlint does not know it.
6. **The pull request title decides what a release does.** A change that touches only `.github/` must be `ci:`, which adds no release, so run the Release workflow by hand with a typed version. A version that is already tagged is refused, so use the next patch number.
7. **A merge also starts a Release run that builds nothing** (it only works out the next version). The dispatched run is the one that builds.
8. **Look at a sibling app that already ships the same thing before diagnosing.** The Duo problem was solved the whole time in another app's release workflow (`xcode-27`), and its `.github/actionlint.yaml` held the lint fix too. Diff the pipelines first.
9. **Testers.** An internal tester must be added to an Internal Testing group that has the build; the account owner is not one automatically. Do not log issues for fixes unless asked.
10. Versions can start at `0.x` by design; build numbers must increase and are injected by CI.

## Scripts (`scripts/`)

`asc.py` (App Store Connect API helper), `set-whats-to-test.py`, `submit-external.py`, `revoke-dev-certificates.py`. They need `PyJWT` and an API key; the key's private part is downloadable once.
