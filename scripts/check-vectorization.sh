#!/usr/bin/env bash
set -euo pipefail
readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$(uname -s)" == Darwin ]]; then
  exec "${ROOT_DIR}/scripts/run-linux.sh" scripts/check-vectorization.sh "$@"
fi
readonly SCRATCH="${SWIFT_SCRATCH_PATH:-${ROOT_DIR}/.build}"
readonly OUTPUT="${SCRATCH}/vectorization"
mkdir -p "${OUTPUT}"
swift build --package-path "${ROOT_DIR}" --scratch-path "${SCRATCH}" -c release \
  --target VectorizationBenchmark -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
BUILD_DIR="$(swift build --package-path "${ROOT_DIR}" --scratch-path "${SCRATCH}" -c release --show-bin-path)"
readonly BUILD_DIR
MODULE_DIR="${BUILD_DIR}"
if [[ -e "${BUILD_DIR}/Modules/MultiArray.swiftmodule" ]]; then MODULE_DIR="${BUILD_DIR}/Modules"; fi
PLUGIN="${BUILD_DIR}/MultiArrayMacros"
if [[ -x "${BUILD_DIR}/MultiArrayMacros-tool" ]]; then PLUGIN="${BUILD_DIR}/MultiArrayMacros-tool"; fi
swiftc -O -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -D SEQ_VECTORIZATION -emit-ir -parse-as-library -module-name VectorizationFixture \
  -I "${MODULE_DIR}" -load-plugin-executable "${PLUGIN}#MultiArrayMacros" \
  "${ROOT_DIR}/Benchmarks/Vectorization/Fixture.swift" -o "${OUTPUT}/fixture.ll"
# A separate emission contains only the Par entry point and its helpers.
# Otherwise shared helper filters could attribute Seq's vector loop to Par.
swiftc -O -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -D PAR_VECTORIZATION -emit-ir -parse-as-library -module-name ParVectorizationFixture \
  -I "${MODULE_DIR}" -load-plugin-executable "${PLUGIN}#MultiArrayMacros" \
  "${ROOT_DIR}/Benchmarks/Vectorization/Fixture.swift" -o "${OUTPUT}/par-fixture.ll"
# Keep the synchronous initializer's helpers out of the async Seq emission too.
swiftc -O -swift-version 6 -strict-concurrency=complete -warnings-as-errors \
  -D SYNC_VECTORIZATION -emit-ir -parse-as-library -module-name SyncVectorizationFixture \
  -I "${MODULE_DIR}" -load-plugin-executable "${PLUGIN}#MultiArrayMacros" \
  "${ROOT_DIR}/Benchmarks/Vectorization/Fixture.swift" -o "${OUTPUT}/sync-fixture.ll"
awk '/^define / { active = /parMove|_materialize|parallelFor|4Pull|4Push/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/par-fixture.ll" > "${OUTPUT}/parMove.ll"
# Include specialized pipeline helpers, whose symbols need not contain the entry point name.
awk '/^define / { active = /directMove/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/fixture.ll" > "${OUTPUT}/directMove.ll"
awk '/^define / { active = /ganglineMove|_materialize|parallelFor|4Pull|4Push/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/fixture.ll" > "${OUTPUT}/ganglineMove.ll"
vector_width() {
  # Count matching operations inside one vector-loop block, excluding field SLP.
  awk '
    function finish( width) {
      for (width in widths) {
        if (seen["load", width] && seen["fadd", width] && seen["store", width] && width + 0 > maximum) {
          maximum = width + 0
        }
      }
      for (width in widths) delete widths[width]
      for (width in seen) delete seen[width]
    }
    /^[A-Za-z0-9_.-]+:/ {
      finish()
      active = /^vector\.body[^:]*:/
    }
    active && match($0, /(load|store|fadd) <[0-9]+ x float>/) {
      operation = substr($0, RSTART, RLENGTH)
      split(operation, parts, " ")
      width = substr(parts[2], 2)
      widths[width] = 1
      seen[parts[1], width] = 1
    }
    /^}/ { finish(); active = 0 }
    END { finish(); print maximum + 0 }
  ' "$1"
}

awk '/^define / { active = /endpointMove/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/fixture.ll" > "${OUTPUT}/endpointMove.ll"
awk '/^define / { active = /scopedSeqMove/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/fixture.ll" > "${OUTPUT}/scopedSeqMove.ll"
awk '/^define / { active = /synchronousSeqMove|parallelFor|4Pull|4Push/ } active { print } /^}/ { active = 0 }' \
  "${OUTPUT}/sync-fixture.ll" > "${OUTPUT}/synchronousSeqMove.ll"
SYNCHRONOUS_WIDTH="$(vector_width "${OUTPUT}/synchronousSeqMove.ll")"
SCOPED_WIDTH="$(vector_width "${OUTPUT}/scopedSeqMove.ll")"
ENDPOINT_WIDTH="$(vector_width "${OUTPUT}/endpointMove.ll")"
DIRECT_WIDTH="$(vector_width "${OUTPUT}/directMove.ll")"
GANGLINE_WIDTH="$(vector_width "${OUTPUT}/ganglineMove.ll")"
PAR_WIDTH="$(vector_width "${OUTPUT}/parMove.ll")"
printf 'directMove vector width: %s\nganglineMove vector width: %s\nendpointMove vector width: %s\nscopedSeqMove vector width: %s\nparMove vector width: %s\nsynchronousSeqMove vector width: %s\n' "${DIRECT_WIDTH}" "${GANGLINE_WIDTH}" "${ENDPOINT_WIDTH}" "${SCOPED_WIDTH}" "${PAR_WIDTH}" "${SYNCHRONOUS_WIDTH}" | tee "${OUTPUT}/summary.txt"
if [[ "${DIRECT_WIDTH}" -lt 2 ]]; then
  echo "error: direct MultiArray baseline failed to vectorize" >&2
  exit 1
fi
if [[ "${GANGLINE_WIDTH}" -lt 2 || "${SYNCHRONOUS_WIDTH}" -lt 2 ]]; then
  echo "Sequential Gangline did not retain the baseline's vector loop."
  if [[ "${1:-}" == --require-gangline ]]; then exit 1; fi
fi

if [[ "${PAR_WIDTH}" -lt 2 ]]; then
  echo "Multicore Gangline did not retain the baseline's vector loop."
  if [[ "${1:-}" == --require-par ]]; then exit 1; fi
fi
