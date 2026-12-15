#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

case "$(uname -s)" in
  Linux)
    scratch_path="${SWIFT_SCRATCH_PATH:-${ROOT_DIR}/.build}"
    configuration="${SWIFT_BUILD_CONFIGURATION:-release}"
    swift run \
      --package-path "${ROOT_DIR}/Tests/ExternalConsumers" \
      --scratch-path "${scratch_path}" \
      --configuration "${configuration}" \
      -Xswiftc -strict-concurrency=complete \
      -Xswiftc -warnings-as-errors \
      "$@" \
      Consumer
    BUILD_DIR="$(swift build --package-path "${ROOT_DIR}/Tests/ExternalConsumers" \
      --scratch-path "${scratch_path}" --configuration "${configuration}" --show-bin-path)"
    readonly OUTPUT="${scratch_path}/consumer-checks"
    mkdir -p "${OUTPUT}"
    ulimit -c 0
    for mode in mismatch-pull mismatch-push mismatch-buffer-pull mismatch-buffer-push mismatch-view; do
      case "${mode}" in
        mismatch-pull|mismatch-buffer-pull) constructor='Pull.*\.init\(shape:from:\)' ;;
        mismatch-push) constructor='Push.*\.init\(shape:initializing:\)' ;;
        mismatch-buffer-push) constructor='Push.*\.init\(shape:into:\)' ;;
        mismatch-view)
          # The view constructs its source first, so that frame may contain the trap.
          constructor='MutableStorageView.*\.init\(shape:buffer:\)|Pull.*\.init\(shape:from:\)'
          ;;
      esac
      if "${BUILD_DIR}/Consumer" "${mode}" >"${OUTPUT}/${mode}.txt" 2>&1; then
        echo "error: ${mode} did not reject a mismatched shape" >&2
        exit 1
      else
        status=$?
      fi
      # Swift preconditions trap with SIGILL or SIGTRAP on supported Linux targets.
      if [[ "${status}" -ne 132 && "${status}" -ne 133 ]] ||
        ! grep -Eq "${constructor}" "${OUTPUT}/${mode}.txt"; then
        echo "error: ${mode} failed for an unexpected reason (status ${status})" >&2
        cat "${OUTPUT}/${mode}.txt" >&2
        exit 1
      fi
    done
    echo "consumer shape rejection checks passed"
    ;;
  Darwin)
    exec "${ROOT_DIR}/scripts/run-linux.sh" scripts/test-consumers.sh "$@"
    ;;
  *)
    echo "error: test-consumers.sh supports only Linux and macOS hosts" >&2
    exit 1
    ;;
esac
