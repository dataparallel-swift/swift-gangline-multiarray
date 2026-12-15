# Core Architecture

`GanglineMultiArray` is an integration layer: it depends on `Gangline` and
`MultiArray`, while neither core library depends on the other. Sequential and
multicore executors are test dependencies so clients can select their own
backend. The initial public integration comprises retained snapshot Pull sources,
initializing Push sinks, and a direct materialization terminal. Usage and
initialization contracts live in the [module guide](../Sources/GanglineMultiArray/GanglineMultiArray.docc/GanglineMultiArray.md).

The intended integration has three storage roles:

- `MultiArray` owns value-semantic, copy-on-write materialized results.
- `UnsafeUninitializedMultiArrayBuffer` provides initialization-only access
  during construction; the constructor owns partial-initialization cleanup.
- `MultiArrayBuffer` is a fixed-count reference owner for reusable initialized
  scratch and output. Shaped endpoints must retain that owner and validate that
  shape size equals count. Concurrent writes require disjoint indices and
  external synchronization between launches.

The shared buffer relies on callers to coordinate overlapping access. Any
unchecked sendability promise belongs beside the code that retains its owner
and documents the concurrency invariant.

Buffer endpoints capture an immutable `RetainedMultiArrayBuffer` wrapper.
The wrapper retains the fixed-count owner and localizes unchecked sendability;
it adds no allocation, CoW step or synchronization. Separate endpoints may
retain the same owner independently, so the paired-view abstraction can remain
a separate composition layer. Element and raw-representation sendability are
required by both endpoint factories. Usage contracts are in the
[buffer guide](../Sources/GanglineMultiArray/GanglineMultiArray.docc/MultiArrayBuffer.md).

Gangline's public `MutableStorageView` pairs `Pull` and `Push` endpoints over
identical shapes and the same initialized logical storage. This adapter's
composition layer supplies owner retention over `MultiArrayBuffer` and maps
shaped indices to linear buffer offsets. Gangline's `Pull.reduceAll` takes
caller-supplied scratch and scalar output. The adapter supplies the endpoints
that let it use MultiArray storage.

The public factory composes retained Pull and Push endpoints capturing the same
owner, with no extra allocation or unchecked-sendability boundary. Multi-field
scratch and scalar output use the macro-derived SoA representation directly.
The [buffer guide](../Sources/GanglineMultiArray/GanglineMultiArray.docc/MultiArrayBuffer.md)
owns usage, aliasing and reuse contracts.
Development setup and module imports are in [README](../README.md).

The snapshot source captures the collection value, retaining its CoW owner.
The initializing sink captures only the constructor's temporary storage view;
the constructor owns allocation and partial-initialization cleanup. The terminal
publishes the full count only after the backend completion barrier. It uses the
final allocation directly without an AoS staging buffer or final relocation.
No adapter unchecked Sendable wrapper is needed for these roles. Backend values
select static execution and error policies; runtime state remains in the context.
Async materialization propagates the selected `B.Failure` and requires
`B.BodyFailure` to match the producer.

Synchronous materialisation with a fallible policy uses MultiArray’s explicit
`.scattered` construction order, so generic synchronous executors may initialize disjoint slots out of
order and throw without requiring a fabricated prefix. The constructor owns the
same exact per-slot cleanup machinery as async materialization; the terminal
publishes the full count only after drain returns. Trivial representations omit
tracking flags. A `Never` execution-failure policy takes the prefix constructor
instead: it cannot throw, so only the full successful prefix can be published.
This removes unnecessary tracking for boxed records and preserves the Seq
vector loop. Testing a separate constrained initializer caused overload-selection
problems for backend-only errors; the type-selected branch lives inside the one
synchronous overload. Both paths write final SoA storage directly, with allocation and
cleanup ownership remaining in MultiArray. MultiArray 3.1.0 introduced this constructor.

The materialization terminals force their entry points to inline so the concrete
producer can reach Seq's loop. This also requires
MultiArray's async initializer body to be visible across modules. No specialized
backend API or intermediate storage is needed. The compiler and workload boundary,
code-generation evidence and rejected variants are in
[VECTORIZATION](VECTORIZATION.md).
