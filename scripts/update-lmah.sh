#!/usr/bin/env bash
# Update modules/apps/<instance>.json to a given release version.
# Usage: scripts/update-lmah.sh <version> [instance...]
#   instances default to "lmah" (prod); pass one or more, e.g. "lmah lmah-qa".
#   e.g. scripts/update-lmah.sh 0.1.8
#        scripts/update-lmah.sh 0.1.9 lmah-qa
#        scripts/update-lmah.sh 0.2.0 lmah lmah-qa
set -euo pipefail

VERSION="${1:?usage: $0 <version> (without leading v) [instance...]}"
VERSION="${VERSION#v}"
shift
INSTANCES=("$@")
if [[ ${#INSTANCES[@]} -eq 0 ]]; then
  INSTANCES=(lmah)
fi

REPO="daddykotex/lmah-inventory-rs"
ASSET="lmah-inventory-rs-linux-x86_64.tar.gz"
URL="https://github.com/${REPO}/releases/download/v${VERSION}/${ASSET}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPS_DIR="${HERE}/../modules/apps"

# Validate every instance before touching anything.
for INSTANCE in "${INSTANCES[@]}"; do
  if [[ ! -f "${APPS_DIR}/${INSTANCE}.json" ]]; then
    echo "error: unknown instance '${INSTANCE}' (no ${APPS_DIR}/${INSTANCE}.json)" >&2
    exit 1
  fi
done

echo "Checking release v${VERSION} exists on GitHub..."
if ! curl -fsSLI -o /dev/null "$URL"; then
  echo "error: release asset not found at $URL" >&2
  exit 1
fi

echo "Prefetching $URL ..."
HASH_B32="$(nix-prefetch-url --type sha256 "$URL")"
HASH_HEX="$(nix hash convert --hash-algo sha256 --from nix32 --to base16 "$HASH_B32")"
HASH="sha256:${HASH_HEX}"

for INSTANCE in "${INSTANCES[@]}"; do
  OUT="${APPS_DIR}/${INSTANCE}.json"
  tmp="$(mktemp)"
  cat > "$tmp" <<JSON
{
  "version": "${VERSION}",
  "hash": "${HASH}"
}
JSON
  mv "$tmp" "$OUT"

  echo "Wrote ${OUT}:"
  cat "$OUT"
done
