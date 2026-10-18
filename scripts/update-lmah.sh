#!/usr/bin/env bash
# Update modules/apps/lmah.json to a given release version.
# Usage: scripts/update-lmah.sh <version>
#   e.g. scripts/update-lmah.sh 0.1.8
set -euo pipefail

VERSION="${1:?usage: $0 <version> (without leading v)}"
VERSION="${VERSION#v}"

REPO="daddykotex/lmah-inventory-rs"
ASSET="lmah-inventory-rs-linux-x86_64.tar.gz"
URL="https://github.com/${REPO}/releases/download/v${VERSION}/${ASSET}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${HERE}/../modules/apps/lmah.json"

echo "Checking release v${VERSION} exists on GitHub..."
if ! curl -fsSLI -o /dev/null "$URL"; then
  echo "error: release asset not found at $URL" >&2
  exit 1
fi

echo "Prefetching $URL ..."
HASH_B32="$(nix-prefetch-url --type sha256 "$URL")"
HASH_HEX="$(nix hash convert --hash-algo sha256 --from nix32 --to base16 "$HASH_B32")"
HASH="sha256:${HASH_HEX}"

tmp="$(mktemp)"
cat > "$tmp" <<EOF
{
  "version": "${VERSION}",
  "hash": "${HASH}"
}
EOF
mv "$tmp" "$OUT"

echo "Wrote ${OUT}:"
cat "$OUT"
