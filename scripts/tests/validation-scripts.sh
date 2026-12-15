#!/usr/bin/env bash

set -euo pipefail
readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${ROOT_DIR}"
mkdir -p .build
scratch="$(mktemp -d "${ROOT_DIR}/.build/script-tests.XXXXXX")"
trap 'rm -rf "${scratch}"' EXIT
mkdir -p "${scratch}/bin"
for name in uname swift podman; do
  ln -s "${ROOT_DIR}/scripts/tests/fixtures/tool.sh" "${scratch}/bin/${name}"
done
export PATH="${scratch}/bin:${PATH}"
export MOCK_OS=Linux MOCK_TRACE="${scratch}/trace"

expect_status() {
  local expected="$1" status
  shift
  if "$@"; then status=0; else status=$?; fi
  if [[ "${status}" -ne "${expected}" ]]; then
    printf 'expected status %s, received %s: %s\n' "${expected}" "${status}" "$*" >&2
    exit 1
  fi
}
expect_trace() {
  if ! grep -Fq -- "$1" "${MOCK_TRACE}"; then echo "missing trace: $1" >&2; exit 1; fi
}

expect_status 2 bash scripts/run-linux.sh
expect_status 2 bash scripts/run-linux.sh --image
expect_status 2 bash scripts/run-linux.sh --swift --help
expect_status 2 bash scripts/run-linux.sh --configuration other true
expect_status 2 bash scripts/run-linux.sh --unknown true
expect_status 2 bash scripts/check-linux.sh --scratch-root ../outside tests
expect_status 2 bash scripts/check-linux.sh --configuration other
expect_status 2 bash scripts/check-linux.sh codegen -- --filter ArrayTests
expect_status 2 bash scripts/check-linux.sh --unknown

expect_status 17 bash scripts/run-linux.sh --log "${scratch}/log dir/failure.log" -- \
  bash -c 'printf "stdout\n"; printf "stderr\n" >&2; exit 17'
grep -Fxq stdout "${scratch}/log dir/failure.log"
grep -Fxq stderr "${scratch}/log dir/failure.log"
expect_status 0 bash scripts/run-linux.sh --configuration debug --scratch-path 'a path' -- \
  bash -c 'test "$SWIFT_BUILD_CONFIGURATION" = debug && test "$SWIFT_SCRATCH_PATH" = "a path"'
(
  cd "${scratch}"
  expect_status 0 bash "${ROOT_DIR}/scripts/run-linux.sh" --log "${scratch}/outside.log" -- pwd
)
grep -Fxq "${ROOT_DIR}" "${scratch}/outside.log"
expect_status 0 bash scripts/check-linux.sh --log-dir "${scratch}/native logs" --configuration debug tests
expect_trace '<test><--package-path>'
expect_trace '<--configuration><debug>'

# Direct sanitiser invocations isolate build products and preserve overrides.
(
  unset SWIFT_BUILD_CONFIGURATION SWIFT_SCRATCH_PATH
  expect_status 0 bash scripts/test-asan-linux.sh --filter 'test name'
  expect_trace "<--configuration><debug><--disable-xctest><--scratch-path><${ROOT_DIR}/.build/linux/asan-debug><--sanitize><address><--filter><test name>"
  expect_status 0 bash scripts/test-tsan-linux.sh
  expect_trace "<--scratch-path><${ROOT_DIR}/.build/linux/tsan-debug><--sanitize><thread><--no-parallel>"
  export SWIFT_BUILD_CONFIGURATION=release SWIFT_SCRATCH_PATH="${scratch}/selected scratch"
  export MOCK_SWIFT_STATUS=19
  expect_status 19 bash scripts/test-tsan-linux.sh
  expect_trace "<--configuration><release><--disable-xctest><--scratch-path><${SWIFT_SCRATCH_PATH}><--sanitize><thread><--no-parallel>"
)

# A failed binary-path lookup must stop before invoking the IR compiler.
(
  export SWIFT_SCRATCH_PATH="${scratch}/codegen-scratch" MOCK_BIN_PATH_STATUS=24
  expect_status 24 bash scripts/check-vectorization.sh --require-gangline
)

# A message alone or a trap in the wrong constructor cannot pass a shape check.
(
  export MOCK_BIN_PATH="${scratch}/consumer-bin" SWIFT_SCRATCH_PATH="${scratch}/consumer-scratch"
  mkdir -p "${MOCK_BIN_PATH}"
  cat > "${MOCK_BIN_PATH}/Consumer" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_CONSUMER_FRAME}" >&2
