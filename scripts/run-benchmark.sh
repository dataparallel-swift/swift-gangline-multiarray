#!/usr/bin/env bash
set -euo pipefail
readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(uname -s)" == Darwin ]]; then
  exec "${ROOT_DIR}/scripts/run-linux.sh" scripts/run-benchmark.sh "$@"
fi
swift run --package-path "${ROOT_DIR}" --scratch-path "${SWIFT_SCRATCH_PATH:-${ROOT_DIR}/.build}" \
  -c release -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors \
  VectorizationBenchmark "$@"
