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
import GanglineMulticore
import GanglineSequential
import MultiArray
import Testing

@Generic
private struct Sample: Equatable, Sendable {
    var value: Int
    var square: Int
}

@Suite("Package scaffold")
struct ScaffoldTests {
    @Test func dependenciesExecuteWithBothBackends() async {
        let shape = Shape<2>([4, 8])
        let source = Pull(shape: shape) { index in
            let value = shape.linearize(index)
            return Sample(value: value, square: value * value)
        }

        let sequential = Array(source, using: .sequential())
        let multicore = await Array(
            source,
            using: .parallel(),
            with: Par<Never>.Context(maximumTaskCount: 2)
        )
        let stored = MultiArray(multicore)
        let expected = (0 ..< shape.size).map { Sample(value: $0, square: $0 * $0) }

        #expect(sequential == expected)
        #expect(Array(stored) == expected)
    }
}
