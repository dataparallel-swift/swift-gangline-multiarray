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
private struct Record: Equatable, Sendable {
    var value: Int
    var square: Int
}

private enum ProducerFailure: Error, Equatable { case stopped }

private final class LifetimeCounts: Sendable {
    let counts = LockedTestState((created: 0, destroyed: 0))
}

private final class Token: Sendable {
    let value: Int
    let lifetime: LifetimeCounts
    init(_ value: Int, lifetime: LifetimeCounts) {
        self.value = value
        self.lifetime = lifetime
        lifetime.counts.withLock { $0.created += 1 }
    }

    deinit { lifetime.counts.withLock { $0.destroyed += 1 } }
}

private enum TestBackendFailure: Error, Equatable { case stopped }

private struct ScatteredFailingBackend<Errors: ExecutionErrorPolicy>: SynchronousBackend
    where Errors.BackendFailure == TestBackendFailure
{
    static func parallelFor<let Rank: Int>(
        _: Shape<Rank>, with _: borrowing Void,
        _ body: @Sendable @escaping (Index<Rank>) throws(BodyFailure) -> Void
    ) throws(Failure) {
        // A joined failure after two non-prefix writes tests scattered cleanup.
        for offset in [6, 2] {
            var index = Index<Rank>(repeating: 0)
            index[0] = offset
            do { try body(index) } catch { throw Errors.body(error) }
        }
        throw Errors.backend(.stopped)
    }
}

/// Keep the witness generic: concrete Never rank-generic witnesses crash
/// SILGen reabstraction on Swift 6.3 (also documented by Gangline).
private struct ReverseBackend<E: Error>: SynchronousBackend {
    typealias Errors = BodyErrors<E>

    static func parallelFor<let Rank: Int>(
        _ shape: Shape<Rank>, with _: borrowing Void,
        _ body: @Sendable @escaping (Index<Rank>) throws(E) -> Void
    ) throws(E) {
        for offset in (0 ..< shape.size).reversed() {
            try body(shape.delinearize(offset))
        }
    }
}

private func materializeAsynchronously<let Rank: Int, E: Generic & Sendable, F: Error, B: Backend>(
    _ source: Pull<Rank, F, E>, using backend: B
) async throws(B.Failure) -> MultiArray<E>
    where E.RawRepresentation: Sendable & PartialInitializationArrayData, B.BodyFailure == F
{
    try await MultiArray(source, using: backend)
}

@Suite("MultiArray endpoints")
struct MultiArrayEndpointTests {
    @Test(arguments: [0, 1, 35])
    func synchronousMaterializationReleasesBoxedFields(count: Int) {
        let lifetime = LifetimeCounts()
        do {
            let source = Pull(shape: Shape<2>([1, count])) { Box(Token($0[1], lifetime: lifetime)) }
            // A synchronous caller and reversed traversal exercise the final-storage
            // constructor independently of Seq's prefix-ordered implementation.
            let result = MultiArray(source, using: ReverseBackend<Never>())
            #expect(result.count == count)
            #expect((0 ..< count).allSatisfy { result[$0].unbox.value == $0 })
            #expect(lifetime.counts.withLock { $0.created == count && $0.destroyed == 0 })
        }
        #expect(lifetime.counts.withLock { $0.created == count && $0.destroyed == count })
    }

    @Test func retainedSnapshot() {
        var original = MultiArray([1, 2, 3, 4])
        let source = Pull(shape: Shape<2>([2, 2]), from: original)
        original[0] = 99
        #expect(source.produce(at: Index(0, 0)) == 1)
        #expect(original[0] == 99)
        #expect(Array(source, using: .sequential()) == [1, 2, 3, 4])
    }

    @Test func ownerSurvivesScope() {
        func makeSource() -> Pull<1, Never, Int> {
            Pull(shape: Shape([3]), from: MultiArray([5, 6, 7]))
        }
        #expect(makeSource().produce(at: Index(2)) == 7)
    }

