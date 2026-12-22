---
name: screenshots
description: Capture and publish app screenshots — deciding which screens to shoot and in what order, driving the app from synthetic fixture data, then cropping the status bar, applying per-image crops, and renaming to stable published names. Covers why the capture run doubles as an end-to-end test, why an unnamed capture is never published, and which screens can never be published whole. Use when preparing screenshots for a README or documentation, when a screen has changed and its picture has not, and whenever a screenshot might carry personal data such as contacts, real names and faces, a live barcode, an address, or an inbox showing through a sheet.
license: Same terms as the repository
compatibility: Requires macOS with Swift (Xcode command line tools). Self-contained — the bundled script has no dependencies beyond the system frameworks.
metadata:
  author: eyelock
  version: "2.0"
allowed-tools: Bash(make:*) Bash(swift:*) Bash(ls:*) Bash(git:*) Read Write Edit
---

# Process raw screenshots for publishing

Raw device screenshots are not publishable. They carry more than the app: the
status bar has the time, carrier, battery and Focus icon; a sheet lets whatever
is behind it show through; the share sheet offers a row of real contacts with
their photographs. A screenshot committed to a public repository is in the
history for good.

## The governing rule

**Make the screenshot safe when you take it, not afterwards.**

Shoot from synthetic fixture data so there is nothing to redact. Redaction is
the fallback, and a poor one: a black box over a barcode makes a pass look
broken rather than redacted, because the code is the point of the picture.

Second rule: **crop, don't cover.** A box over a face is still a face in the
file underneath if the box is a pixel out. Cropping deletes the pixels.

## Work out the shot list first

**Start from the documentation, not the app.** List every document that
describes a screen, and every screen it describes. That list is the shot list.
Anything on it without a picture is a gap, and anything captured that no
document wants is a picture looking for a home.

Doing this the other way round — capturing the obvious journey and writing
around what you happened to get — produced a set covering share, review and
Wallet, and nine documents out of thirteen with no image at all. The reference
page titled *Screens and controls* had none, which is the clearest possible
sign the list was never written down.

The gap is invisible while you work, because the journey you capture is the
journey you already know. Checking is one line:

```sh
# Documents with no picture in them
for f in $(find docs -name '*.md'); do
    grep -q 'img src' "$f" || echo "$f"
done
```

### A count mismatch stops the run

Because position is the mapping, one missing or extra capture would rename
every image after it — publishing the wrong picture under a name the
documentation already links to, with a crop meant for a different screen.

So the tool refuses to publish anything unless the number of captures matches
the number of shots, and prints both lists so the gap is obvious. That is the
whole safety property: the shot list is what you maintain, and it is checked.

### The set is the deliverable, not each picture

**Capture the whole list in one sitting, on the build about to ship, in the
order a user meets the screens.**

Partly because a set captured over weeks stops agreeing with itself: a renamed
field or a changed toolbar shows in three images and not the other five, and
the reader notices before you do.

Mostly because **the capture run is the end-to-end test.** Walking the whole
journey in order, on a real device, on the shipping build, exercises every
step in sequence — which no unit test in this project reaches, and CI cannot
do at all since it can neither sign nor install nor open a share sheet.

That makes a stale screenshot a signal rather than a chore. Something changed
shape, and the flow deserves walking again.

A worked example: converting a Share Extension to an Action extension moved
the app out of the share sheet's app row and into the actions list. The
published image still showed the old position, contradicting the caption
directly beneath it. The fix was not to swap one PNG.

### Screens that are easy to forget

The journey screens get captured because you walk through them. These do not,
and each is the subject of a whole page somewhere:

| Easily missed | Why it needs setting up |
| --- | --- |
| The app's own list, **populated** | Needs passes already made |
| The same list, **empty** | Needs a fresh install, so shoot it first or last |
| Settings | Never on the journey |
| Diagnostics **with a trail in it** | Needs the setting on *and* a share performed first |
| An error state | Needs provoking — aeroplane mode, a bad input |
| The empty or failure path | Needs deliberately giving the app something it cannot read |
| Manual entry | Reached from a button nobody presses by accident |

## Steps

### 1. Decide what can be shot at all

Some screens cannot be made safe and should simply not be captured, or should
be cropped to the one useful band:

| Capture | Never publish whole |
| --- | --- |
| The app's own screens | The **share sheet** — its top row is real contacts |
| The finished artefact | The **source document** if it's a real one |
| A file open in Files | The system app's own list (other real items) |
| A map with a public place | Anything with a live app behind a sheet |

### 2. Shoot from fixture data

Find the project's synthetic fixture — test fixtures, seed data, a demo
account — and drive the flow with that rather than real data. Most projects
already have one for their tests.

