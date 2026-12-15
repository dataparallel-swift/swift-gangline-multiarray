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

public extension Push where
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major sink that initialises elements in an unsafe buffer.
    ///
    /// The sink borrows storage from the enclosing `MultiArray` initialiser.
    /// Keep the sink within that initialiser's closure and wait for all writes
    /// before the closure returns or throws. You can initialise different
    /// elements concurrently. For full construction, initialise each element
    /// exactly once and report the full count after all writes finish.
    /// Follow the enclosing initialiser's rules for reporting a partial result.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the sink.
    ///   - buffer: The uninitialised buffer provided by the array initialiser.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, initializing buffer: UnsafeUninitializedMultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Push shape size must equal MultiArray buffer count")
        self.init(shape: shape) { index, element throws(Failure) in
            buffer.initializeElement(at: shape.linearize(index), to: element)
        }
    }
}

public extension Push where
    Failure == Never,
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major sink that initialises elements in an unsafe buffer.
    ///
    /// The sink borrows storage from the enclosing `MultiArray` initialiser.
    /// Keep the sink within that initialiser's closure and wait for all writes
    /// before the closure returns or throws. You can initialise different
    /// elements concurrently. For full construction, initialise each element
    /// exactly once and report the full count after all writes finish.
    /// Follow the enclosing initialiser's rules for reporting a partial result.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the sink.
    ///   - buffer: The uninitialised buffer provided by the array initialiser.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, initializing buffer: UnsafeUninitializedMultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Push shape size must equal MultiArray buffer count")
        self.init(shape: shape) { index, element in
            buffer.initializeElement(at: shape.linearize(index), to: element)
        }
    }
}
