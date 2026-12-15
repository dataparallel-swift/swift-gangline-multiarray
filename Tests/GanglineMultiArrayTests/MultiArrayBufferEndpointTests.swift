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
private struct BufferRecord: Equatable, Sendable {
    var value: Int
    var square: Int
}

private enum BufferFailure: Error, Equatable { case stopped }

private final class BufferLifetime: Sendable {
    let destroyed = LockedTestState(0)
}

private final class BufferToken: Sendable {
    let value: Int
    let lifetime: BufferLifetime
    init(_ value: Int, lifetime: BufferLifetime) {
        self.value = value
        self.lifetime = lifetime
    }

    deinit { lifetime.destroyed.withLock { $0 += 1 } }
}

@Suite("MultiArrayBuffer endpoints")
struct MultiArrayBufferEndpointTests {
    @Test func liveStorageAndRankChanges() {
        let buffer = MultiArrayBuffer(repeating: 0, count: 6)
        let shaped = Pull(shape: Shape<2>([2, 3]), from: buffer)
        let flat = Push<1, Never, Int>(shape: Shape([6]), into: buffer)
        flat.consume(42, at: Index(5))
        #expect(shaped.produce(at: Index(1, 2)) == 42)
        #expect(buffer[5] == 42)
        buffer[1] = 17
        #expect(shaped.produce(at: Index(0, 1)) == 17)
    }

    @Test func sequentialAndMulticoreReplacement() async {
        let initial = BufferRecord(value: -1, square: -1)
        let buffer = MultiArrayBuffer(repeating: initial, count: 35)
        let shape = Shape<2>([5, 7])
        let sink = Push<2, Never, BufferRecord>(shape: shape, into: buffer)
        let source = Pull(shape: shape) { index in
            let value = shape.linearize(index)
            return BufferRecord(value: value, square: value * value)
        }
        let sequential: (Pull<2, Never, BufferRecord>, Seq<Never>, Void) -> Void = sink.drain
        sequential(source, Seq(), ())
        #expect((0 ..< 35).allSatisfy { buffer[$0] == BufferRecord(value: $0, square: $0 * $0) })
        let parallel: (Pull<2, Never, BufferRecord>, Par<Never>, Par<Never>.Context) async -> Void = sink.drain
        await parallel(
            source.map { BufferRecord(value: $0.value + 1, square: $0.square) },
            Par(),
            Par<Never>.Context(maximumTaskCount: 3)
        )
        let readback = Pull(shape: shape, from: buffer)
        let actual = await Array(readback, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 3))
        #expect(actual == (0 ..< 35).map { BufferRecord(value: $0 + 1, square: $0 * $0) })
    }

    @Test func scalarAndEmpty() async {
        let scalarBuffer = MultiArrayBuffer(repeating: 1, count: 1)
        let sink = Push<0, Never, Int>(shape: Shape([]), into: scalarBuffer)
        sink.consume(9, at: Index())
        #expect(Pull(shape: Shape<0>([]), from: scalarBuffer).produce(at: Index()) == 9)
        let empty = MultiArrayBuffer(repeating: 0, count: 0)
        let shape = Shape<2>([0, 3])
        let source = Pull(shape: shape, from: empty)
        let destination = Push<2, Never, Int>(shape: shape, into: empty)
        let drain: (Pull<2, Never, Int>, Par<Never>, Par<Never>.Context) async -> Void = destination.drain
        await drain(source, Par(), Par<Never>.Context(maximumTaskCount: 2))
        #expect(empty.count == 0)
    }

    @Test func explicitFailureTypes() throws {
        let buffer = MultiArrayBuffer(repeating: 0, count: 2)
        let source = Pull<1, BufferFailure, Int>(shape: Shape([2]), from: buffer)
        let sink = Push<1, BufferFailure, Int>(shape: Shape([2]), into: buffer)
        try sink.consume(7, at: Index(1))
        #expect(try source.produce(at: Index(1)) == 7)
    }

    @Test func reuseAfterTypedFailure() throws {
        let buffer = MultiArrayBuffer(repeating: -1, count: 8)
        let shape = Shape<1>([8])
        let sink = Push<1, BufferFailure, Int>(shape: shape, into: buffer)
        let failing = Pull<1, BufferFailure, Int>(shape: shape) { index throws(BufferFailure) in
            if index[0] == 3 {
                throw .stopped
            }
            return index[0]
        }
        let drain: (Pull<1, BufferFailure, Int>, Seq<BufferFailure>, Void) throws(BufferFailure) -> Void = sink.drain
        do {
            try drain(failing, Seq(), ())
            Issue.record("expected producer failure")
        } catch { #expect(error == .stopped) }
        #expect(buffer[0] == 0 && buffer[2] == 2 && buffer[3] == -1)
        let success = Pull<1, BufferFailure, Int>(shape: shape) { index throws(BufferFailure) in index[0] + 10 }
        try drain(success, Seq(), ())
        #expect((0 ..< 8).allSatisfy { buffer[$0] == $0 + 10 })
    }

    @Test(arguments: [true, false])
    func endpointsIndependentlyRetainOwner(dropPullFirst: Bool) {
        let lifetime = BufferLifetime()
        weak var owner: MultiArrayBuffer<Box<BufferToken>>?
        var source: Pull<1, Never, Box<BufferToken>>?
        var sink: Push<1, Never, Box<BufferToken>>?
        do {
            let buffer = MultiArrayBuffer(repeating: Box(BufferToken(1, lifetime: lifetime)), count: 1)
            owner = buffer
            source = Pull(shape: Shape([1]), from: buffer)
            sink = Push(shape: Shape([1]), into: buffer)
        }
        #expect(owner != nil)
        if dropPullFirst {
            source = nil
            #expect(owner != nil)
            sink?.consume(Box(BufferToken(2, lifetime: lifetime)), at: Index(0))
            #expect(lifetime.destroyed.withLock { $0 } == 1)
            sink = nil
            #expect(lifetime.destroyed.withLock { $0 } == 2)
        } else {
            sink = nil
            #expect(source?.produce(at: Index(0)).unbox.value == 1)
            source = nil
            #expect(lifetime.destroyed.withLock { $0 } == 1)
        }
        #expect(owner == nil)
    }

    @Test func endpointsCrossTaskBoundary() async {
        func makeEndpoints() -> (Pull<1, Never, Int>, Push<1, Never, Int>) {
            let buffer = MultiArrayBuffer(repeating: 0, count: 3)
            return (Pull(shape: Shape([3]), from: buffer), Push(shape: Shape([3]), into: buffer))
        }
        let (source, sink) = makeEndpoints()
        // Join before reading: access to the shared index never overlaps.
        await Task.detached { sink.consume(77, at: Index(2)) }.value
        #expect(source.produce(at: Index(2)) == 77)
    }
}
