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

import Dispatch
import Gangline
import GanglineMultiArray
import GanglineMulticore
import GanglineSequential
import MultiArray
import Testing

private enum MaterializationBodyFailure: Error, Equatable { case stopped }
private enum MaterializationBackendFailure: Error, Equatable { case stopped, cancelled }
private enum FailureMode: Sendable, CaseIterable { case body, backend, cancellation }

private actor Signal {
    private var signalled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if signalled {
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        signalled = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }
}

private final class MaterializationLifetime: Sendable {
    struct State: Sendable {
        var created: [Int] = []
        var destroyed: [Int] = []
        var joined = false
        var prematureDestruction = false
        var productionAfterCleanup = false
        var returned = false
    }

    let state = LockedTestState(State())
    let requireJoin: Bool
    init(requireJoin: Bool = false) {
        self.requireJoin = requireJoin
    }
}

private final class MaterializationToken: Sendable {
    let id: Int
    let lifetime: MaterializationLifetime
    init(_ id: Int, lifetime: MaterializationLifetime) {
        self.id = id
        self.lifetime = lifetime
        lifetime.state.withLock {
            if !$0.destroyed.isEmpty {
                $0.productionAfterCleanup = true
            }
            $0.created.append(id)
        }
    }

    deinit {
        lifetime.state.withLock {
            if lifetime.requireJoin, !$0.joined {
                $0.prematureDestruction = true
            }
            $0.destroyed.append(id)
        }
    }
}

@Generic
private struct MaterializationRecord: Sendable {
    var index: Int
    var first: Box<MaterializationToken>
    var second: Box<MaterializationToken>

    init(_ index: Int, lifetime: MaterializationLifetime) {
        self.index = index
        first = Box(MaterializationToken(index * 2, lifetime: lifetime))
        second = Box(MaterializationToken(index * 2 + 1, lifetime: lifetime))
    }
}

private final class ControlledLaunch: Sendable {
    let firstWrite = Signal()
    let decideFailure = Signal()
    let failureReported = Signal()
    let releaseLateWorker = Signal()
    let lifetime: MaterializationLifetime
    let mode: FailureMode

    init(_ mode: FailureMode, lifetime: MaterializationLifetime) {
        self.mode = mode
        self.lifetime = lifetime
    }
}

private struct ControlledFailingBackend: Backend {
    typealias Errors = CombinedErrors<MaterializationBodyFailure, MaterializationBackendFailure>
    typealias Context = ControlledLaunch
    static var defaultContext: Context {
        ControlledLaunch(.backend, lifetime: MaterializationLifetime())
    }

    private static func invoke<let Rank: Int>(
        _ shape: Shape<Rank>, at offset: Int,
        _ body: @Sendable (Index<Rank>) throws(BodyFailure) -> Void
    ) -> Failure? {
        do {
            try body(shape.delinearize(offset))
            return nil
        } catch { return .body(error) }
    }

    static func parallelFor<let Rank: Int>(
        _ shape: Shape<Rank>, with context: borrowing Context,
        _ body: @Sendable @escaping (Index<Rank>) throws(BodyFailure) -> Void
    ) async throws(Failure) {
        let launch = copy context
        typealias Outcome = Failure
        let failure = await withTaskGroup(of: Outcome?.self) { group in
            group.addTask {
                if let failure = invoke(shape, at: 2, body) {
                    return failure
                }
                await launch.firstWrite.open()
                await launch.decideFailure.wait()
                switch launch.mode {
                case .body:
                    return invoke(shape, at: 3, body)
                case .backend: return .backend(.stopped)
                case .cancellation:
                    #expect(Task.isCancelled)
                    return .backend(.cancelled)
                }
            }
            group.addTask {
                // Deliberately finish a non-prefix write after failure/cancellation.
                await launch.releaseLateWorker.wait()
                return invoke(shape, at: 6, body)
            }
            var firstFailure: Outcome?
            for await outcome in group {
                if let outcome {
                    firstFailure = outcome
                    await launch.failureReported.open()
                }
            }
            return firstFailure
        }
        launch.lifetime.state.withLock { $0.joined = true }
        if let failure {
            throw failure
        }
    }
}

private final class SynchronousLaunch<Failure: Error>: Sendable {
    let failure = LockedTestState<Failure?>(nil)
    let reported = DispatchSemaphore(value: 0)
    let lifetime: MaterializationLifetime
    let mode: FailureMode

