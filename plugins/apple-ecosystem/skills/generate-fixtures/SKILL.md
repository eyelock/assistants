---
name: generate-fixtures
description: Build synthetic test fixtures that reproduce the awkward parts of a real document without carrying anyone's personal data — generated rather than captured, so they can be committed, regenerated and reasoned about. Use when a test needs a realistic PDF, image or scanned document, when a real file is being considered as a fixture, or when a repository must never contain real names, addresses, live barcodes or account references.
license: Same terms as the repository
compatibility: Requires macOS with Swift (Xcode command line tools). Uses AppKit, CoreGraphics and PDFKit.
metadata:
  author: eyelock
  version: "1.0"
allowed-tools: Bash(swift:*) Bash(git:*) Read Write Edit
---

# Synthetic fixtures instead of real documents

The tempting move, when a bug turns up in a real file, is to commit that file
as the test fixture. Don't. A real booking, invoice or statement carries
somebody's name, their address, and often a live code that still works. Once
committed it is in the history for good.

Generate a fixture that has the same *shape* instead.

## What a good fixture reproduces

Not the document — the properties that broke something:

- The same identifier appearing in a **page header** as well as under its own
  heading, so label detection can pick the wrong one
- **Two different codes** on one document, so "which one is this?" is real
- A **transaction date** to be told apart from the event or due date
- A value visible only **truncated**, so nothing is tempted to complete it
- A **customer block** — a name and address under its own heading — so tests
  can prove it never leaks into the wrong field
- A **second page**, so anything assuming one page is caught

Write a comment above each of these saying which bug it represents. A fixture
whose oddities look arbitrary gets "tidied up" by the next person.

## What it must never contain

- Real names, addresses, postcodes, phone numbers or email addresses
- Live barcodes, booking references, order numbers or account numbers
- Anything lifted verbatim from a real document

Use the RFC 2606 reserved domains (`example.com`, `example.test`), invented
streets, and obviously-fake identifiers with `TEST` in them. A reader should be
able to tell at a glance that nothing is real.

Real files are for **local diagnosis only** — through a throwaway probe gated
behind an environment variable, deleted before committing. Scan the diff and
the history before pushing.

## Method

Draw the document in code, the same way a real one would be laid out:

1. A PDF context at real page size, with a **genuine text layer** — so text
   extraction is exercised rather than OCR alone.
2. Real barcode images, generated from the fake identifiers.
3. Columns placed at actual coordinates, because flattened columns are exactly
   what breaks naive parsing.
4. A rendered **screenshot variant** of the same document — pages stacked with
   app chrome around them — so the OCR path has a fixture too.

Run:

```sh
swift scripts/generate-fixtures.swift <output dir>
```

Commit the generated files. They are inputs to tests and must not change
underneath them — regenerate deliberately, and expect test expectations to
need revisiting when you do.

## Fixtures are also the honest source for screenshots

The same fixture that makes tests safe makes **screenshots** safe: drive the
app with it and there is nothing to redact. See the `screenshots`
skill.

Check the fixture produces a *good* result before using it that way. A fixture
built only to break things makes an unflattering demo.

## Checks

```sh
# Nothing real anywhere in the tree or the history
git grep -inE "<real surname>|<real postcode>|<live code>" $(git rev-list --all)
# What binary files have ever been committed
git log --all --name-only --pretty=format: | sort -u | grep -iE '\.(pdf|jpe?g|png)$'
```

Check any image fixture you did not generate yourself: EXIF can carry GPS and a
device identifier, and a QR in a photo may still be a working code.
