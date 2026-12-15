// Copyright (c) 2026 The Gangline project authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import GanglineCore
import MultiArray

public extension MultiArray where
    Element: Sendable,
    Element.RawRepresentation: Sendable & PartialInitializationArrayData
{
    /// Creates an array by evaluating the source with the given backend.
    ///
    /// Elements are written directly into the array's storage. If execution
    /// fails, the initialiser destroys the elements already written after all
    /// started work finishes. The backend determines cancellation behaviour.
    ///
    /// - Parameters:
    ///   - source: The source to evaluate in row-major index space.
    ///   - backend: The execution backend. Its body failure type must match the source.
    ///   - context: Execution settings. Defaults to the backend's default context.
    /// - Throws: The error selected by the backend's error policy.
    @inlinable
    @inline(__always)
    init<let Rank: Int, Failure: Error, B: Backend>(
        _ source: Pull<Rank, Failure, Element>, using backend: B,
        with context: B.Context = B.defaultContext
    ) async throws(B.Failure) where B.BodyFailure == Failure {
        self = try await Self(unsafeUninitializedCapacity: source.shape.size) { buffer, initializedCount async throws(B.Failure) in
            let sink = Push<Rank, Failure, Element>(shape: source.shape, initializing: buffer)
            try await sink.drain(from: source, using: backend, with: context)
            initializedCount = source.shape.size
        }
    }

    /// Creates an array by evaluating the source synchronously.
    ///
    /// Elements are written directly into the array's storage. If execution
    /// fails, the initialiser destroys the elements already written after all
    /// started work finishes.
    ///
    /// - Parameters:
    ///   - source: The source to evaluate in row-major index space.
    ///   - backend: The execution backend. Its body failure type must match the source.
    ///   - context: Execution settings. Defaults to the backend's default context.
    /// - Throws: The error selected by the backend's error policy.
    @inlinable
    @inline(__always)
    init<let Rank: Int, Failure: Error, B: SynchronousBackend>(
        _ source: Pull<Rank, Failure, Element>, using backend: B,
        with context: B.Context = B.defaultContext
    ) throws(B.Failure) where B.BodyFailure == Failure {
        if B.Failure.self == Never.self {
            // Never has no values: this policy cannot throw, so a successful full
            // prefix is the only cleanup state. Avoid tracking and keep the
            // concrete producer visible through the prefix constructor for Seq.
            self = try Self(unsafeUninitializedCapacity: source.shape.size) { buffer, initializedCount throws(B.Failure) in
                let sink = Push<Rank, Failure, Element>(shape: source.shape, initializing: buffer)
                try sink.drain(from: source, using: backend, with: context)
                initializedCount = source.shape.size
            }
            return
        }
        self = try Self(
            unsafeUninitializedCapacity: source.shape.size,
            initializationOrder: .scattered
        ) { buffer, initializedCount throws(B.Failure) in
            let sink = Push<Rank, Failure, Element>(shape: source.shape, initializing: buffer)
            try sink.drain(from: source, using: backend, with: context)
            initializedCount = source.shape.size
        }
    }
}