Check the fixture produces a *good* result before asking anyone to spend time
capturing. A flattering screenshot needs the feature to have actually worked on
that input.

### 3. Collect the raw captures

Put them in a directory that is **gitignored**, so originals can never be
committed by accident — `docs/screenshots-raw/` is a reasonable choice. Add it
to `.gitignore` first, then confirm rather than assume:

```sh
git check-ignore -v docs/screenshots-raw/anything.png
```

### 4. Look at every single one

Read each image before configuring anything. This is where a problem is caught
— in a real run, the very first batch contained a share sheet with three named
contacts and their photographs.

Build a mapping of file → screen → safe/unsafe as you go.

### 5. Configure

Three files in the config directory, all optional. Each line is
`<filename> <values…>`; `#` comments and blank lines are ignored:

**Key the config on the published name, not the device filename.** The
published name is the durable thing: `02-share-sheet` is the share sheet
forever, while the capture behind it is `IMG_1711` today and something else
after the next retake.

A mapping keyed on filenames has to be rewritten *in full* on every capture
run, which is pure churn, and it silently invalidates every crop at the same
moment — precisely when you least want to be re-deciding what is safe to
publish.

So the config is committed, because keyed this way it describes the
documentation rather than one person's camera roll and is identical in a
clone. Only the captures themselves stay out of the repository.

Keep the *reasons* in this document, not in comments inside the config. A
comment explaining why the share sheet is cropped is a second copy of this
page, and the two will disagree.

- **`shots.txt`** — the published names, one per line, **in capture order**.
  This is the shot list. Captures come off a device numbered in the order they
  were taken, so position is the mapping and no filenames appear anywhere.
- **`crops.txt`** — `<published-name> <x> <y> <width> <height>` as fractions of
  the original, measured from the **top-left**. A crop replaces the default
  status-bar trim entirely. Use it to keep one band of an otherwise unsafe
  screenshot.
- **`redactions.txt`** — same format, also keyed by published name, fills the
  region with a solid block.
  Prefer not needing it.

### 6. Run it

```sh
swift scripts/clean-screenshots.swift <input dir> <output dir> [config dir]
```

For example, from a repository root with this skill installed:

```sh
swift .agents/skills/screenshots/scripts/clean-screenshots.swift \
    docs/screenshots-raw docs/screenshots docs
```

The config directory defaults to the current directory. Worth wiring into
whatever task runner the project uses, so it is one command rather than a
remembered incantation.

Outputs are PNG, not JPEG: these get looked at closely, and re-encoding a JPEG
softens text that is already small.

### 7. Verify by eye — always

**Read every output image before committing.** Not the log line; the image.

Cropping is geometry and geometry goes wrong quietly. In a real run the first
crop landed on the wrong band of the picture because `CGImage.cropping`
measures from the **top-left** while `CGContext` draws from the
**bottom-left**, and the axis was flipped for both. It produced a plausible
image of the wrong region. Only looking caught it.

Confirm for each output:

- the intended region, not a plausible-looking wrong one
- no status bar, no home indicator
- no names, faces, addresses, real codes, or app content behind a sheet

### 8. Wire them in and commit

Reference from the README with relative paths and real alt text describing
what each screenshot shows. Commit the output directory and the config files;
the raw directory stays ignored.

## Checks before committing

```sh
# What is actually being committed
git diff --cached --name-only
# Raw originals still ignored
git check-ignore -v <raw dir>/anything.png
```

Then delete the raw captures from wherever they were collected if they contain
anything real. A live barcode or a personal address sitting in a Desktop folder
is one careless copy away from the repository.

## Retaking

Re-running is safe and idempotent: drop the new raw captures in and run it
again. **Nothing needs editing** — the config names screens, not files, so it
is already correct for the new captures. The published names, and everything
linking to them, do not change.

Only `shots.txt` changes, and only when the app gains or loses a screen.

**Retake the whole set at a milestone, not one screenshot at a time.**

Partly because a set captured across weeks stops agreeing with itself — a
changed toolbar or a renamed field shows in three images and not the other
five, and the reader notices before you do.

Mostly because capturing them *is* the end-to-end test. The order they are
taken in is the journey: share, choose, review, locate, add, look at the pass.
Doing it in one sitting on a real device exercises every step in sequence, on
the build that is about to ship, which no unit test in this project reaches.

So a stale screenshot is a signal rather than a chore. Something in the flow
changed and the whole flow deserves walking again.

A worked example: converting the Share Extension to an Action extension moved
the app out of the share sheet's app row and into the actions list. The
published image still showed the old position — contradicting the caption
directly beneath it — and the fix was not to swap one PNG but to notice the
journey had changed shape.
