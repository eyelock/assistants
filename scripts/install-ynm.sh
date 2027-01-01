#!/usr/bin/env bash
# Install the pinned ynm release CI tests against into $BIN_DIR, checked against its checksum.
# The wheelhouse plugin's memory tests need a real ynm and fail without one. To move the pin,
# change VERSION and take the new sums from the release's checksums.txt.
# Usage: BIN_DIR=<dir> scripts/install-ynm.sh
set -euo pipefail

VERSION=0.8.1
case "$(uname -s)_$(uname -m)" in
  Linux_x86_64) platform=linux_amd64 sum=9ebbb578d5999c10120f5876a6b1cb96211f208e68f2ece71543919ff5a903dd ;;
  Linux_aarch64) platform=linux_arm64 sum=0abdae05f036e13911d093ff2fed6f50109aafe445c7a2aa6e8d7a8f791c087b ;;
  Darwin_arm64) platform=darwin_arm64 sum=33fc8c9eb2a4aee840672256acd70ee4ba5308e550f75456e4d945f6a1206884 ;;
  Darwin_x86_64) platform=darwin_amd64 sum=4aaed4eb6f3b723ca4c5f7b2f3ecb8e2e5a421427e4c42ccbfc0fa723f267d4b ;;
  *) echo "install-ynm.sh: no pinned ynm for $(uname -s) $(uname -m)" >&2; exit 2 ;;
esac
bin="${BIN_DIR:?set BIN_DIR to the folder to install ynm in}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL -o "$tmp/ynm.tar.gz" "https://github.com/eyelock/ynm/releases/download/v${VERSION}/ynm_${VERSION}_${platform}.tar.gz"
if command -v sha256sum >/dev/null 2>&1; then
  echo "$sum  $tmp/ynm.tar.gz" | sha256sum -c -
else
  echo "$sum  $tmp/ynm.tar.gz" | shasum -a 256 -c -
fi
mkdir -p "$bin"
tar -xzf "$tmp/ynm.tar.gz" -C "$bin" ynm
"$bin/ynm" --version
