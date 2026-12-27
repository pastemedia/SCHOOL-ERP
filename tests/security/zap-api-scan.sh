#!/usr/bin/env bash
set -euo pipefail

# Authorized local/staging OWASP ZAP OpenAPI baseline scan wrapper for Omega School ERP.
# Run ONLY against environments you own and have explicit permission to scan.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
SPEC_PATH="${REPO_ROOT}/packages/api_contract/openapi.v1.json"
OUT_DIR="${OMEGA_ZAP_OUT_DIR:-${REPO_ROOT}/out/security}"
TARGET_URL="${OMEGA_TARGET_URL:-http://host.docker.internal:54800}"

if [[ ! -f "${SPEC_PATH}" ]]; then
  echo "Error: OpenAPI spec not found at ${SPEC_PATH}" >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"

echo "Running OWASP ZAP API baseline scan against ${TARGET_URL}"
echo "OpenAPI contract: ${SPEC_PATH}"
echo "Reports directory: ${OUT_DIR}"

docker run --rm \
  --add-host=host.docker.internal:host-gateway \
  -v "${REPO_ROOT}/packages/api_contract:/zap/spec:ro" \
  -v "${OUT_DIR}:/zap/wrk:rw" \
  ghcr.io/zaproxy/zaproxy:stable \
  zap-api-scan.py \
  -t /zap/spec/openapi.v1.json \
  -f openapi \
  -O "${TARGET_URL}" \
  -r zap-api-report.html \
  -J zap-api-report.json \
  -I

echo "Scan completed. Inspect ${OUT_DIR}/zap-api-report.html and zap-api-report.json."
