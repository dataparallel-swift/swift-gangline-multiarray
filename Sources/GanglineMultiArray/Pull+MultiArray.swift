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
    /// Creates a row-major source from a snapshot of the array.
    ///
    /// Reading the array cannot throw, even if the pipeline has a failure type.
    /// The source keeps the array's current value alive. Mutating another copy
    /// of the array leaves the source's values unchanged.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the source.
    ///   - source: The array to read.
    /// - Precondition: `shape.size` equals `source.count`.
    @inlinable
    init(shape: Shape<Rank>, from source: MultiArray<Element>) {
        precondition(
            source.count == shape.size,
            "Pull.init(shape:from:) requires collection count (\(source.count)) " +
                "to equal shape element count (\(shape.size))"
        )
        self.init(shape: shape) { index throws(Failure) in
            source[shape.linearize(index)]
        }
    }
}

public extension Pull where Failure == Never, Element: Sendable & Generic,
    Element.RawRepresentation: Sendable & ArrayData
{
    /// Creates a row-major source from a snapshot of the array.
    ///
    /// The source keeps the array's current value alive. Mutating another copy
    /// of the array leaves the source's values unchanged.
    ///
    /// - Parameters:
    ///   - shape: The dimensions of the source.
    ///   - source: The array to read.
    /// - Precondition: `shape.size` equals `source.count`.
    @inlinable
    init(shape: Shape<Rank>, from source: MultiArray<Element>) {
        precondition(source.count == shape.size, "Pull shape size must equal MultiArray count")
        self.init(shape: shape) { index in
            source[shape.linearize(index)]
        }
    }
}
