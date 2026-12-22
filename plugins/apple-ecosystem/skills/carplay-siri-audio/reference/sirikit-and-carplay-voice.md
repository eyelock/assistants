# SiriKit and CarPlay voice

CarPlay reaches an audio app by voice through Siri's media intents: "play ..." arrives as `INPlayMediaIntent`.

## Shape that worked (play by voice)

- An **Intents extension** (`NSExtensionPointIdentifier: com.apple.intents-service`) with a principal class conforming to `INPlayMediaIntentHandling`.
- `resolveMediaItems` turns what Siri understood (a title, "the latest", nothing) into a media item. Keep the real lookup in the app: pass the request through the item's identifier.
- `handle` returns `.handleInApp`, so the app starts in the background and plays. The extension cannot play audio itself.
- Keep the parsing rule in a shared package so it is unit tested; the extension holds only wiring.

## Where the declarations go

In the **extension's** Info.plist, under `NSExtension > NSExtensionAttributes`:

```yaml
IntentsSupported:
  - INPlayMediaIntent
INSupportedMediaCategories:
  - INMediaCategoryMusic
```

Putting `INSupportedMediaCategories` in the **app's** Info.plist builds and runs fine on a development install, then fails processing with 90775. Moving it into the extension got past that error (confirmed: processing then reached the next check).

Apple's reference pages name the keys but not which target owns them. Do not trust a guess; check the exported `.ipa`.

## Every declared intent needs example phrases (90626)

Declaring `INUpdateMediaAffinityIntent` ("favourite this", "like this") in `IntentsSupported` made processing fail: *no example phrase in `en`*. `INPlayMediaIntent` was not flagged; the second intent was.

**First check the intent is real.** In the source project it was first called a stub and nearly deleted. It was not: the extension returned "handle in the app" and the app's delegate favourited the playing item. Grep for the handler in the app before deciding to drop anything.

**Fix: an `AppIntentVocabulary.plist` with an `IntentPhrases` array.** From Apple's "Intent Phrases" page (read in a browser; the page is a JavaScript shell that automated fetchers cannot read):

- `IntentPhrases` is an array of dictionaries.
- Each has `IntentName` (required: the intent class name) and `IntentExamples` (required: an array of strings, phrases a person might actually say).
- Xcode treats a plist named `AppIntentVocabulary.plist` as a vocabulary file.

```xml
<key>IntentPhrases</key>
<array>
  <dict>
    <key>IntentName</key><string>INUpdateMediaAffinityIntent</string>
    <key>IntentExamples</key>
    <array>
      <string>I like this mix</string>
      <string>Favourite this mixtape</string>
    </array>
  </dict>
</array>
```

Use the words people say: both "mix" and "mixtape" if the app uses either. One thread also reports a phrase being refused for containing a particular word, so keep phrases plain.

**Where the file goes is not stated on the page. Confirmed working:** `en.lproj/AppIntentVocabulary.plist` in the **app** target (not the extension). A build with it processed and reached "ready for internal testing" with both intents still declared.

If phrases ever fail: drop the intent from `IntentsSupported` (and its handler) and ship; add it back later.

## Testing voice

- Development installs run extensions without store checks, so voice can work in the car while the store build is refused.
- After moving any declaration, **retest voice in the car**: "play the latest mixtape on <app>". Where a key lives can change how Siri routes the request.
- A person holds the phone. Say in advance what each result would mean before asking them to try.
- Wireless CarPlay and wired CarPlay are different test conditions; try both when the audience has both.

## Entitlements to confirm on the built app

CarPlay audio and Siri capabilities must appear in the built product's entitlements. CarPlay itself needs Apple's approval first; do not add a CarPlay scene or entitlement before it is granted.
