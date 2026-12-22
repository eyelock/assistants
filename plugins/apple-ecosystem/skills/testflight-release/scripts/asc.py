"""Talking to App Store Connect: the bits every script here needs.

One place for the token and the request, because two copies of an
authentication routine is one copy that will drift — and the drift will show
up as a release step failing at the worst moment, which has already happened
once with a request parameter that only one caller had fixed.

Imported by the scripts beside it. Python puts a script's own directory first
on the path, so `import asc` works when they are run by path.
"""

import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"

# Apple rejects a token older than twenty minutes. Fifteen leaves room for a
# slow poll without cutting it fine.
TOKEN_LIFETIME = 15 * 60


def token():
    with open(os.environ["ASC_KEY_PATH"], "r", encoding="utf-8") as handle:
        private_key = handle.read()
    issued = int(time.time())
    return jwt.encode(
        {
            "iss": os.environ["ASC_ISSUER_ID"],
            "iat": issued,
            "exp": issued + TOKEN_LIFETIME,
            "aud": "appstoreconnect-v1",
        },
        private_key,
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def call(method, path, body=None, bearer=None):
    """A request, with Apple's error detail surfaced rather than a bare code.

    Apple explains itself well when it refuses something — "the parameter
    'filter[locale]' can not be used with this request" — and that sentence is
    worth far more than the status code it arrives with.
    """
    url = path if path.startswith("http") else f"{API}{path}"
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    request.add_header("Authorization", f"Bearer {bearer}")
    if data:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            payload = response.read()
            return json.loads(payload) if payload else {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        raise SystemExit(f"{method} {url} failed: {error.code}\n{detail}") from error


def query(**parameters):
    return urllib.parse.urlencode(parameters)


def app_id(bearer, bundle_id):
    found = call("GET", f"/apps?{query(**{'filter[bundleId]': bundle_id})}", bearer=bearer)["data"]
    if not found:
        raise SystemExit(f"no app in App Store Connect with bundle id {bundle_id}")
    return found[0]["id"]


def find_build(bearer, app, version, build_number, timeout=25 * 60, interval=30):
    """The build id, waiting for Apple to finish processing if it must.

    A freshly uploaded build is not immediately visible. Anything except an
    outright failure will do: notes and group membership can both be set while
    a build is still processing.
    """
    parameters = query(
        **{
            "filter[app]": app,
            "filter[version]": build_number,
            "filter[preReleaseVersion.version]": version,
            "limit": 1,
        }
    )
    deadline = time.time() + timeout
    while True:
        found = call("GET", f"/builds?{parameters}", bearer=bearer)["data"]
        if found:
            state = found[0]["attributes"].get("processingState")
            print(f"build {version} ({build_number}) is {state}")
            if state == "FAILED":
                raise SystemExit("Apple reports the build as FAILED")
            return found[0]["id"]
        if time.time() > deadline:
            raise SystemExit(
                f"build {version} ({build_number}) never appeared after {timeout // 60} minutes"
            )
        print(f"not visible yet; checking again in {interval}s")
        time.sleep(interval)
