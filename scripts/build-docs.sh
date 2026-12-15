#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly DOCC_BUILD_DIR="${DOCC_BUILD_DIR:-${ROOT_DIR}/.build/docc}"
readonly DOCC_PORT="${DOCC_PORT:-0}"

usage() {
  cat <<'HELP'
Usage: scripts/build-docs.sh [--serve]

Build GanglineMultiArray's DocC archive and static HTML in Linux.

Options:
  --serve  Serve static documentation on 127.0.0.1 (requires Python 3).
  --help   Show this help.

Environment:
  DOCC_BUILD_DIR  Absolute output directory inside this checkout; default .build/docc.
  DOCC_PORT       Preview port; default 0 selects an available port.
  SWIFT_IMAGE     Container image on macOS; default swift:6.4.0-noble.
  SWIFT_SCRATCH_PATH  Reuse the normal package build directory by default.
HELP
}

serve=0
case "${1:-}" in
  "") ;;
  --serve) serve=1 ;;
  --help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
if [[ $# -gt 1 ]]; then usage >&2; exit 2; fi

# Output is disposable build state. Reject paths outside the checkout and dot
# components before clearing generated files, including on the container path.
case "${DOCC_BUILD_DIR}" in
  "${ROOT_DIR}"/*) ;;
  *) echo "error: DOCC_BUILD_DIR must be inside ${ROOT_DIR}" >&2; exit 2 ;;
esac
case "/${DOCC_BUILD_DIR#"${ROOT_DIR}"/}/" in
  */../*|*/./*) echo "error: DOCC_BUILD_DIR must not contain dot components" >&2; exit 2 ;;
esac
if [[ -L "${DOCC_BUILD_DIR}" ]]; then
  echo "error: DOCC_BUILD_DIR must not be a symbolic link" >&2
  exit 2
fi

case "$(uname -s)" in
  Darwin)
    "${ROOT_DIR}/scripts/run-linux.sh" env \
      "DOCC_BUILD_DIR=/workspace${DOCC_BUILD_DIR#"${ROOT_DIR}"}" \
      scripts/build-docs.sh
    ;;
  Linux)
    readonly SYMBOL_GRAPH_DIR="${DOCC_BUILD_DIR}/symbol-graphs"
    readonly OUTPUT="${DOCC_BUILD_DIR}/GanglineMultiArray.doccarchive"
    readonly STATIC_OUTPUT="${DOCC_BUILD_DIR}/html"
    readonly CATALOG="${ROOT_DIR}/Sources/GanglineMultiArray/GanglineMultiArray.docc"
    if ! command -v docc >/dev/null; then
      echo "error: docc was not found in the Swift toolchain" >&2
      exit 1
    fi
    "${ROOT_DIR}/scripts/build-linux.sh" --target GanglineMultiArray -j 4 \
      -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
    BUILD_DIR="$("${ROOT_DIR}/scripts/build-linux.sh" --show-bin-path)"
    mkdir -p "${SYMBOL_GRAPH_DIR}"
    # Clear just the previous graphs so incremental builds cannot leave stale APIs.
    find "${SYMBOL_GRAPH_DIR}" -maxdepth 1 -type f -name '*.symbols.json' -delete
    swift symbolgraph-extract \
      -module-name GanglineMultiArray \
      -I "${BUILD_DIR}" -I "${BUILD_DIR}/Modules" \
      -minimum-access-level public -emit-extension-block-symbols -output-dir "${SYMBOL_GRAPH_DIR}"
    docc convert "${CATALOG}" \
      --additional-symbol-graph-dir "${SYMBOL_GRAPH_DIR}" \
      --fallback-display-name GanglineMultiArray \
      --fallback-bundle-identifier org.dataparallel-swift.gangline-multiarray \
      --fallback-default-module-kind framework \
      --output-dir "${OUTPUT}" --warnings-as-errors
    docc process-archive transform-for-static-hosting "${OUTPUT}" \
      --output-path "${STATIC_OUTPUT}"
    echo "Generated documentation at ${STATIC_OUTPUT}"
    ;;
  *) echo "error: build-docs.sh supports only Linux and macOS" >&2; exit 1 ;;
esac

if [[ "${serve}" -eq 1 ]]; then
  if ! command -v python3 >/dev/null; then
    echo "error: python3 is required for --serve" >&2
    exit 1
  fi
  exec python3 - "${DOCC_BUILD_DIR}/html" "${DOCC_PORT}" <<'PYTHON'
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

class NoCacheHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

handler = partial(NoCacheHandler, directory=sys.argv[1])
with ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), handler) as server:
    host, port = server.server_address
    print(f"Serving http://{host}:{port}/documentation/ganglinemultiarray/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
PYTHON
fi
