# Integration validation

GitHub Actions runs release tests and external consumers on aarch64 Noble
Linux with Swift 6.2.4, 6.3.3 and 6.4.4. The Swift 6.4.4 jobs also run debug
tests and consumers, code generation, DocC, benchmark smoke and sanitiser
checks. The macOS 26 job uses the runner’s default Xcode for native debug
and release tests and a release consumer run.

## Reproduction

SwiftPM fetches the released dependencies by default. See the
[build instructions](../README.md#build-from-source) for local overrides.

From macOS, use the logged container-aware dispatcher:

```sh
scripts/check-linux.sh --swift 6.2.4 tests consumers
scripts/check-linux.sh --swift 6.3.3 tests consumers
scripts/check-linux.sh --swift 6.4.4 --configuration debug tests consumers
scripts/check-linux.sh --swift 6.4.4 tests consumers codegen
scripts/check-linux.sh --swift 6.4.4 asan tsan docs benchmarks
bash scripts/tests/validation-scripts.sh
scripts/preflight.sh
```

Run the test suite natively on macOS with `scripts/test-macos.sh`. Set
`SWIFT_BUILD_CONFIGURATION=debug` for a debug build.

Each toolchain/check/configuration gets separate scratch storage beneath
`.build/checks`, with combined logs in its toolchain's `logs` directory. Select
`--scratch-root PATH` and `--log-dir PATH` to choose different repo-relative build
and host log roots. Tests use complete concurrency checking and warnings as
errors. Consumers follow the requested configuration. Sanitiser checks use
debug. DocC, codegen and benchmark smoke use release. TSan schedules tests
serially while backend workers remain concurrent. Trailing `--` arguments are
passed to the tests check only.

The dispatcher and `scripts/run-linux.sh` run commands directly on native Linux,
where `--swift`/`--image` do not change the installed compiler. The runner's
`--log PATH` option preserves the command's exit status and captures both output
streams. Its dependency mounts remain read-only. The imported shell regression
suite tests argument handling, native/container dispatch, mounts, configuration,
scratch isolation, consumer rejection and failure/log propagation without invoking
host Swift.

The consumer is a separate SwiftPM package. It exercises public adapters,
`MutableStorageView` and `reduceAll` without SPI, native synchronous typed failures and
an explicitly generic async interface. Five shape-rejection traps run in both
configurations; these crashing processes are separate from the sanitizer suite.

The standalone sanitiser scripts default to debug and isolate their products
under `.build/linux/asan-debug` and `.build/linux/tsan-debug`. Set
`SWIFT_BUILD_CONFIGURATION` and `SWIFT_SCRATCH_PATH` to override those defaults.
Leak detection remains enabled. No test filters, race suppressions, or
sanitizer exit-code overrides are installed. `--disable-xctest` avoids running
an empty XCTest compatibility suite; all adapter tests use Swift Testing.

## Coverage and runtime boundary

A synchronous reverse-order backend checks empty, singleton and shaped boxed
results and exact destruction. Body-only, backend-only and combined policies
exercise typed synchronous errors. A joined synchronous backend reports failure
before another worker finishes a non-prefix write; both boxed fields remain live
until all workers join, and every created value is then destroyed exactly once.
A generic async-interface test independently checks typed errors and cleanup
with a synchronous executor. Concrete Never rank-generic backend witnesses crash
SILGen on Swift 6.3; test backends remain generic over body error or policy,
following Gangline's documented workaround.

Macro-derived multi-field and boxed-field records exercise concurrent
initialization, disjoint replacement writes, retained reads, and destruction
of every field. Lifetime recorders use a private NSLock around all state.
The recorder's unchecked Sendable conformance relies on that lock, and its
access closure cannot escape. Actor-held reduction scratch is reused after
success and failures. Actor reentrancy is guarded against overlapping use.

Seq supports synchronous execution and its async interface forwards to that
witness. Par joins its task
group before returning or throwing; a failed chunk stops, while other chunks
may finish. Both ignore cancellation. Deterministic actor gates also exercise
a cancellation-reporting test backend with a late worker, proving cleanup
waits for that worker. Tests never overlap accesses to the same buffer index.
Custom backends must uphold the same join-before-cleanup obligation; passing
these tests does not establish that obligation for arbitrary implementations.

The Swift 6.4.0 aarch64 TSan run reported recorder array accesses protected by
`Synchronization.Mutex`. A standalone control with four tasks and 40,000
appends reproduces these reports without either library. The corresponding
NSLock control passes. Both check the final sorted values. The evidence points
to a synchronization-visibility limitation in this runtime configuration;
the tests use NSLock so these reports cannot obscure adapter races.
No production locking implementation was changed.

The saved control can be reproduced from macOS:

```sh
scripts/run-linux.sh swiftc -O -sanitize=thread -strict-concurrency=complete \
  -warnings-as-errors Tests/RuntimeProbes/MutexTSan.swift -o .build/mutex-tsan-probe
scripts/run-linux.sh .build/mutex-tsan-probe         # reproduces TSan reports
scripts/run-linux.sh .build/mutex-tsan-probe nslock  # passes
```

Record the resolved Gangline revision and the MultiArray checkout revision
when sharing validation results. `Package.resolved` records remote dependencies.

## Formatting and linting

Install the pinned SwiftFormat and SwiftLint versions with
`scripts/install-swiftformat.sh` and `scripts/install-swiftlint.sh`.
`scripts/preflight.sh` checks Swift formatting, lint, shell syntax and whitespace.
It also requires ripgrep. Use `scripts/format.sh` to apply the SwiftFormat rules.
