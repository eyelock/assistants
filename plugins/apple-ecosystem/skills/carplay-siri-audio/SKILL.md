---
name: carplay-siri-audio
description: Make an audio app work by voice and in CarPlay - SiriKit play requests (INPlayMediaIntent), the Intents extension, where media categories and intents are declared, example-phrase rules, and what happens at each step when Siri or CarPlay starts the app. Use when Siri says it cannot do something with the app, when voice works on a development install but not from TestFlight, or when planning a CarPlay audio app.
---

# CarPlay and Siri for an audio app

Voice and CarPlay are two paths into the same app: Siri starts a small **Intents extension**, which hands the request to the app, which plays and publishes Now Playing info. Most failures are a declaration in the wrong place, or one that a development install tolerates and the store refuses.

## Rules

1. Declare intents and `INSupportedMediaCategories` in the **extension's** `NSExtensionAttributes`, not the app's Info.plist (the app's copy fails processing with 90775).
2. **Every declared intent needs example phrases in each language (90626)**, supplied in an `AppIntentVocabulary.plist`. Declare only intents you implement, and check the app for the handler before calling one a stub. Drop an intent only if it is not real.
3. The extension resolves and returns `.handleInApp`; it cannot play audio. Keep parsing rules in a tested shared package.
4. Read the **built** plists from the exported `.ipa`. A development install proves behaviour, never acceptance.
5. Retest voice in the car after any declaration change, and say in advance what each result would mean.
6. CarPlay itself needs Apple's entitlement approval before any CarPlay scene or entitlement is added.

## Read

| Need | File |
| --- | --- |
| Where declarations go, 90775, 90626, testing voice | `reference/sirikit-and-carplay-voice.md` |
| What happens at each step; which step to blame | `reference/siri-and-carplay-runtime.md` |

Related skills: `appstore-processing-errors` (an upload refused after Siri changes), `testflight-release`, `icloud-key-value-sync`.
