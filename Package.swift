// swift-tools-version: 6.2

import Foundation
import PackageDescription

let environment = ProcessInfo.processInfo.environment
let gangline: Package.Dependency = if let path = environment["GANGLINE_PATH"] {
    .package(name: "swift-gangline", path: path)
} else {
    .package(url: "https://github.com/dataparallel-swift/swift-gangline.git", .upToNextMinor(from: "0.1.0"))
}

let multiarray: Package.Dependency = if let path = environment["MULTIARRAY_PATH"] {
    .package(name: "swift-multiarray", path: path)
} else {
    .package(url: "https://github.com/dataparallel-swift/swift-multiarray.git", from: "3.1.0")
}

let package = Package(
    name: "swift-gangline-multiarray",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "GanglineMultiArray", targets: ["GanglineMultiArray"]),
    ],
    dependencies: [
        gangline,
        multiarray,
    ],
    targets: [
        .target(
            name: "GanglineMultiArray",
            dependencies: [
                .product(name: "Gangline", package: "swift-gangline"),
                .product(name: "GanglineCore", package: "swift-gangline"),
                .product(name: "MultiArray", package: "swift-multiarray"),
            ]
        ),
        .executableTarget(
            name: "VectorizationBenchmark",
            dependencies: [
                "GanglineMultiArray",
                .product(name: "GanglineSequential", package: "swift-gangline"),
                .product(name: "GanglineMulticore", package: "swift-gangline"),
            ],
            path: "Benchmarks/Vectorization"
        ),
        .testTarget(
            name: "GanglineMultiArrayTests",
            dependencies: [
                "GanglineMultiArray",
                .product(name: "Gangline", package: "swift-gangline"),
                .product(name: "MultiArray", package: "swift-multiarray"),
                .product(name: "GanglineSequential", package: "swift-gangline"),
                .product(name: "GanglineMulticore", package: "swift-gangline"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
