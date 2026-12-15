# Reusing initialised buffer storage

Read and replace elements in a fixed-size `MultiArrayBuffer`.

## Share a buffer between a source and sink

A buffer source reads the current value at each index, and a buffer sink
replaces that value in place. Both retain the buffer independently. The
shape must contain exactly as many elements as the buffer, and indices use
row-major order.

```swift
import Gangline
import GanglineMultiArray
import MultiArray

let buffer = MultiArrayBuffer(repeating: 0, count: 6)
let shape = Shape(2, 3)
let source = Pull(shape: shape, from: buffer)
let sink = Push<2, Never, Int>(shape: shape, into: buffer)

let index = Index(1, 2)
sink.consume(42, at: index)
// source.produce(at: index) == 42
// buffer[5] == 42
```

You can read the same element concurrently or write to different elements
concurrently. Synchronise overlapping accesses to the same element whenever
one access is a write. This also applies to direct access through the buffer.
Wait for all writes to finish before reading the result or reusing the buffer.
If a drain throws, any replacements already made remain visible and the
buffer stays fully initialised.

## Reuse scratch storage for reductions

`MutableStorageView(shape:buffer:)` gives you a source and sink over the same
buffer. Use it to supply scratch storage to Gangline's `reduceAll` operation.

```swift
import Gangline
import GanglineMultiArray
import GanglineSequential
import MultiArray

let input = Pull(from: [1, 2, 3, 4, 5, 6, 7])
let strategy = ReduceAllStrategy.tree
let count = strategy.scratchCount(for: input.shape.size)
let scratchBuffer = MultiArrayBuffer(repeating: 0, count: count)
let outputBuffer = MultiArrayBuffer(repeating: 0, count: 1)
let scratch = MutableStorageView(shape: Shape(count), buffer: scratchBuffer)
let output = MutableStorageView(shape: Shape(), buffer: outputBuffer)

input.reduceAll(0, { $0 + $1 }, into: output.sink, scratch: scratch, strategy: strategy, using: .sequential())
// output.source.produce(at: Index()) == 28
```

Keep input, scratch and output in separate storage. Use the strategy to
calculate the scratch size and allocate one element for the scalar result.
Scratch can hold partial updates after a failure. You can reuse it once the
reduction returns or throws.

Run only one reduction at a time when reductions share scratch or output.
An actor can start another operation while a reduction is suspended at
`await`. Track whether the workspace is in use if you keep it in an actor.
