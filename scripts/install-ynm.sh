#!/usr/bin/env bash
# Install the pinned ynm release CI tests against into $BIN_DIR, checked against its checksum.
# The wheelhouse plugin's memory tests need a real ynm and fail without one. To move the pin,
# change VERSION and take the new sums from the release's checksums.txt.
# Usage: BIN_DIR=<dir> scripts/install-ynm.sh
set -euo pipefail

VERSION=0.7.0
case "$(uname -s)_$(uname -m)" in
  Linux_x86_64) platform=linux_amd64 sum=85a292057053a407fa4770ce7249d25c039dc89ffada810dc4d7ac05924e575f ;;
  Linux_aarch64) platform=linux_arm64 sum=970c9030ca88529041d9999272a425bb796f478404bc252f3a573f5a46241737 ;;
  Darwin_arm64) platform=darwin_arm64 sum=d098c34840a0d3d1f22acc5a67c0000ccf6074bfcfc0de514847145cffcbc434 ;;
  Darwin_x86_64) platform=darwin_amd64 sum=6b194621cb6441052d0c0b6e94411998dab8f82cf241bf4703ebcabc494432d8 ;;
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
