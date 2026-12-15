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
import GanglineMultiArray
import GanglineSequential
import MultiArray

func rejectMismatchedMutableView() {
    _ = MutableStorageView(shape: Shape<1>([2]), buffer: MultiArrayBuffer(repeating: 0, count: 1))
}

func checkMutableStorageReduction() {
    let source = Pull(from: [1, 2, 3, 4, 5, 6, 7])
    let scratchCount = ReduceAllStrategy.tree.scratchCount(for: source.shape.size)
    let scratch = MutableStorageView(
        shape: Shape<1>([scratchCount]), buffer: MultiArrayBuffer(repeating: 0, count: scratchCount)
    )
    let output = MutableStorageView(shape: Shape<0>([]), buffer: MultiArrayBuffer(repeating: 0, count: 1))
    source.reduceAll(0, +, into: output.sink, scratch: scratch, strategy: .tree, using: .sequential())
    precondition(output.source.produce(at: Index()) == 28)
}
