# Gangline + MultiArray

Gangline MultiArray connects [Gangline](https://github.com/dataparallel-swift/swift-gangline)
pipelines to [MultiArray](https://github.com/dataparallel-swift/swift-multiarray)
storage. Read a value snapshot, write into a reusable buffer, or evaluate a
pipeline directly into a new struct-of-arrays allocation.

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

See the [usage guide](Sources/GanglineMultiArray/GanglineMultiArray.docc/GanglineMultiArray.md)
for materialisation and the
[buffer guide](Sources/GanglineMultiArray/GanglineMultiArray.docc/MultiArrayBuffer.md)
for shared storage and reductions.

## Get started

Requires Swift 6.2 or later on Linux or macOS 26 or later.

Add this dependency to your `Package.swift`:

```swift
.package(url: "https://github.com/dataparallel-swift/swift-gangline-multiarray.git", from: "0.1.0")
```

Add the `GanglineMultiArray` product to your target. The example above also
uses the `Gangline`, `GanglineSequential` and `MultiArray` products. See the
[external consumer manifest](Tests/ExternalConsumers/Package.swift) for
the target dependencies and the upstream package URLs.

## Development

On a supported macOS or Linux toolchain, use `swift build` and `swift test` for
a native build and test run.

Linux is the authoritative environment. On macOS, the Linux scripts use Podman.
To test local dependency changes, set `GANGLINE_PATH` or `MULTIARRAY_PATH`
to an absolute checkout path. The Linux container mounts any supplied
checkouts read-only.

```sh
scripts/check-linux.sh tests consumers
scripts/check-linux.sh --configuration debug tests consumers
scripts/check-linux.sh docs codegen benchmarks
```

Build and serve the DocC API reference and guides locally:

```sh
scripts/build-docs --serve
```

See the [validation guide](docs/VALIDATION.md) for toolchain options and checks.

## Contributing

See the [contribution guide](CONTRIBUTING.md) and
[security policy](SECURITY.md).

Available under the [Apache License 2.0](LICENSE).
