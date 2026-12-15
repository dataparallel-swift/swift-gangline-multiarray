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
import Synchronization

final class MutexRecorder: Sendable {
    let state = Mutex<[Int]>([])
    func append(_ value: Int) {
        state.withLock { $0.append(value) }
    }

    func check() {
        precondition(state.withLock { $0.sorted() == Array(0 ..< 40000) })
    }
}

final class LockRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var state: [Int] = []
    func append(_ value: Int) {
        lock.lock()
        defer { lock.unlock() }
        state.append(value)
    }

    func check() {
        lock.lock()
        defer { lock.unlock() }
        precondition(state.sorted() == Array(0 ..< 40000))
    }
}

let mutex = MutexRecorder()
let lock = LockRecorder()
await withTaskGroup(of: Void.self) { group in
    for index in 0 ..< 4 {
        group.addTask {
            for offset in 0 ..< 10000 {
                if CommandLine.arguments.contains("nslock") {
                    lock.append(index * 10000 + offset)
                } else {
                    mutex.append(index * 10000 + offset)
                }
            }
        }
    }
}

if CommandLine.arguments.contains("nslock") {
    lock.check()
} else {
    mutex.check()
}
