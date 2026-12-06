//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

package extension Double {

    /// Returns the value if it is finite and nonnegative, or `nil` otherwise.
    var positiveOrZero: Double? {
        guard isFinite, self >= 0 else { return nil }

        return self
    }
}
