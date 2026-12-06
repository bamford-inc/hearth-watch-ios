//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Records cancellation even when it races with registering the native command.
package final class MPVOperationCancellation: @unchecked Sendable {

    private let lock = NSLock()
    private var cancelled = false

    package var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    package func cancel() {
        lock.withLock { cancelled = true }
    }
}
