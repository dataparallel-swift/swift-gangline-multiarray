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

public extension Pull where
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major source that reads the buffer's current values.
    ///
    /// Reading the buffer cannot throw, even if the pipeline has a failure type.
    /// The source retains the buffer. Reads can run concurrently, and changes
    /// through any handle are visible to later reads. Synchronise reads that
    /// overlap a write to the same element.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the source.
    ///   - buffer: The initialised buffer to read.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, from buffer: MultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Pull shape size must equal MultiArrayBuffer count")
        let retained = RetainedMultiArrayBuffer(buffer)
        self.init(shape: shape) { index throws(Failure) in
            retained.value[shape.linearize(index)]
        }
    }
}

public extension Pull where
    Failure == Never,
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major source that reads the buffer's current values.
    ///
    /// The source retains the buffer. Reads can run concurrently, and changes
    /// through any handle are visible to later reads. Synchronise reads that
    /// overlap a write to the same element.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the source.
    ///   - buffer: The initialised buffer to read.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, from buffer: MultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Pull shape size must equal MultiArrayBuffer count")
        let retained = RetainedMultiArrayBuffer(buffer)
        self.init(shape: shape) { index in
            retained.value[shape.linearize(index)]
        }
    }
}
