---
"@eyelock-assistants/wheelhouse": minor
---

The patrol reports a pin bump due. `patrol.sh` reads the pinned includes in the desk's and every seat's harness manifest and, for each GitHub include pinned to a release commit whose repository has a newer release of the same tag family, prints a `pin-bump-due` change (seat, repository, pinned commit and tag, newer tag), once: the snapshot keeps what it reported (`pins_reported`). Branch, tag-name and non-release pins are skipped; an unreadable repository is an `error`. The patrol skill says how the CI watcher files one `Bump <owner>/<name> pin to <tag>` bead for each repository and tag, skipping one already open ([assistants #350](https://github.com/eyelock/assistants/issues/350), the patrol half of ynw's pin-bump decision; the refresh half is #346).
