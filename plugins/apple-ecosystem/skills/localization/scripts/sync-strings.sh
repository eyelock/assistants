#!/bin/sh
# Updates the String Catalogue from the strings actually used in source.
#
# xcodebuild extracts them into .stringsdata but does not write them back into
# the .xcstrings — only Xcode.app does that on its own. Without this step the
# catalogue silently falls behind the UI, and the first sign is a shipped
# build in someone else's language with English scattered through it.
set -eu

if [ "$#" -lt 3 ]; then
    echo "usage: sync-strings.sh <path/to/Project.xcodeproj> <scheme> <path/to/Localizable.xcstrings>" >&2
    exit 1
fi

PROJECT="$1"
SCHEME="$2"
CATALOGUE="$3"
DESTINATION="${4:-generic/platform=iOS}"

xcodebuild -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Debug \
    -destination "$DESTINATION" \
    -allowProvisioningUpdates \
    build >/dev/null

DERIVED=$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -showBuildSettings 2>/dev/null \
    | awk -F' = ' '/ BUILD_DIR = /{print $2}' | head -1)

find "$DERIVED/.." -name '*.stringsdata' -print0 \
    | xargs -0 xcrun xcstringstool sync "$CATALOGUE" --stringsdata

xcrun xcstringstool print "$CATALOGUE" | wc -l | xargs echo "strings in catalogue:"
