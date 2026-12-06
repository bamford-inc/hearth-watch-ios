//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

package struct MPVEngineEmission: Sendable {

    package let generation: UInt64?
    package let update: MPVEngineUpdate
    package let snapshot: MPVSessionSnapshot

    package init(generation: UInt64?, update: MPVEngineUpdate, snapshot: MPVSessionSnapshot) {
        self.generation = generation
        self.update = update
        self.snapshot = snapshot
    }
}

package enum MPVEngineDelivery: Sendable {

    case update(MPVEngineEmission)
    case barrier(CheckedContinuation<Void, Never>)
}
