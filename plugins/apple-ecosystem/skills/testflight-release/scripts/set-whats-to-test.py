#!/usr/bin/env python3
"""Set a TestFlight build's "What to Test".

It is the one piece of release metadata that changes every single build, and
until it was automated it was a text box somebody had to remember. The
standing instructions live in the release skill's assets; what is new comes
from the pull request titles the release already reads to work out the
version.

Runs on Linux, away from the build. A freshly uploaded build is not
immediately visible — processing takes minutes — and waiting for it on a
macOS runner would bill that wait at ten times the rate for no reason.
"""

import os
import sys

import asc

# Apple's limit on the field.
MAXIMUM = 4000


def set_notes(bearer, build, locale, notes):
    """Update the localisation if it exists, create it if it does not.

    No filter[locale] on the read: that endpoint rejects it outright — "the
    parameter 'filter[locale]' can not be used with this request" — which is
    not obvious from the documentation and once cost a release its notes.
    """
    localizations = asc.call("GET", f"/builds/{build}/betaBuildLocalizations", bearer=bearer)["data"]
    existing = [
        item for item in localizations
        if (item.get("attributes") or {}).get("locale") == locale
    ]

    if existing:
        asc.call(
            "PATCH",
            f"/betaBuildLocalizations/{existing[0]['id']}",
            {
                "data": {
                    "type": "betaBuildLocalizations",
                    "id": existing[0]["id"],
                    "attributes": {"whatsNew": notes},
                }
            },
            bearer=bearer,
        )
        return "updated"

    asc.call(
        "POST",
        "/betaBuildLocalizations",
        {
            "data": {
                "type": "betaBuildLocalizations",
                "attributes": {"whatsNew": notes, "locale": locale},
                "relationships": {"build": {"data": {"type": "builds", "id": build}}},
            }
        },
        bearer=bearer,
    )
    return "created"


def main(argv):
    if len(argv) < 2:
        print("usage: set-whats-to-test.py <notes-file>")
        return 2

    notes = open(argv[1], encoding="utf-8").read().strip()
    if not notes:
        raise SystemExit(f"{argv[1]} is empty; refusing to publish blank notes")
    # Truncating quietly would ship notes that stop mid sentence.
    if len(notes) > MAXIMUM:
        raise SystemExit(f"notes are {len(notes)} characters; Apple allows {MAXIMUM}")

    bearer = asc.token()
    locale = os.environ.get("ASC_LOCALE", "en-GB")
    app = asc.app_id(bearer, os.environ["BUNDLE_ID"])
    build = asc.find_build(bearer, app, os.environ["MARKETING_VERSION"], os.environ["BUILD_NUMBER"])
    what = set_notes(bearer, build, locale, notes)
    print(
        f"{what} What to Test for {os.environ['MARKETING_VERSION']} "
        f"({os.environ['BUILD_NUMBER']}) in {locale}, {len(notes)} characters"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
