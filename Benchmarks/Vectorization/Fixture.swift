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

@Generic
public struct Vector3: Sendable {
    public let x, y, z: Float
}

@Generic
public struct Particle: Sendable {
    public let id: Int64
    public let position: Vector3

    public func moved(dx: Float = 0, dy: Float = 0, dz: Float = 0) -> Particle {
        Particle(id: id, position: Vector3(
            x: position.x + dx, y: position.y + dy, z: position.z + dz
        ))
    }
}

#if !PAR_VECTORIZATION && !SYNC_VECTORIZATION
    /// Keep allocation and transformation inside both timed functions.
    @inline(never)
    public func directMove(_ input: MultiArray<Particle>) -> MultiArray<Particle> {
        input.map { $0.moved(dx: 1) }
    }

    @inlinable
    @inline(__always)
    func materializeAsynchronously<let Rank: Int, E: Generic & Sendable, B: Backend>(
        _ source: Pull<Rank, Never, E>, using backend: B
    ) async -> MultiArray<E> where E.RawRepresentation: Sendable & PartialInitializationArrayData,
        B.BodyFailure == Never, B.Failure == Never
    {
        await MultiArray(source, using: backend)
    }

    @inline(never)
    public func ganglineMove(_ input: MultiArray<Particle>) async -> MultiArray<Particle> {
        let source = Pull(shape: Shape<1>([input.count]), from: input)
        return await materializeAsynchronously(source.map { $0.moved(dx: 1) }, using: Seq<Never>())
    }

    /// Diagnostic only: the same endpoints in a synchronous, lexically visible loop.
    /// This does not execute Seq and must not be reported as backend vectorisation.
    @inline(never)
    public func endpointMove(_ input: MultiArray<Particle>) -> MultiArray<Particle> {
        let shape = Shape<1>([input.count])
        let source = Pull(shape: shape, from: input).map { $0.moved(dx: 1) }
        return MultiArray(unsafeUninitializedCapacity: input.count) { buffer, count in
            let sink = Push<1, Never, Particle>(shape: shape, initializing: buffer)
            for offset in 0 ..< input.count {
                let index = Index(offset)
                sink.consume(source.produce(at: index), at: index)
            }
            count = input.count
        }
    }

    /// Keep the producer's construction inside the async initialization body so its
    /// concrete closure is visible where Seq's loop is specialized.
    @inline(never)
    public func scopedSeqMove(_ input: MultiArray<Particle>) async -> MultiArray<Particle> {
        await MultiArray(unsafeUninitializedCapacity: input.count) { buffer, count async in
            let shape = Shape<1>([input.count])
            let source = Pull(shape: shape, from: input).map { $0.moved(dx: 1) }
            let sink = Push<1, Never, Particle>(shape: shape, initializing: buffer)
            let drain: (Pull<1, Never, Particle>, Seq<Never>, Void) -> Void = sink.drain
            drain(source, Seq(), ())
            count = input.count
        }
    }

#endif

#if !SEQ_VECTORIZATION && !PAR_VECTORIZATION
    /// The nonthrowing overload also works from a fully synchronous caller.
    @inline(never)
    public func synchronousSeqMove(_ input: MultiArray<Particle>) -> MultiArray<Particle> {
        let source = Pull(shape: Shape<1>([input.count]), from: input)
        return MultiArray(source.map { $0.moved(dx: 1) }, using: .sequential())
    }

#endif

#if !SEQ_VECTORIZATION && !SYNC_VECTORIZATION
    /// Emit this path separately so Seq's vector loop cannot satisfy the Par check.
    @inline(never)
    public func parMove(_ input: MultiArray<Particle>) async -> MultiArray<Particle> {
        let source = Pull(shape: Shape<1>([input.count]), from: input)
        return await MultiArray(
            source.map { $0.moved(dx: 1) }, using: .parallel(),
            with: Par<Never>.Context(maximumTaskCount: 4)
        )
    }

#endif
