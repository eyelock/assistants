# iCloud key-value sync

Good for small per-user data (favourites, bookmarks, listening position, chosen feed, theme). No CloudKit container is needed.

## Setup

1. In the developer portal, enable **iCloud** on the App ID and save. Choosing "Include CloudKit support" or not made no difference for key-value storage; leave Configure and containers alone (zero containers is fine).
2. Add the entitlement `com.apple.developer.ubiquity-kvstore-identifier` with value `$(TeamIdentifierPrefix)$(CFBundleIdentifier)`.
3. Rebuild and **read the entitlements in the built app**, as with any capability.

## Limits to design around

- About 1 MB total and 1024 keys per app. Store one JSON value under a versioned key (for example `listenerData.v1`) and refuse to write past a safe size (900 KB was used), surfacing a "too large" status rather than failing silently.

## Sync design that held up

- Merge per item, newest change wins, with tombstones for deletions so a delete on one device is not undone by a stale copy.
- Per-install tallies for counters (listen counts), so two devices adding up do not overwrite each other.
- A pure function `reconcile(device, shared) -> (merged, updatesDevice, updatesShared)` in the tested package; the app only calls it.
- Sync on start, on becoming active, on `didChangeExternallyNotification`, and after local changes (throttled, about 20 s).
- Show a status in Settings: unavailable, waiting, synced (when), too large.

## Verify

One device showing "synced just now" proves little. A second device on the same iCloud account is the real test. A tester on a different Apple account will never share data with you; that is correct behaviour, not a bug.