    @Test func shapedRoundTrips() async {
        let values = (0 ..< 35).map { Record(value: $0, square: $0 * $0) }
        let source = Pull(shape: Shape<2>([5, 7]), from: MultiArray(values))
        let seq = MultiArray(source, using: .sequential())
        let par = await MultiArray(source, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 3))
        #expect(Array(seq) == values)
        #expect(Array(par) == values)
        let flat = Pull(shape: Shape<1>([35]), from: par)
        #expect(Array(flat, using: .sequential()) == values)
    }

    @Test func scalarAndEmpty() {
        let scalar = Pull(shape: Shape<0>([]), from: MultiArray([42]))
        #expect(Array(MultiArray(scalar, using: .sequential())) == [42])
        let empty = Pull(shape: Shape<2>([3, 0]), from: MultiArray<Int>([]))
        #expect(MultiArray(empty, using: .sequential()).count == 0)
    }

    @Test func explicitFailureType() throws {
        let source = Pull<1, ProducerFailure, Int>(shape: Shape([2]), from: MultiArray([8, 9]))
        #expect(try source.produce(at: Index(1)) == 9)
    }

    @Test func typedProducerFailure() {
        let source = Pull<1, ProducerFailure, Int>(shape: Shape([7])) { index throws(ProducerFailure) in
            if index[0] == 3 {
                throw .stopped
            }
            return index[0]
        }
        do {
            _ = try MultiArray(source, using: .sequential())
            Issue.record("expected typed producer failure")
        } catch {
            #expect(error == .stopped)
        }
    }

    @Test func asyncInterfaceOfSynchronousBackendPreservesFailureAndCleanup() async {
        let lifetime = LifetimeCounts()
        let source = Pull<1, ProducerFailure, Box<Token>>(shape: Shape([8])) { index throws(ProducerFailure) in
            if index[0] == 3 {
                throw .stopped
            }
            return Box(Token(index[0], lifetime: lifetime))
        }
        do {
            _ = try await materializeAsynchronously(source, using: Seq<ProducerFailure>())
            Issue.record("expected producer failure through the async interface")
        } catch { #expect(error == .stopped) }
        #expect(lifetime.counts.withLock { $0.created == 3 && $0.destroyed == 3 })
    }

    @Test func initializingSink() {
        let result = MultiArray<Int>(unsafeUninitializedCapacity: 6) { buffer, count in
            let shape = Shape<2>([2, 3])
            let source = Pull(shape: shape) { shape.linearize($0) + 10 }
            let sink = Push<2, Never, Int>(shape: shape, initializing: buffer)
            let drain: (Pull<2, Never, Int>, Seq<Never>, Void) -> Void = sink.drain
            drain(source, Seq(), ())
            count = 6
        }
        #expect(Array(result) == [10, 11, 12, 13, 14, 15])
    }

    @Test func boxedSnapshotAndRelease() async {
        let lifetime = LifetimeCounts()
        do {
            let values = MultiArray<Box<Token>>(count: 4) { Box(Token($0, lifetime: lifetime)) }
            let source = Pull(shape: Shape<1>([4]), from: values)
            let result = await MultiArray(source, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 2))
            #expect(result[3].unbox.value == 3)
            #expect(lifetime.counts.withLock { $0.destroyed } == 0)
        }
        #expect(lifetime.counts.withLock { $0.created == 4 && $0.destroyed == 4 })
    }

    @Test func scatteredBackendFailureCleansReferences() {
        let lifetime = LifetimeCounts()
        let source = Pull(shape: Shape<1>([8])) { Box(Token($0[0], lifetime: lifetime)) }
        do {
            _ = try MultiArray(source, using: ScatteredFailingBackend<BackendErrors<TestBackendFailure>>())
            Issue.record("expected backend failure")
        } catch {
            #expect(error == .stopped)
        }
        #expect(lifetime.counts.withLock { $0.created == 2 && $0.destroyed == 2 })
    }

    @Test func producerFailureCleansReferences() {
        let lifetime = LifetimeCounts()
        let source = Pull<1, ProducerFailure, Box<Token>>(shape: Shape([8])) { index throws(ProducerFailure) in
            if index[0] == 3 {
                throw .stopped
            }
            return Box(Token(index[0], lifetime: lifetime))
        }
        do {
            _ = try MultiArray(source, using: .sequential())
            Issue.record("expected producer failure")
        } catch { #expect(error == .stopped) }
        #expect(lifetime.counts.withLock { $0.created == 3 && $0.destroyed == 3 })
    }

    @Test(arguments: [true, false])
    func preservesFailureOrigin(bodyFails: Bool) {
        let source = Pull<1, ProducerFailure, Int>(shape: Shape([8])) { index throws(ProducerFailure) in
            if bodyFails {
                throw .stopped
            }
            return index[0]
        }
        do {
            _ = try MultiArray(source, using: ScatteredFailingBackend<CombinedErrors<ProducerFailure, TestBackendFailure>>())
            Issue.record("expected failure")
        } catch {
            switch error {
            case let .body(failure):
                #expect(bodyFails && failure == .stopped)
            case let .backend(failure):
                #expect(!bodyFails && failure == .stopped)
            }
        }
    }
}
