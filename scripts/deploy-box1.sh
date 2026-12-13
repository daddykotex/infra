#!/usr/bin/env bash
# Deploy box1 and run post-deploy smoke tests. On first failing test,
# prompt whether to rollback (nixos-rebuild switch --rollback).
#
# Usage: scripts/deploy-box1.sh [target-host]
#   target-host defaults to root@box1.davidfrancoeur.com
#
# Adding a test: write a function `test_<name>` that returns 0 on success,
# non-zero on failure, and append its name to the TESTS array below.
set -euo pipefail

TARGET="${1:-root@box1.davidfrancoeur.com}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${HERE}/.."

# --- tests -------------------------------------------------------------------

# Poll an HTTPS URL until it returns 200, or fail after RETRIES attempts.
http_check() {
  local url="$1"
  local retries="${2:-30}"
  local sleep_secs="${3:-2}"
  local code
  for i in $(seq 1 "${retries}"); do
    code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${url}" || true)"
    if [[ "${code}" == "200" ]]; then
      echo "    OK (HTTP ${code}) after ${i} attempt(s)"
      return 0
    fi
    echo "    attempt ${i}/${retries}: HTTP ${code:-none}, retrying in ${sleep_secs}s"
    sleep "${sleep_secs}"
  done
  return 1
}

test_lmah_app() {
  http_check "https://app.lamarieealhonneur.com/monitoring/health"
}

test_lmah_qa_app() {
  http_check "https://app-qa.lamarieealhonneur.com/monitoring/health"
}

# Register tests here. Order matters (fail-fast stops at the first failure).
TESTS=(
  test_lmah_app
  test_lmah_qa_app
)

# --- deploy ------------------------------------------------------------------

echo ">>> Deploying to ${TARGET} ..."
nix run nixpkgs#nixos-rebuild -- switch \
  --no-reexec \
  --flake .#box1 \
  --target-host "${TARGET}" \
  --build-host "${TARGET}"

# --- run tests ---------------------------------------------------------------

echo ">>> Running ${#TESTS[@]} smoke test(s) ..."
for t in "${TESTS[@]}"; do
  echo ">>> ${t}"
  if ! "${t}"; then
    echo "!!! ${t} failed." >&2
    read -r -p "Rollback deploy on ${TARGET}? [y/N] " ans
    if [[ "${ans}" =~ ^[Yy]$ ]]; then
      echo ">>> Rolling back ..."
      nix run nixpkgs#nixos-rebuild -- switch \
        --rollback \
        --fast \
        --target-host "${TARGET}"
      echo "!!! Rolled back."
    else
      echo "!!! Rollback skipped. New generation is still active on ${TARGET}." >&2
    fi
    exit 1
  fi
done

echo ">>> All smoke tests passed."