    init(_ mode: FailureMode, lifetime: MaterializationLifetime) {
        self.mode = mode
        self.lifetime = lifetime
    }
}

private struct JoinedSynchronousBackend<Errors: ExecutionErrorPolicy>: SynchronousBackend
    where Errors.BackendFailure == MaterializationBackendFailure
{
    typealias Context = SynchronousLaunch<Errors.Failure>
    static var defaultContext: Context {
        Context(.backend, lifetime: MaterializationLifetime(requireJoin: true))
    }

    static func parallelFor<let Rank: Int>(
        _ shape: Shape<Rank>, with context: borrowing Context,
        _ body: @Sendable @escaping (Index<Rank>) throws(BodyFailure) -> Void
    ) throws(Failure) {
        let launch = copy context
        DispatchQueue.concurrentPerform(iterations: 2) { worker in
            if worker == 0 {
                do throws(BodyFailure) {
                    try body(shape.delinearize(2))
                    if launch.mode == .body {
                        try body(shape.delinearize(3))
                    }
                } catch { launch.failure.withLock { $0 = Errors.body(error) } }
                if launch.mode == .backend {
                    launch.failure.withLock { $0 = Errors.backend(.stopped) }
                }
                launch.reported.signal()
            } else {
                launch.reported.wait()
                // The other worker has reported a failure, but cleanup must wait
                // until this worker also finishes its non-prefix write.
                launch.lifetime.state.withLock {
                    #expect($0.destroyed.isEmpty && !$0.joined)
                }
                do throws(BodyFailure) { try body(shape.delinearize(6)) }
                catch { launch.failure.withLock { $0 = Errors.body(error) } }
            }
        }
        launch.lifetime.state.withLock { $0.joined = true }
        if let failure = launch.failure.withLock({ $0 }) {
            throw failure
        }
    }
}

@Suite("Materialization failure and cancellation")
struct MaterializationFailureTests {
    @Test(arguments: [FailureMode.body, .backend])
    private func synchronousFailureJoinsBeforeCleanup(mode: FailureMode) {
        let lifetime = MaterializationLifetime(requireJoin: true)
        let launch = SynchronousLaunch<ExecutionError<MaterializationBodyFailure, MaterializationBackendFailure>>(
            mode, lifetime: lifetime
        )
        let shape = Shape<2>([2, 4])
        let source = Pull<2, MaterializationBodyFailure, MaterializationRecord>(shape: shape) { index throws(MaterializationBodyFailure) in
            let offset = index[0] * 4 + index[1]
            if mode == .body, offset == 3 {
                throw .stopped
            }
            return MaterializationRecord(offset, lifetime: lifetime)
        }
        do {
            _ = try MultiArray(
                source,
                using: JoinedSynchronousBackend<CombinedErrors<MaterializationBodyFailure, MaterializationBackendFailure>>(),
                with: launch
            )
            Issue.record("expected synchronous materialization failure")
        } catch {
            switch error {
            case let .body(failure): #expect(mode == .body && failure == .stopped)
            case let .backend(failure): #expect(mode == .backend && failure == .stopped)
            }
        }
        lifetime.state.withLock {
            #expect($0.created.sorted() == [4, 5, 12, 13])
            #expect($0.destroyed.sorted() == $0.created.sorted())
            #expect($0.joined && !$0.prematureDestruction && !$0.productionAfterCleanup)
        }
    }

