# What happens when: Siri, CarPlay and the phone

A run-time map, so a failure in the car can be placed on the right step. **[seen]** marks behaviour observed in a real project. **[general]** is general platform knowledge to confirm against Apple's documentation.

## "Hey Siri, play X on <app>" (phone or car)

1. Siri parses the request and picks the app and the intent (`INPlayMediaIntent`). It finds the app from the declarations in the **built** Info.plists, which is why a missing or misplaced key means "the app does not support that". [general; a development build with the declarations in the extension plist did answer play requests in the car]
2. Siri starts the **Intents extension** as its own small process. The app is usually **not running** and the phone may be locked. [seen]
3. Siri asks the extension to *resolve* the request: what was meant by "the latest", a title, or nothing. The extension returns media items. It must be quick and must not need the app's UI.
4. Siri asks the extension to *handle* it. Returning `.handleInApp` tells the system to start the **app in the background** and give it the request. The extension cannot play audio. [seen]
5. The app finds the item, configures its audio session, starts playback and publishes Now Playing info.
6. Siri speaks a confirmation. Whether it does depends on the response code.

Failure placement: nothing happens at all → step 1 (declarations in the built product, store-vs-development difference). "Can't do that" → step 1 or 3. Siri confirms but silence → step 5 (app not started, audio session, or lookup failed). Works on a development install but never from TestFlight → declarations the store build lost or rejected.

## What happens when CarPlay connects

1. The phone and car connect (cable, or wireless on cars that support it). **Wireless connects later and less reliably than wired; always test both when the audience has both.** [general]
2. For an audio app with the CarPlay audio entitlement, the system shows the app in the car's list. The app is **not necessarily launched** until the person picks it or a request arrives. [general]
3. Audio apps normally use the standard Now Playing screen. What the car shows comes from the phone's Now Playing info (`MPNowPlayingInfoCenter`) and remote commands (`MPRemoteCommandCenter`: play, pause, next, previous, seek). Titles, artwork and progress come from what the app publishes, not from the car. [general]
4. Custom browsing and tab/list screens need CarPlay templates (`CPTemplateApplicationScene`) and the matching entitlement and plist entries. Note that **a CarPlay scene is declared in the plist**; omit it unless the entitlement is granted. [general]
5. Steering-wheel and head-unit buttons arrive as remote commands. Next and previous must do something sensible even for content with no chapters. [general; one unconfirmed report of the lock-screen title showing the whole-mix title after pressing previous, likely a mix with no chapters]

## When the phone locks, the car disconnects, or a call arrives

- **Locked phone**: audio continues only with the background audio mode and an active session. A locked phone can refuse some operations from an extension (launch commands denied when locked). [seen: launching the app over cable was refused while the phone was locked]
- **Disconnect**: the system pauses or ends the audio route. Decide deliberately whether to resume on reconnect. [general]
- **Interruption** (call, other app): observe the interruption notification, pause, and resume only when told to. [general]
- **Headphones removed or route changes**: pause, as the platform guidelines expect. [general]

## What differs between a development install and the store build

| Behaviour | Development install | Store build |
| --- | --- | --- |
| Declaration checks | Not run | Run at processing |
| Siri extension start | Works if declared in the built plist | Same, after the build passes processing |
| Capabilities | Whatever the provisioning profile allows | Must match the App ID and entitlements exactly |

So "worked in the car" with a development build does not prove the TestFlight build behaves the same. Retest after every declaration change.

## Questions to answer before asking a person to test

- Which step above do we expect to be the one that changed?
- What does each possible result mean ("Siri says unsupported" vs "confirms then silence" vs "works")?
- Phone locked or unlocked, app running or killed, wired or wireless?
