#!/usr/bin/env bash
# Install the pinned ynm release CI tests against into $BIN_DIR, checked against its checksum.
# The wheelhouse plugin's memory tests need a real ynm and fail without one. To move the pin,
# change VERSION and take the new sums from the release's checksums.txt.
# Usage: BIN_DIR=<dir> scripts/install-ynm.sh
set -euo pipefail

VERSION=0.8.0
case "$(uname -s)_$(uname -m)" in
  Linux_x86_64) platform=linux_amd64 sum=52d4bbfabfb1172aafd75e6ac54e839e38e8a5c343f051bb5ab96f08fbaf397f ;;
  Linux_aarch64) platform=linux_arm64 sum=e09534f40c0370f730e7eca93331dedc26ceb5dfe3b57eefb6c7dc28ed65cc78 ;;
  Darwin_arm64) platform=darwin_arm64 sum=5d27fc332b026669a1295d13fe4590f8888a80b62a9a803166ab6e885424e8e8 ;;
  Darwin_x86_64) platform=darwin_amd64 sum=2ec033afec3b51886860d6f105ee75dc2a7432adebd61e33ac5f910f7f746148 ;;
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
