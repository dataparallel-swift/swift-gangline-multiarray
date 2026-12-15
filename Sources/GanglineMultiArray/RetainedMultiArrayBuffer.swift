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

import MultiArray

/// Fixed-count storage is retained by each endpoint, and indexed writes do not
/// detach or replace its allocation. Element and representation sendability
/// permit transfer of payloads; they do not synchronize shared storage. Callers
/// must separate overlapping reads/writes and join launches before reuse.
/// This promise is scoped to endpoints, not a Sendable conformance on the owner.
@usableFromInline
struct RetainedMultiArrayBuffer<Element: Sendable & Generic>: @unchecked Sendable
    where Element.RawRepresentation: Sendable & ArrayData
{
    @usableFromInline
    let value: MultiArrayBuffer<Element>

    @inlinable
    init(_ value: MultiArrayBuffer<Element>) {
        self.value = value
    }
}
