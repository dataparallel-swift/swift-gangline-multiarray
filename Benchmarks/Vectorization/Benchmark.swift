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

import Foundation
import MultiArray

@main
struct VectorizationBenchmark {
    static func main() async {
        let arguments = CommandLine.arguments.dropFirst().compactMap(Int.init)
        let sizes = arguments.isEmpty ? [10000, 100_000, 1_000_000, 10_000_000] : arguments
        let repetitions = 9
        print("count,direct_median_ms,gangline_median_ms,ratio,endpoint_median_ms")
        for count in sizes {
            precondition(count >= 0)
            let input = MultiArray<Particle>(count: count) { index in
                Particle(id: Int64(index), position: Vector3(x: Float(index % 1024), y: 2, z: 3))
            }
            // Validate every field outside timing and warm both paths.
            let expected = directMove(input)
            let actual = await ganglineMove(input)
            let endpoints = endpointMove(input)
            let scoped = await scopedSeqMove(input)
            let synchronous = synchronousSeqMove(input)
            let parallel = await parMove(input)
            for index in 0 ..< count {
                precondition(synchronous[index].id == expected[index].id)
                precondition(synchronous[index].position.x == expected[index].position.x)
                precondition(synchronous[index].position.y == expected[index].position.y)
                precondition(synchronous[index].position.z == expected[index].position.z)
                precondition(parallel[index].id == expected[index].id)
                precondition(parallel[index].position.x == expected[index].position.x)
                precondition(parallel[index].position.y == expected[index].position.y)
                precondition(parallel[index].position.z == expected[index].position.z)
                precondition(scoped[index].id == expected[index].id)
                precondition(scoped[index].position.x == expected[index].position.x)
                precondition(scoped[index].position.y == expected[index].position.y)
                precondition(scoped[index].position.z == expected[index].position.z)
                precondition(endpoints[index].id == expected[index].id)
                precondition(endpoints[index].position.x == expected[index].position.x)
                precondition(endpoints[index].position.y == expected[index].position.y)
                precondition(endpoints[index].position.z == expected[index].position.z)
                precondition(actual[index].id == expected[index].id)
                precondition(actual[index].position.x == expected[index].position.x)
                precondition(actual[index].position.y == expected[index].position.y)
                precondition(actual[index].position.z == expected[index].position.z)
            }
            var direct: [Double] = []
            var gangline: [Double] = []
            var endpoint: [Double] = []
            for iteration in 0 ..< repetitions {
                // Rotate all three paths; consume and release outside timing.
                switch iteration % 3 {
                case 0:
                    direct.append(measureDirect(input))
                    await gangline.append(measureGangline(input))
                    endpoint.append(measureEndpoints(input))
                case 1:
                    await gangline.append(measureGangline(input))
                    endpoint.append(measureEndpoints(input))
                    direct.append(measureDirect(input))
                default:
                    endpoint.append(measureEndpoints(input))
                    direct.append(measureDirect(input))
                    await gangline.append(measureGangline(input))
                }
            }
            let d = direct.sorted()[repetitions / 2]
            let g = gangline.sorted()[repetitions / 2]
            print("\(count),\(d),\(g),\(g / d),\(endpoint.sorted()[repetitions / 2])")
        }
    }

    static func measureDirect(_ input: MultiArray<Particle>) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = directMove(input)
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        consume(result)
        return Double(elapsed) / 1_000_000
    }

    static func measureGangline(_ input: MultiArray<Particle>) async -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = await ganglineMove(input)
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        consume(result)
        return Double(elapsed) / 1_000_000
    }

    static func measureEndpoints(_ input: MultiArray<Particle>) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = endpointMove(input)
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        consume(result)
        return Double(elapsed) / 1_000_000
    }

    @inline(never)
    static func consume(_ result: MultiArray<Particle>) {
        precondition(result.isEmpty || result[0].position.x == 1)
        withExtendedLifetime(result) {}
    }
}
