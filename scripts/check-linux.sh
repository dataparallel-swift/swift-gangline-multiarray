#!/usr/bin/env bash

set -euo pipefail
readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

usage() {
  cat <<'EOF'
Usage: scripts/check-linux.sh [options] [checks...] [-- test-arguments...]

Checks: tests (default), build, codegen, consumers, docs, asan, tsan, benchmarks.
  --swift VERSION         Select swift:VERSION-noble on macOS.
  --image IMAGE           Select a container image on macOS.
  --configuration CONFIG  Debug or release for ordinary builds/tests (default release).
  --scratch-root PATH     Repo-relative build root (default .build/checks).
  --log-dir PATH          Host log root; a toolchain subdirectory is added.
                          Default: SCRATCH_ROOT/TOOLCHAIN/logs.
  --help                  Show this help.

Toolchains and checks get separate scratch directories. ASan/TSan use debug.
DocC, codegen and benchmarks use release. Consumers follow --configuration.
Tests treat warnings as errors. TSan uses serial test scheduling while backend
child work stays concurrent.
On native Linux the installed compiler is used, regardless of --swift/--image.
EOF
}

image="${SWIFT_IMAGE:-docker.io/library/swift:6.4.4-noble}"
configuration="${SWIFT_BUILD_CONFIGURATION:-release}"
scratch_root=.build/checks
log_dir=
checks=()
test_args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --swift|--image|--configuration|--scratch-root|--log-dir)
      if [[ $# -lt 2 || -z "$2" || "$2" == --* ]]; then echo "error: $1 requires a value" >&2; exit 2; fi
      case "$1" in
        --swift) image="docker.io/library/swift:$2-noble" ;;
        --image) image="$2" ;;
        --configuration) configuration="$2" ;;
        --scratch-root) scratch_root="$2" ;;
        --log-dir) log_dir="$2" ;;
      esac
      shift 2 ;;
    --help) usage; exit 0 ;;
    --) shift; test_args=("$@"); break ;;
    tests|build|codegen|consumers|docs|asan|tsan|benchmarks) checks+=("$1"); shift ;;
    *) echo "error: unknown option or check '$1'" >&2; exit 2 ;;
  esac
done
case "${configuration}" in debug|release) ;; *) echo 'error: configuration must be debug or release' >&2; exit 2 ;; esac
case "/${scratch_root}/" in
  //*|*/../*|*/./*|//) echo 'error: --scratch-root must be a nonempty repo-relative path without dot segments' >&2; exit 2 ;;
esac
if [[ ${#checks[@]} -eq 0 ]]; then checks=(tests); fi
if [[ ${#test_args[@]} -gt 0 && " ${checks[*]} " != *' tests '* ]]; then
  echo 'error: trailing test arguments require the tests check' >&2
  exit 2
fi

toolchain="${image}"
if [[ "$(uname -s)" == Linux ]]; then toolchain="$(swift --version | sed -n '1p')"; fi
toolchain="$(printf '%s' "${toolchain}" | tr -c '[:alnum:].-' '_')"
scratch="${scratch_root}/${toolchain}"
if [[ -n "${log_dir}" ]]; then log_dir="${log_dir}/${toolchain}"; else log_dir="${scratch}/logs"; fi

run_check() {
  bash scripts/run-linux.sh --image "${image}" --configuration "${selected_configuration}" \
    --scratch-path "${check_scratch}" -- "${command[@]}"
}

for check in "${checks[@]}"; do
  selected_configuration="${configuration}"
  case "${check}" in
    asan|tsan) selected_configuration=debug ;;
    docs|codegen|benchmarks) selected_configuration=release ;;
  esac
  check_scratch="${scratch}/${check}-${selected_configuration}"
  case "${check}" in
    tests)
      command=(bash scripts/test-linux.sh -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors)
      if [[ ${#test_args[@]} -gt 0 ]]; then command+=("${test_args[@]}"); fi
      ;;
    build) command=(bash scripts/build-linux.sh -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors) ;;
    codegen) command=(bash scripts/check-vectorization.sh --require-gangline) ;;
    consumers) command=(bash scripts/test-consumers.sh -j 4) ;;
    benchmarks) command=(bash scripts/run-benchmark.sh 0 1 3 4 7 15 16 17 31 32 33 127 1025) ;;
    asan) command=(bash scripts/test-asan-linux.sh -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors) ;;
    tsan) command=(bash scripts/test-tsan-linux.sh -j 4 -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors) ;;
    docs)
      output_root="${ROOT_DIR}"
      if [[ "$(uname -s)" == Darwin ]]; then output_root=/workspace; fi
      command=(env "DOCC_BUILD_DIR=${output_root}/${check_scratch}/docc" bash scripts/build-docs.sh)
      ;;
  esac
  printf '\n==> %s (%s); log: %s/%s-%s.log\n' "${check}" "${selected_configuration}" "${log_dir}" "${check}" "${selected_configuration}"
  mkdir -p "${log_dir}"
  run_check 2>&1 | tee "${log_dir}/${check}-${selected_configuration}.log"
done
