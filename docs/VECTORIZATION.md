# Sequential vectorisation comparison

The fixture reproduces the nested `Vector3`/`Particle` model and `moved(dx: 1)`
transform from MultiArray's `Snippets/Vectorization.swift`. Public represented
fields allow generated representation conversions to inline across modules.

## Reproducing the experiment

Use the authoritative Noble Linux environment through these entry points:

```sh
scripts/check-vectorization.sh
scripts/run-benchmark.sh
# Optional explicit particle counts:
scripts/run-benchmark.sh 10000 100000 1000000
# Require the ergonomic Seq path to preserve the vector loop:
scripts/check-vectorization.sh --require-gangline
# Independent Par gate (currently fails):
scripts/check-vectorization.sh --require-par
```

The IR script builds the dependencies and emits optimized external-client IR for
`Benchmarks/Vectorization/Fixture.swift`. It saves the complete IR and extracted
function groups under the SwiftPM scratch directory's `vectorization/` folder
(default `.build/vectorization/`; isolated per toolchain/check with the dispatcher). It supports both SwiftPM's module
and macro-plugin output layouts. It uses only shell, awk, sed, and grep because
the Swift image does not provide ripgrep or Python.

The default check requires a vectorized direct baseline and reports the other
paths. The explicit `--require-gangline` gate fails if `ganglineMove` lacks the
vector loop; a successful default comparison is not a claim of Seq parity.

## Paths and interpretation

- `directMove`: direct MultiArray map, allocating and initializing its result.
- `ganglineMove`: retained Pull, lazy map, and direct materialization using Seq.
- `synchronousSeqMove`: the public nonthrowing materializer called synchronously;
  validated and checked in IR, outside the timing columns.
- `endpointMove`: the same Pull/map/Push endpoints in a synchronous visible loop.
  This isolates endpoint inlining and does not execute Seq.
- `scopedSeqMove`: constructs the source inside the async initialization body,
  then drains through Seq. It tests whether moving that construction alone
  restores specialization; it is validated but not included in timing columns.

## Specialization boundary

The migrated adapter uses Gangline's value backend selectors and policy-selected
errors, public storage views and MultiArray's synchronous scattered
constructor. Each materialization entry point
is visible and forced inline, so the concrete producer can reach the backend loop.
There is no forwarding library materialization helper or metatype selector.
The async fixture uses an always-inlined generic `B: Backend` wrapper with an
explicit `Seq<Never>()` value so it must select the async initializer. Otherwise
the new general synchronous overload could silently replace that acceptance path.

The async `ganglineMove` remains the timing/IR comparison with the original
experiment. `synchronousSeqMove` separately checks direct materialization from a
synchronous caller. The strict Seq gate requires vector loops in both paths.
The scoped control retains a function-valued drain boundary, now with its native
synchronous function type, inside an explicitly async construction body.

The synchronous initializer selects the prefix constructor when its total error
policy is `Never`; fallible policies use explicit `.scattered` construction.
Sending all policies through the new scattered constructor regressed the
nonthrowing synchronous fixture to width zero on Swift 6.4. The type-selected
nonthrowing branch restores width four without exposing another overload or
changing arbitrary-order failure cleanup. The comparison occurs once at the
initializer boundary and folds for the concrete tested policy.

Earlier experiments required both the old helper and entry point to
inline, together with upstream async initializer visibility; exposing the
allocation owner's method bodies was unnecessary. Those experiments describe
the earlier API shape. The current overloads contain the initialization directly.
Arbitrary pipelines, throwing producers, other ranks and toolchains still require
their own code-generation evidence.

The IR script checks matching load/add/store widths inside a `vector.body`,
excluding field SLP. It includes specialized pipeline helpers in each backend group;
revisit its symbol filters when the fixture or compiler changes. A successful
strict gate proves vector-loop preservation for this fixture, not timing parity.

## Par boundary

The Seq fix does not restore vectorisation for `parMove`, which uses the same
Pull/map/materialization with `Par<Never>.Context(maximumTaskCount: 4)`. Par's child-task
chunk loop still invokes its captured body through an indirect function pointer;
no matching vector float load/add/store loop is emitted. The independent Par gate tracks this behaviour.

The script emits async Seq/control, synchronous Seq, and Par fixtures separately
with compilation flags, so shared helper filters cannot credit one materializer
with another's vector loop. The synchronous emission and extracted helpers are
`sync-fixture.ll` and `synchronousSeqMove.ll`.
The Par IR and extracted helpers are in `par-fixture.ll` and `parMove.ll`.
`--require-par` exits 1 for this remaining gap; the Seq strict gate still passes.
The executable checks every Par result field outside timing, including empty and
uneven four-chunk domains. Its timing columns continue to measure direct, Seq
and synchronous endpoints; they do not report Par throughput.

## Timing method

The executable generates deterministic particles with Int64 identifiers and
Float coordinates, validates every output field against the direct result, and
warms all paths. Explicit counts may include zero; use
`0 1 3 4 7 15 16 17 31 32 33 127 1025` to check empty and vector-tail cases. It reports nine-run medians for 10 thousand through 10 million
particles by default. Execution order rotates among the three timed paths.

Each timed interval includes transformation, result allocation/initialization,
and async execution overhead for the Seq path. Input creation, correctness
checks, result consumption and result destruction are outside the interval.
An opaque non-inlined consumer keeps results observable. Measurements are local
observations, with no portable ratio threshold. The synchronous control is a
diagnostic rather than an alternate implementation of Seq.