exit "${MOCK_CONSUMER_STATUS}"
EOF
  chmod +x "${MOCK_BIN_PATH}/Consumer"
  export MOCK_CONSUMER_FRAME='Pull<>.init(shape:from:)' MOCK_CONSUMER_STATUS=1
  expect_status 1 bash scripts/test-consumers.sh >"${scratch}/consumer.log" 2>&1
  grep -Fq 'mismatch-pull failed for an unexpected reason (status 1)' "${scratch}/consumer.log"
  export MOCK_CONSUMER_FRAME='Push<>.init(shape:into:)' MOCK_CONSUMER_STATUS=133
  expect_status 1 bash scripts/test-consumers.sh >"${scratch}/consumer.log" 2>&1
  grep -Fq 'mismatch-pull failed for an unexpected reason (status 133)' "${scratch}/consumer.log"
  expect_trace "<--scratch-path><${SWIFT_SCRATCH_PATH}>"
)

export MOCK_OS=Darwin
for package in swift-gangline swift-multiarray; do
  mkdir -p "${scratch}/${package}"
  touch "${scratch}/${package}/Package.swift"
done
unset GANGLINE_PATH MULTIARRAY_PATH
expect_status 0 bash scripts/run-linux.sh --swift 6.2.4 --configuration release --scratch-path 'a path' -- swift test --filter 'a b; c'
expect_trace '<docker.io/library/swift:6.2.4-noble><swift><test><--filter><a b; c>'
expect_trace '<SWIFT_SCRATCH_PATH=a path>'
expect_trace '<SWIFT_BUILD_CONFIGURATION=release>'
if grep -Eq 'GANGLINE_PATH=|MULTIARRAY_PATH=|:/dependencies/' "${MOCK_TRACE}"; then
  echo 'unexpected dependency override in container'
  exit 1
fi
export GANGLINE_PATH="${scratch}/swift-gangline" MULTIARRAY_PATH="${scratch}/swift-multiarray"
export MOCK_CONTAINER_STATUS=23
expect_status 23 bash scripts/run-linux.sh --log "${scratch}/container.log" swift --version
grep -Fxq 'container stderr' "${scratch}/container.log"
unset MOCK_CONTAINER_STATUS

relative="${scratch#"${ROOT_DIR}/"}"
expect_status 0 bash scripts/check-linux.sh --swift 6.4.0 --scratch-root "${relative}/builds" \
  --log-dir "${scratch}/logs" tests codegen consumers asan tsan benchmarks docs
expect_trace '<bash><scripts/test-linux.sh><-j><4><-Xswiftc><-strict-concurrency=complete><-Xswiftc><-warnings-as-errors>'
expect_trace '<bash><scripts/test-asan-linux.sh><-j><4>'
expect_trace '<bash><scripts/test-tsan-linux.sh><-j><4>'
expect_trace '<bash><scripts/run-benchmark.sh><0><1>'
expect_trace '<bash><scripts/build-docs.sh>'
expect_trace ':/dependencies/swift-gangline:ro>'
expect_trace ':/dependencies/swift-multiarray:ro>'
expect_trace '<GANGLINE_PATH=/dependencies/swift-gangline>'
expect_trace '<MULTIARRAY_PATH=/dependencies/swift-multiarray>'
expect_trace '/tests-release'
expect_trace '/asan-debug'
expect_trace '/tsan-debug'
expect_trace '<docker.io/library/swift:6.4.0-noble>'
expect_status 0 bash scripts/check-linux.sh --log-dir "${scratch}/logs" tests -- --filter 'test name'
expect_trace '<--filter><test name>'
before="$(grep -Fc 'scripts/run-benchmark.sh' "${MOCK_TRACE}")"
export MOCK_CONTAINER_STATUS=23
expect_status 23 bash scripts/check-linux.sh --log-dir "${scratch}/logs" tests benchmarks
after="$(grep -Fc 'scripts/run-benchmark.sh' "${MOCK_TRACE}")"
[[ "${before}" == "${after}" ]]
unset MOCK_CONTAINER_STATUS
expect_status 0 bash scripts/check-linux.sh --configuration release --log-dir "${scratch}/logs" consumers
expect_trace '/consumers-release'
expect_status 0 bash scripts/run-linux.sh --scratch-path "${ROOT_DIR}/.build/a path" -- swift --version
expect_trace '<SWIFT_SCRATCH_PATH=/workspace/.build/a path>'
printf 'Validation script tests passed\n'
