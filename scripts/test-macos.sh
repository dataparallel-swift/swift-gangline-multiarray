#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SWIFT_BUILD_CONFIGURATION="${SWIFT_BUILD_CONFIGURATION:-release}"
readonly SWIFT_SCRATCH_PATH="${SWIFT_SCRATCH_PATH:-/tmp/swift-gangline-multiarray-macos-${SWIFT_BUILD_CONFIGURATION}}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: test-macos.sh requires a macOS host" >&2
  exit 1
fi

exec swift test \
  --package-path "${ROOT_DIR}" \
  --scratch-path "${SWIFT_SCRATCH_PATH}" \
  --configuration "${SWIFT_BUILD_CONFIGURATION}" \
  --disable-xctest \
  "$@"
