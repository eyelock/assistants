---
name: generate-icons
description: Draw an iOS app icon and in-app image assets in code rather than generating or hand-editing them, so every size is exact and a change is one line. Covers Apple's app icon rules (square, opaque, full bleed, no text, no border), when transparency is required versus forbidden, and judging a mark at the size it is really seen. Use when an app has no icon, when an icon looks wrong at small sizes, when an image generator has produced something unusable, or when pass/document assets need generating.
license: Same terms as the repository
compatibility: Requires macOS with Swift (Xcode command line tools). Uses CoreGraphics and ImageIO; no external dependencies.
metadata:
  author: eyelock
  version: "1.0"
allowed-tools: Bash(swift:*) Bash(sips:*) Bash(make:*) Read Write Edit
---

# Drawing icons in code

An image generator gives you a picture. An icon is a set of constraints, and
most of them are about what must *not* be in it.

## Why code, not a generator

- **The geometry is exact** and every size is redrawn, not resampled — so it
  stays sharp at 29px and 1024px alike.
- **A change is one line**, and the result is reproducible rather than a lucky
  re-roll.
- **The rules can be enforced** in the drawing itself, rather than hoped for.

A generated image typically fails the rules outright: wrong aspect ratio, text
baked in, its own rounded border, and — if it was produced as a JPEG — a
checkerboard painted in as literal grey squares where transparency was meant.

## The rules

### App icon

- **Square**, and **full bleed** — art to the edges.
- **Opaque, no alpha channel.** A transparent app icon is rejected. This is the
  opposite of most asset requirements and catches people out.
- **No text.** At the ~120px an icon is really seen at, words are a smudge, and
  the app's name is already printed underneath.
- **No rounded-rect border of its own.** The system applies its own mask, so a
  drawn one produces a rounded square inside a rounded square.

### Other assets

Assets drawn *onto* a coloured surface — a pass logo, a document watermark —
are the reverse case: they **need** an alpha channel, with the detail punched
through to transparency so the background shows.

Know which you are drawing. Getting it backwards produces either a rejected
icon or a logo with a white box around it.

## Method

1. **Draw the mark proportionally** to its bounding box, so one routine serves
   a 1024px icon and a 29px asset.
2. **Render a contact sheet** for judging: each candidate large, *and again at
   the size it will really be seen*, both under the platform's own corner mask
   (iOS rounds at about 22.4% of the width).
3. **Choose against the small version.** A mark that only works at 1024 does
   not work. Fine outlines and implied detail disappear first — a flap drawn as
   a thin line merges into the body and the icon degrades into a rounded
   rectangle with a symbol on it.
4. **Generate the whole set** from one drawing: the 1024 icon plus a
   `Contents.json`, and every other asset at each scale.
5. **Verify what was produced**, not what was intended:

```sh
sips -g pixelWidth -g pixelHeight -g hasAlpha icon.png
```

Expect `hasAlpha: no` for an app icon and `yes` for anything composited onto a
background.

6. **Confirm it reached the build.** An asset catalogue that isn't in the
   target compiles to nothing and the icon silently stays blank:

```sh
ls <built app>/*.png <built app>/Assets.car
```

## Choosing the mark

Prefer something specific to what the app *does* over a generic object. A
wallet reads as a finance app; a ticket stub reads as a ticket. And a shape
with real silhouette — notches, a tear line — survives the shrink better than
detail drawn inside a plain rectangle.

Colour is what stops a mark looking forgettable, and it is also the cheapest
thing to change later — one constant, re-run, look again.
