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

if CommandLine.arguments.contains("mismatch-pull") {
    _ = Pull<1, Never, Int>(shape: Shape([2]), from: MultiArray([1]))
    print("mismatched Pull was accepted")
}

if CommandLine.arguments.contains("mismatch-push") {
    _ = MultiArray<Int>(unsafeUninitializedCapacity: 1) { buffer, count in
        _ = Push<1, Never, Int>(shape: Shape([2]), initializing: buffer)
        count = 0
    }
    print("mismatched Push was accepted")
}

if CommandLine.arguments.contains("mismatch-buffer-pull") {
    _ = Pull<1, Never, Int>(shape: Shape([2]), from: MultiArrayBuffer(repeating: 0, count: 1))
    print("mismatched buffer Pull was accepted")
}

if CommandLine.arguments.contains("mismatch-buffer-push") {
    _ = Push<1, Never, Int>(shape: Shape([2]), into: MultiArrayBuffer(repeating: 0, count: 1))
    print("mismatched buffer Push was accepted")
}

if CommandLine.arguments.contains("mismatch-view") {
    rejectMismatchedMutableView()
    print("mismatched mutable view was accepted")
}

/// A synchronous caller must resolve the nonthrowing initializer without await.
func materializeSynchronously(_ source: Pull<1, Never, Int>) -> MultiArray<Int> {
    MultiArray(source.map { $0 * 2 }, using: .sequential())
}

/// A generic async-only scope must retain the async constructor for Seq too.
func materializeAsynchronously<B: Backend>(
    _ source: Pull<1, Never, Int>, using backend: B
) async -> MultiArray<Int> where B.BodyFailure == Never, B.Failure == Never {
    await MultiArray(source, using: backend)
}

enum ConsumerFailure: Error, Equatable { case stopped }

func checkTypedMaterialization() throws(ConsumerFailure) {
    let source = Pull<1, ConsumerFailure, Int>(shape: Shape([2])) { index throws(ConsumerFailure) in
        if index[0] == 1 {
            throw .stopped
        }
        return index[0]
    }
    _ = try MultiArray(source, using: .sequential())
}

do {
    try checkTypedMaterialization()
    preconditionFailure("expected typed producer failure")
} catch {
    precondition(error == .stopped)
}

let source = Pull(shape: Shape<1>([3]), from: MultiArray([1, 2, 3]))
let result = materializeSynchronously(source)
precondition(Array(result) == [2, 4, 6])
let asyncResult = await materializeAsynchronously(source, using: Seq<Never>())
precondition(Array(asyncResult) == [1, 2, 3])
let buffer = MultiArrayBuffer(repeating: 0, count: 3)
let sink = Push<1, Never, Int>(shape: source.shape, into: buffer)
let drain: (Pull<1, Never, Int>, Seq<Never>, Void) -> Void = sink.drain
drain(source, Seq(), ())
let readback = Pull(shape: source.shape, from: buffer)
let readbackValues = Array(readback, using: .sequential())
precondition(readbackValues == [1, 2, 3])
checkMutableStorageReduction()
print("GanglineMultiArray external pipeline passed")
