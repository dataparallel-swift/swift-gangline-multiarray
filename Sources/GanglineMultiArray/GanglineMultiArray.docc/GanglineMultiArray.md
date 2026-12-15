# ``GanglineMultiArray``

Evaluate Gangline pipelines using MultiArray storage.

## Read and materialise an array

Create a `Pull` from your input array and give it a shape whose size matches
the number of elements. Evaluate the pipeline with a backend to create a new
`MultiArray`.

```swift
import Gangline
import GanglineMultiArray
import GanglineSequential
import MultiArray

let values = MultiArray([1, 2, 3, 4])
let source = Pull(shape: Shape(2, 2), from: values)
let doubled = MultiArray(source.map { $0 * 2 }, using: .sequential())
// Array(doubled) == [2, 4, 6, 8]
```

The source holds a snapshot of the array at the time you create it.
The shape maps its elements in row-major order. For `Shape(2, 2)`, the
second row starts at `Index(1, 0)`, which reads the third element.

With a synchronous backend, use `try` if the pipeline can fail. For example,
`try MultiArray(throwingSource, using: .sequential())` evaluates a throwing source
without suspension. Use `await` with an asynchronous backend. The backend
determines the thrown error type and cancellation behaviour. If execution
fails, the initialiser destroys the elements already written once all started
work has finished.

The element and its raw representation must conform to `Sendable`.
Creating an array directly from a pipeline also requires the representation
to support `PartialInitializationArrayData`.

## Reuse a buffer

Use a `MultiArrayBuffer` when you want writes to remain visible through
existing handles. See <doc:MultiArrayBuffer> for live reads, replacement
writes and reusable reduction scratch.

## Write into uninitialised storage

For explicit control over construction, use `Push(shape:initializing:)`
with the buffer provided by a `MultiArray` unsafe initialiser. Keep the
sink inside the initialiser's closure and wait for every write before the
closure completes. To fill the buffer, write each element exactly once, then
set the initialised count from the enclosing closure after all writes finish.

For throwing work that can write out of order, use the async initialiser or
the synchronous initialiser with `initializationOrder: .scattered`. Both can
clean up elements written in any order. If you use the synchronous prefix
initialiser, report the initialised prefix even when the closure throws.

## Topics

### Guides

- <doc:MultiArrayBuffer>

### API

- ``GanglineCore/Pull``
- ``GanglineCore/Push``
- ``MultiArray/MultiArray``
- ``Gangline/MutableStorageView``
