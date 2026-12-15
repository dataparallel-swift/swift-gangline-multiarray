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
import Synchronization
import Testing

@Generic
private struct ReductionPair: Equatable, Sendable {
    var x: Int
    var y: Int

    static let zero = Self(x: 0, y: 0)
    static func sum(_ lhs: Self, _ rhs: Self) -> Self {
        Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }
}

private enum PairFailure: Error, Equatable { case stopped }
private enum LaunchFailure: Error, Equatable { case secondPass }

private final class LaunchState: Sendable {
    let launches = Atomic(0)
}

private struct FailingPassBackend<Errors: ExecutionErrorPolicy>: Backend
    where Errors.BackendFailure == LaunchFailure
{
    typealias Context = LaunchState
    static var defaultContext: Context {
        LaunchState()
    }

    static func parallelFor<let Rank: Int>(
        _ shape: Shape<Rank>,
        with context: borrowing Context,
        _ body: @Sendable @escaping (Index<Rank>) throws(BodyFailure) -> Void
    ) async throws(Failure) {
        if context.launches.wrappingAdd(1, ordering: .relaxed).newValue == 2 {
            throw Errors.backend(.secondPass)
        }
        for offset in 0 ..< shape.size {
            do { try body(shape.delinearize(offset)) }
            catch { throw Errors.body(error) }
        }
    }
}

private func makeView<let Rank: Int>(shape: Shape<Rank>) -> MutableStorageView<Rank, ReductionPair> {
    let buffer = MultiArrayBuffer(repeating: ReductionPair.zero, count: shape.size)
    return MutableStorageView(shape: shape, buffer: buffer)
}

private actor ReductionWorkspace {
    private let scratch = makeView(shape: Shape<1>([ReduceAllStrategy.tree.scratchCount(for: 127)]))
    private let output = makeView(shape: Shape<0>([]))
    private var inFlight = false

    func reduce(_ source: Pull<1, Never, ReductionPair>) async throws -> ReductionPair {
        // Actors are reentrant at await: reject overlapping use of this scratch.
        guard !inFlight else { throw PairFailure.stopped }
        inFlight = true
        defer { inFlight = false }
        await source.reduceAll(
            .zero,
            ReductionPair.sum,
            into: output.sink,
            scratch: scratch,
            strategy: .tree,
            using: .parallel(),
            with: Par<Never>.Context(maximumTaskCount: 3)
        )
        return output.source.produce(at: Index())
    }
}

@Suite("Retained mutable storage views")
struct MutableStorageViewTests {
    @Test(arguments: [false, true])
    func reducesAndReusesAfterBodyFailure(parallel: Bool) async throws {
        if parallel {
            try await checkBodyFailureAndReuse(using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 3))
        } else {
            try await checkBodyFailureAndReuse(using: Seq<PairFailure>(), with: ())
        }
    }

    private func checkBodyFailureAndReuse<B: Backend>(using backend: B, with context: B.Context) async throws
        where B.BodyFailure == PairFailure, B.Failure == PairFailure
    {
        let count = 127
        let scratch = makeView(shape: Shape<1>([ReduceAllStrategy.tree.scratchCount(for: count)]))
        let output = makeView(shape: Shape<0>([]))
        let source = Pull<1, Never, ReductionPair>(shape: Shape([count])) {
            ReductionPair(x: $0[0] + 1, y: 1)
        }
        let expected = ReductionPair(x: count * (count + 1) / 2, y: count)
        try await source.setFailureType(to: PairFailure.self).reduceAll(
            .zero,
            { lhs, rhs throws(PairFailure) in ReductionPair.sum(lhs, rhs) },
            into: output.sink.setFailureType(to: PairFailure.self),
            scratch: scratch,
            strategy: .tree,
            using: backend,
            with: context
        )
        #expect(output.source.produce(at: Index()) == expected)
        let failing = Pull<1, PairFailure, ReductionPair>(shape: source.shape) { index throws(PairFailure) in
            if index[0] == 6 {
                throw .stopped
            }
            return source.produce(at: index)
        }
        await #expect(throws: PairFailure.stopped) {
            try await failing.reduceAll(.zero, { lhs, rhs throws(PairFailure) in
                ReductionPair.sum(lhs, rhs)
            }, into: output.sink.setFailureType(to: PairFailure.self), scratch: scratch, strategy: .tree, using: backend, with: context)
        }
        #expect(output.source.produce(at: Index()) == expected)
        try await source.map { ReductionPair(x: $0.x * 2, y: $0.y * 3) }.setFailureType(to: PairFailure.self).reduceAll(
            .zero,
            { lhs, rhs throws(PairFailure) in ReductionPair.sum(lhs, rhs) },
            into: output.sink.setFailureType(to: PairFailure.self),
            scratch: scratch,
            strategy: .tree,
            using: backend,
            with: context
        )
        #expect(output.source.produce(at: Index()) == ReductionPair(x: expected.x * 2, y: expected.y * 3))
    }

    @Test func reusesScratchAfterBackendFailureBetweenPasses() async throws {
        let scratch = makeView(shape: Shape<1>([ReduceAllStrategy.tree.scratchCount(for: 7)]))
        let output = makeView(shape: Shape<0>([]))
        let source = Pull<1, Never, ReductionPair>(shape: Shape([7])) {
            ReductionPair(x: $0[0] + 1, y: 1)
        }
        let context = LaunchState()
        await #expect(throws: LaunchFailure.secondPass) {
            try await source.reduceAll(
                .zero,
                ReductionPair.sum,
                into: output.sink,
                scratch: scratch,
                strategy: .tree,
                using: FailingPassBackend<BackendErrors<LaunchFailure>>(),
                with: context
            )
        }
        #expect(scratch.source.produce(at: Index(0)) == ReductionPair(x: 3, y: 2))
        #expect(output.source.produce(at: Index()) == .zero)
        try await source.reduceAll(
            .zero,
            ReductionPair.sum,
            into: output.sink,
            scratch: scratch,
            strategy: .tree,
            using: FailingPassBackend<BackendErrors<LaunchFailure>>(),
            with: context
        )
        #expect(output.source.produce(at: Index()) == ReductionPair(x: 28, y: 7))
    }

    @Test(arguments: [0, 1, 2, 8, 127])
    func emptySingletonAndTreeSizes(count: Int) {
        let scratch = makeView(shape: Shape<1>([ReduceAllStrategy.tree.scratchCount(for: count)]))
        let output = makeView(shape: Shape<0>([]))
        let source = Pull<2, Never, ReductionPair>(shape: Shape([1, count])) { index in
            ReductionPair(x: index[1] + 1, y: 1)
        }
        source.reduceAll(.zero, ReductionPair.sum, into: output.sink, scratch: scratch, strategy: .tree, using: .sequential())
        #expect(output.source.produce(at: Index()) == ReductionPair(x: count * (count + 1) / 2, y: count))
    }

    @Test func actorHeldViewsOutliveFactory() async throws {
        let workspace = ReductionWorkspace()
        let source = Pull<1, Never, ReductionPair>(shape: Shape([127])) {
            ReductionPair(x: $0[0] + 1, y: 1)
        }
        let first = try await Task.detached { try await workspace.reduce(source) }.value
        #expect(first == ReductionPair(x: 8128, y: 127))
        let second = try await workspace.reduce(source.map { ReductionPair(x: $0.x + 1, y: $0.y) })
        #expect(second == ReductionPair(x: 8255, y: 127))
    }
}
