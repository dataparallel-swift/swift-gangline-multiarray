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
    name: "GanglineMultiArrayConsumer",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(name: "swift-gangline-multiarray", path: "../.."),
        gangline,
        multiarray,
    ],
    targets: [
        .executableTarget(
            name: "Consumer",
            dependencies: [
                .product(name: "GanglineMultiArray", package: "swift-gangline-multiarray"),
                .product(name: "Gangline", package: "swift-gangline"),
                .product(name: "GanglineSequential", package: "swift-gangline"),
                .product(name: "MultiArray", package: "swift-multiarray"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