    @Test func disjointReplacementDestroysBothBoxedFields() async {
        let initial = MaterializationLifetime()
        let replacement = MaterializationLifetime()
        do {
            let buffer = MultiArrayBuffer(repeating: MaterializationRecord(-1, lifetime: initial), count: 35)
            let shape = Shape<2>([5, 7])
            let sink = Push<2, Never, MaterializationRecord>(shape: shape, into: buffer)
            let source = Pull(shape: shape) { index in
                MaterializationRecord(shape.linearize(index), lifetime: replacement)
            }
            let drain: (Pull<2, Never, MaterializationRecord>, Par<Never>, Par<Never>.Context) async -> Void = sink.drain
            await drain(source, Par(), Par<Never>.Context(maximumTaskCount: 3))
            initial.state.withLock { #expect($0.destroyed.sorted() == [-2, -1]) }
            let retained = Pull(shape: shape, from: buffer)
            let values = await MultiArray(retained, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 4))
            for offset in 0 ..< 35 {
                #expect(values[offset].index == offset)
                #expect(values[offset].first.unbox.id == offset * 2)
                #expect(values[offset].second.unbox.id == offset * 2 + 1)
            }
            replacement.state.withLock { #expect($0.destroyed.isEmpty) }
        }
        replacement.state.withLock {
            #expect($0.created.sorted() == Array(0 ..< 70))
            #expect($0.destroyed.sorted() == $0.created.sorted())
        }
    }

    @Test func multicoreProducerFailureCleansEveryField() async {
        let lifetime = MaterializationLifetime()
        let source = Pull<
            1,
            MaterializationBodyFailure,
            MaterializationRecord
        >(shape: Shape([8])) { index throws(MaterializationBodyFailure) in
            if index[0] == 3 {
                throw .stopped
            }
            return MaterializationRecord(index[0], lifetime: lifetime)
        }
        do {
            _ = try await MultiArray(source, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 3))
            Issue.record("expected producer failure")
        } catch { #expect(error == .stopped) }
        // Par's chunks are [0,1,2], [3,4,5], [6,7]; only the failing chunk stops.
        let expected = [0, 1, 2, 6, 7].flatMap { [$0 * 2, $0 * 2 + 1] }
        lifetime.state.withLock {
            #expect($0.created.sorted() == expected)
            #expect($0.destroyed.sorted() == expected)
            #expect(!$0.productionAfterCleanup)
        }
    }

    @Test(arguments: FailureMode.allCases)
    private func cleanupWaitsForLateWorker(mode: FailureMode) async {
        let lifetime = MaterializationLifetime(requireJoin: true)
        let launch = ControlledLaunch(mode, lifetime: lifetime)
        let source = Pull<2, MaterializationBodyFailure, MaterializationRecord>(shape: Shape([
            2,
            4,
        ])) { index throws(MaterializationBodyFailure) in
            let offset = index[0] * 4 + index[1]
            if mode == .body, offset == 3 {
                throw .stopped
            }
            return MaterializationRecord(offset, lifetime: lifetime)
        }
        let task = Task {
            do {
                _ = try await MultiArray(source, using: ControlledFailingBackend(), with: launch)
                Issue.record("expected materialization failure")
            } catch let error as ExecutionError<MaterializationBodyFailure, MaterializationBackendFailure> {
                switch error {
                case let .body(failure): #expect(mode == .body && failure == .stopped)
                case let .backend(failure):
                    #expect(failure == (mode == .cancellation ? .cancelled : .stopped))
                    #expect(mode != .body)
                }
            } catch { Issue.record("unexpected materialization failure: \(error)") }
            lifetime.state.withLock { $0.returned = true }
        }
        await launch.firstWrite.wait()
        if mode == .cancellation {
            task.cancel()
        }
        await launch.decideFailure.open()
        await launch.failureReported.wait()
        lifetime.state.withLock {
            #expect($0.created.sorted() == [4, 5])
            #expect($0.destroyed.isEmpty)
            #expect(!$0.joined && !$0.returned)
        }
        await launch.releaseLateWorker.open()
        await task.value
        lifetime.state.withLock {
            #expect($0.created.sorted() == [4, 5, 12, 13])
            #expect($0.destroyed.sorted() == $0.created.sorted())
            #expect($0.joined && $0.returned)
            #expect(!$0.prematureDestruction && !$0.productionAfterCleanup)
        }
    }

    @Test(arguments: [false, true])
    func cancellationDoesNotTruncateSeqOrPar(parallel: Bool) async {
        let lifetime = MaterializationLifetime()
        let start = Signal()
        let source = Pull<1, Never, MaterializationRecord>(shape: Shape([8])) {
            MaterializationRecord($0[0], lifetime: lifetime)
        }
        let task = Task {
            await start.wait()
            #expect(Task.isCancelled)
            if parallel {
                let result = await MultiArray(source, using: .parallel(), with: Par<Never>.Context(maximumTaskCount: 3))
                #expect((0 ..< 8).allSatisfy { result[$0].index == $0 })
            } else {
                let result = MultiArray(source, using: .sequential())
                #expect((0 ..< 8).allSatisfy { result[$0].index == $0 })
            }
        }
        task.cancel()
        await start.open()
        await task.value
        lifetime.state.withLock {
            #expect($0.created.sorted() == Array(0 ..< 16))
            #expect($0.destroyed.sorted() == $0.created.sorted())
            #expect(!$0.productionAfterCleanup)
        }
    }
}
