#!/usr/bin/env python3
"""Revoke the development certificates that release builds leave behind.

Every release runs on a fresh macOS runner with no development identity, and
`xcodebuild archive -allowProvisioningUpdates` makes one: it asks Apple for a
new Apple Development certificate before it ever gets to the distribution
one. Nothing took them away again, so they piled up — eleven of them by
0.5.0 — until Apple refused the twelfth with "your account has reached the
maximum number of certificates" and the release failed at the archive.

Only certificates made through the API are touched: Apple names those
"Created via API", and the only thing using the API key is this pipeline.
A certificate made by Xcode on someone's Mac carries their name instead, and
distribution, Developer ID and pass type certificates are different types and
never listed here.

Safe to revoke mid-flight in no case that matters: releases run one at a time
(the workflow's concurrency group), and by the time this runs the archive is
already signed and uploaded, or has already failed.

    revoke-dev-certificates.py            revoke them
    revoke-dev-certificates.py --dry-run  only say which
"""

import sys

import asc

DEVELOPMENT_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT"}
API_NAME = "Created via API"


def made_by_the_pipeline(certificate):
    attributes = certificate.get("attributes") or {}
    names = {attributes.get("name"), attributes.get("displayName")}
    return attributes.get("certificateType") in DEVELOPMENT_TYPES and API_NAME in names


def main():
    dry_run = "--dry-run" in sys.argv[1:]
    bearer = asc.token()

    certificates = []
    url = f"/certificates?{asc.query(limit=200)}"
    while url:
        page = asc.call("GET", url, bearer=bearer)
        certificates.extend(page["data"])
        url = (page.get("links") or {}).get("next")

    leftovers = [item for item in certificates if made_by_the_pipeline(item)]
    if not leftovers:
        print("no development certificates made by the API; nothing to revoke")
        return

    for certificate in leftovers:
        attributes = certificate["attributes"]
        label = f"{certificate['id']} ({attributes.get('certificateType')}, expires {attributes.get('expirationDate')})"
        if dry_run:
            print(f"would revoke {label}")
            continue
        asc.call("DELETE", f"/certificates/{certificate['id']}", bearer=bearer)
        print(f"revoked {label}")

    verb = "would revoke" if dry_run else "revoked"
    print(f"{verb} {len(leftovers)} of {len(certificates)} certificates")


if __name__ == "__main__":
    main()
