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

import Gangline
import MultiArray

public extension MutableStorageView where
    Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a view that reads and replaces elements in the same buffer.
    ///
    /// Both endpoints retain the buffer and use row-major indexing.
    /// Synchronise access through any handle when a write overlaps another
    /// access to the same element. Wait for all writes to finish before reusing
    /// the buffer.
    ///
    /// - Parameters:
    ///   - shape: The dimensions shared by the source and sink.
    ///   - buffer: The initialised buffer to read and update.
    /// - Precondition: `shape.size` equals `buffer.count`.
    @inlinable
    init(shape: Shape<Rank>, buffer: MultiArrayBuffer<Element>) {
        self.init(
            source: Pull(shape: shape, from: buffer),
            sink: Push(shape: shape, into: buffer)
        )
    }
}
