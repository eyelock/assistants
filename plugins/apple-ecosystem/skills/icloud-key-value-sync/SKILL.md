---
name: icloud-key-value-sync
description: Sync small per-user app data across a user's devices with iCloud key-value storage - portal setting, entitlement, size limits, merge design with tombstones, and how to verify. Use when adding cross-device sync of favourites, bookmarks, positions or settings without CloudKit.
---

# iCloud key-value sync

Read `reference/icloud-key-value-sync.md`. In short: enable iCloud on the App ID (no container needed), add the key-value store entitlement, keep the data under about 900 KB as one versioned JSON value, merge per item newest-wins with tombstones, keep the merge a pure tested function, and verify on a second device on the same iCloud account. A tester on a different Apple account will never share data with you, and that is correct.
