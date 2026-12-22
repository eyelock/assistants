#!/usr/bin/env python3
"""Offer a TestFlight build to external testers.

Two steps Apple keeps separate, and both are needed. A build is added to an
external group, and a Beta App Review submission is created for it. Internal
testers need neither — they are on the team, and a build is theirs minutes
after processing.

Deliberately not part of a release. Sending something to Apple for review
should not be a side effect of merging, and not every build is worth other
people's time.
"""

import os
import sys

import asc


def external_groups(bearer, app):
    """The groups that are not the internal one.

    Named rather than guessed at when there is more than one: adding a build
    to the wrong set of people is not something to do quietly.
    """
    groups = asc.call("GET", f"/apps/{app}/betaGroups?{asc.query(limit=200)}", bearer=bearer)["data"]
    return [
        group for group in groups
        if not (group.get("attributes") or {}).get("isInternalGroup", False)
    ]


def main(argv):
    bearer = asc.token()
    app = asc.app_id(bearer, os.environ["BUNDLE_ID"])
    version = os.environ["MARKETING_VERSION"]
    build = asc.find_build(bearer, app, version, os.environ["BUILD_NUMBER"])

    wanted = os.environ.get("GROUP", "").strip()
    groups = external_groups(bearer, app)
    if not groups:
        raise SystemExit(
            "no external groups exist. Create one in App Store Connect under "
            "TestFlight first — a build cannot be offered to nobody."
        )
    if wanted:
        groups = [g for g in groups if (g.get("attributes") or {}).get("name") == wanted]
        if not groups:
            raise SystemExit(f'no external group called "{wanted}"')
    elif len(groups) > 1:
        names = ", ".join((g.get("attributes") or {}).get("name", "?") for g in groups)
        raise SystemExit(f"several external groups exist ({names}); name one with GROUP")

    for group in groups:
        name = (group.get("attributes") or {}).get("name", group["id"])
        asc.call(
            "POST",
            f"/betaGroups/{group['id']}/relationships/builds",
            {"data": [{"type": "builds", "id": build}]},
            bearer=bearer,
        )
        print(f'added {version} ({os.environ["BUILD_NUMBER"]}) to "{name}"')

    # Apple rejects a second submission for a build already in review, which
    # reads as a failure and is really "this is already happening".
    existing = asc.call(
        "GET",
        f"/betaAppReviewSubmissions?{asc.query(**{'filter[build]': build})}",
        bearer=bearer,
    )["data"]
    if existing:
        state = (existing[0].get("attributes") or {}).get("betaReviewState", "unknown")
        print(f"already submitted for Beta App Review; state is {state}")
        return 0

    asc.call(
        "POST",
        "/betaAppReviewSubmissions",
        {
            "data": {
                "type": "betaAppReviewSubmissions",
                "relationships": {"build": {"data": {"type": "builds", "id": build}}},
            }
        },
        bearer=bearer,
    )
    print("submitted for Beta App Review")
    print("Usually under a day. External testers see it once it is approved.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
