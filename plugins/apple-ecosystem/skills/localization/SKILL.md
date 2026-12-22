---
name: localization
description: Keep a Swift/SwiftUI project's String Catalogue correct and complete — where the .xcstrings file must live so every target can resolve its strings, and how to sync it from source, because xcodebuild extracts strings but never writes them back. Use when adding user-facing text, when a project has an app plus extensions, when strings appear untranslated in a shipped build, or when setting up localisation for the first time.
license: Same terms as the repository
compatibility: Requires macOS with Xcode command line tools (xcstringstool, xcodebuild).
metadata:
  author: eyelock
  version: "1.0"
allowed-tools: Bash(xcrun:*) Bash(xcodebuild:*) Bash(make:*) Read Write Edit
---

# String Catalogues that don't quietly fall behind

## There are two catalogues, kept different ways

**`<App>/Shared/Localizable.xcstrings`** (the app target's catalogue) holds everything the app's
interface says. `make strings` refreshes it: `xcodebuild` extracts every
`Text("…")` and `String(localized:)` into `.stringsdata`, and the script
writes those back into the catalogue, because only Xcode.app does that by
itself.

**`<Package>/Sources/<Package>/Localizable.xcstrings`** (a Swift package's own catalogue) holds the
strings the package itself produces — in the project this came from, the labels printed on a generated document.

It exists separately because a package cannot reach the app's catalogue, and
that output is built in the package. Before it, those labels were string literals
and the output stayed in English however well the rest of the app was translated.

**It is written by hand.** Every entry is `"extractionState": "manual"`, and
`make strings` does not touch it — the extraction step runs against the Xcode
project, which knows nothing about a package's own strings. Add a label and
you add the entry.

Each lookup passes `defaultValue:` as well as a key. That is not belt and
braces: `swift test` builds the package through SwiftPM rather than Xcode, and
without a compiled catalogue the lookup would otherwise put a key like
`pass.label.venue` on somebody's ticket. SwiftPM does compile it — the built
bundle carries `en.lproj/Localizable.strings` — but the fallback is what makes
that an optimisation rather than a dependency.

A pass carries the language it was built in, which is the language of the
person who built it. Wallet passes can be localised internally with `.lproj`
folders inside the bundle; this does not do that, and would need to if a pass
were ever handed to somebody who reads another language.

Localisation fails silently. Nothing errors, nothing warns — the first sign is
a shipped build in someone else's language with English scattered through it.
Both failures below were live in a real project before anyone noticed.

## Two things that go wrong

### 1. The catalogue is in the wrong target

**A `.xcstrings` is compiled per target.** Put it in a directory only the app
compiles, and every string shown by an **extension** has nowhere to resolve
from — extensions are separate bundles with their own `.lproj`.

This matters most when the extension is where the UI actually lives, which is
common for share and action extensions.

Put the catalogue in the **shared source directory that every target compiles**,
and verify it reaches all of them:

```sh
find <built app> -name "Localizable.strings"
```

Expect one inside the app *and* one inside each `.appex`. Anything missing is
a target whose strings will not localise.

### 2. The catalogue silently falls behind the source

**`xcodebuild` extracts strings into `.stringsdata` but never writes them back
into the `.xcstrings`.** Only Xcode.app does that on its own. Build from the
command line, or from CI, and the catalogue stops growing while the UI keeps
adding text.

Sync it explicitly:

```sh
xcodebuild … build                               # produces .stringsdata
find "$DERIVED_DATA" -name '*.stringsdata' -print0 \
  | xargs -0 xcrun xcstringstool sync <path>/Localizable.xcstrings --stringsdata
```

Check the count moved:

```sh
xcrun xcstringstool print <path>/Localizable.xcstrings | wc -l
```

One real project sat at 27 entries while the UI had grown past 100.

## Writing localisable text

In SwiftUI, a **string literal is already a `LocalizedStringKey`** — `Text("Add
to Wallet")` needs nothing else, and lands in the catalogue automatically.

Two things break that:

- **String interpolation of a variable** creates a new key per value. Use
  format arguments instead.
- **Splitting a long literal** across lines with `+` changes the key. If a
  linter objects to the line length, raise the linter's limit rather than
  breaking the string — the prose is the key.

For a helper that takes text, type the parameter as `LocalizedStringKey`, not
`String`, or the literal is resolved before it can be looked up.

## Setting it up

1. Create `Localizable.xcstrings` in the **shared** source directory.
2. Set `SWIFT_EMIT_LOC_STRINGS: YES` on **every** target.
3. Add a sync command to the project's task runner so it is one step, not a
   remembered incantation.
4. Run it after any change that adds user-facing text, and commit the
   catalogue alongside the code.

## Checks

```sh
# Both bundles carry the strings
find <built app> -name "Localizable.strings"
# The catalogue matches the source
xcrun xcstringstool print <catalogue> | wc -l
```

Entries marked `stale` are keys no longer in the source — expected after
rewording, and worth removing rather than leaving to rot.
