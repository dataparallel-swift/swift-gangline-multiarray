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
    /// Creates a row-major sink that replaces elements in an initialised buffer.
    ///
    /// The sink retains the buffer and updates the storage shared by all
    /// handles. Concurrent writes to different elements are allowed.
    /// Synchronise access whenever a write overlaps a read or write to the
    /// same element. Wait for writes to finish before reusing the buffer.
    /// If a drain throws, any replacements already made remain visible.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the sink.
    ///   - buffer: The initialised buffer to update.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, into buffer: MultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Push shape size must equal MultiArrayBuffer count")
        let retained = RetainedMultiArrayBuffer(buffer)
        self.init(shape: shape) { index, element throws(Failure) in
            retained.value[shape.linearize(index)] = element
        }
    }
}

public extension Push where
    Failure == Never,
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major sink that replaces elements in an initialised buffer.
    ///
    /// The sink retains the buffer and updates the storage shared by all
    /// handles. Concurrent writes to different elements are allowed.
    /// Synchronise access whenever a write overlaps a read or write to the
    /// same element. Wait for writes to finish before reusing the buffer.
    /// If a drain throws, any replacements already made remain visible.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the sink.
    ///   - buffer: The initialised buffer to update.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, into buffer: MultiArrayBuffer<Element>) {
        precondition(buffer.count == shape.size, "Push shape size must equal MultiArrayBuffer count")
        let retained = RetainedMultiArrayBuffer(buffer)
        self.init(shape: shape) { index, element in
            retained.value[shape.linearize(index)] = element
        }
    }
}
