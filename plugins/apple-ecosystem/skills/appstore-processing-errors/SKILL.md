---
name: appstore-processing-errors
description: Diagnose a build that App Store Connect or TestFlight refuses - altool validate or upload failures, errors that arrive by email after a green upload (such as 90775 and 90626), 500 or 502 from Apple, and a build that works on a development install but not from the store. Use when an upload, processing step or TestFlight build fails, before changing anything.
---

# A build Apple refuses

**A development install does not run Apple's store checks.** An app can play, sign and talk to Siri on a cable-installed phone and still be refused at upload or processing. Each CI attempt costs a pull request, a merge and about ten minutes, so work from the exported `.ipa`, not the source.

## Rules

1. **Verify what was built, not what you wrote.** Entitlements, capabilities, device families and Info.plist keys fail silently. Unzip the exported `.ipa` and read the real plists and entitlements of the app and every extension.
2. **Validation happens in two places.** `altool --validate-app` and the upload check structure. Apple's *processing* runs after the upload is accepted and reports by email and in App Store Connect. A green upload is not a green build.
3. **Test without a CI round trip**, using Apple's Transporter app (Mac App Store) on a locally exported `.ipa`. See `reference/testflight-and-validation.md`.
4. **One change per attempt, and read Apple's message literally.** Each refusal names the exact key or intent. Guessing a different key from memory wasted two CI runs.
5. **Do not declare what you do not implement, and check before you say it is unimplemented.** Every declared capability or intent can bring its own requirements (error 90626). Look for the handler in the app before calling something a stub: one was wrongly called dead code and nearly deleted.
6. **Errors arrive one at a time.** Processing reports the first failing check, so a fix often reveals the next error (90775, then 90626). That is progress, not regression.
7. **Apple's documentation pages are JavaScript shells.** Automated fetchers get only a title. Ask the person to open the page in a browser and paste the text; it is faster than guessing a format.

## Procedure

1. Read the exact error: code, key, intent, language. If it came by email after a green upload, it is a *processing* error.
2. Rule out Apple: HTTP 500/502 with signing, archive and export green is an outage. Check Apple's system status page and retry once.
3. Export locally and read what shipped (rule 1).
4. Make one change, then deliver the local `.ipa` with Transporter and wait 5 to 10 minutes for the verdict. The button can really upload, so use a throwaway version, and a **new version or build number for every attempt**: Apple refuses a build number it has already seen, even from a failed upload.
5. Record the result in the table below.
6. Retest on a device if the change touched anything the system routes by plist (Siri, extensions, URL types).

## When the store build behaves differently from the local one

If it processes but looks or acts differently on a device, compare the SDK each was built with before suspecting the code: read `DTSDKName` in the built Info.plist. See `testflight-release` for the foldable-layout case.

## Known errors

| Code | Meaning | Fix |
| --- | --- | --- |
| 90775 | `SupportedMediaCategories` in the app plist without `INPlayMediaIntent` | Move `INSupportedMediaCategories` into the Siri extension's `NSExtensionAttributes` (confirmed) |
| 90626 | No example phrase for an intent in `en` | Add an `AppIntentVocabulary.plist` with `IntentPhrases` (`IntentName` plus `IntentExamples`) for each declared intent; placed in the app target under `en.lproj` (confirmed). Drop the intent only if it is not implemented |

More detail, Transporter notes and version-number rules: `reference/testflight-and-validation.md`. Siri and CarPlay declarations: the `carplay-siri-audio` skill. Release pipeline: `testflight-release`.
