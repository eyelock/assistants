# TestFlight uploads and validation

## The pipeline that worked

CI on a macOS runner: generate the project, import the distribution certificate, place the App Store Connect API key, archive, export an `.ipa`, then `xcrun altool --validate-app` and `--upload-app` with `--apiKey` and `--apiIssuer`. CI secrets are write-only, so the key cannot be reused on a developer machine; use Transporter locally instead.

## What each stage can and cannot catch

| Stage | Catches |
| --- | --- |
| Archive and export | Signing, provisioning, missing entitlements |
| `altool` validate and upload | Structure, bundle identity, some plist rules, auth |
| Apple processing (after upload) | Capability and Siri declarations, plist semantics. Reported by email and in App Store Connect |
| Development install on a phone | None of the above. It proves behaviour only |

## Transporter (Apple's official app)

- Free in the Mac App Store, made by Apple. Sign in with the Apple account on the team.
- Drag in the exported `.ipa`. **The button that checks does not always stay a dry run**: in one session the file ended up delivered (`UPLOAD SUCCEEDED`, state `PROCESSING`). Assume that pressing it can really upload, and use a version and build number you do not mind consuming. Xcode Organizer's *Validate App* is the strictly non-uploading alternative.
- The log lists the app's Apple id, and the version and build it read from the `.ipa`. A locally built `.ipa` that never had CI's version injected reads as `0.0.0` build `0`: a throwaway.
- A local test build needs a version or build number Apple has not seen: `make archive DEVELOPMENT_TEAM=... MARKETING_VERSION=0.0.1 BUILD_NUMBER=1`, then `make export-ipa` with the same values. Transporter's log shows what it read ("Short version string", "Version string"); the end of a good delivery reads `UPLOAD SUCCEEDED with no errors` with state `PROCESSING`, and the real verdict is the later "ready for internal testing" (good) or an email naming the error (bad).
- After delivery, wait about 5 to 10 minutes. The processing verdict arrives by email and in TestFlight.

## Version and build numbers

- First release can be `0.1.0` by design (major zero is initial development); do not "fix" it to 1.0.
- Build numbers must increase per version, and a local test upload needs a **fresh version or build number each time** (a repeat is refused). A locally built `.ipa` defaults to `0.0.0` build `0`; override with the Makefile's version variables (for example `0.0.1` build `1`).
- Build numbers must increase per version. Let CI inject both. A build that read `0` locally is not distributable.

## Outages look like your bug

HTTP 500 or 502 from the upload during an Apple incident fails the same step as a real rejection. Check Apple's system status page and retry once before editing anything. Signing, archive and export succeeding in the same run is the tell.

## Errors seen

| Code | Message (short) | Cause and fix |
| --- | --- | --- |
| 90775 | `SupportedMediaCategories` in the app's Info.plist cannot be present unless `INPlayMediaIntent` is supported | The categories belong to the Siri intents **extension**, not the app. Fixed by moving `INSupportedMediaCategories` into the extension's `NSExtensionAttributes`. Adding `NSUserActivityTypes: [INPlayMediaIntent]` to the app did **not** help |
| 90626 | Invalid Siri Support: no example phrase for an intent in the `en` language | Each declared intent needs example phrases: an `AppIntentVocabulary.plist` with `IntentPhrases`. See `carplay-siri-audio/reference/sirikit-and-carplay-voice.md`. Confirmed: build then reached "ready for internal testing" |

Both appeared only at processing. A development install showed neither.
