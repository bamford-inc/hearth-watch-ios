//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOfflineList.swift: the row "Downloads" in Media and the way to the list (order 2026-11-21-0902-DBD)
// [via Engineer]. Ours, MPL-2.0. USER-SCRIPT.md section 4 line 41: under Movies and Shows (and under Live TV where that
// row shows), on every profile that is not pinned; drawn from the device whether or not the house answers. Upstream's
// UserViewLibrary.swift appends the row when `shown` and routes a tap to `route`.
//

import SwiftUI

@MainActor
enum HearthDownloadsRow {

    /// The row in Media: never on a pinned profile (HearthOfflineList.rowShown).
    static var shown: Bool {
        HearthOutsideShelf.downloadsShown(outside: HearthOutsideShelf.isOutside) // order GAS
            && HearthOfflineList.rowShown(
                pinned: HearthSwitch.shared.reading?.pinned,
                films: HearthOffline.shared.shown(pill: HearthReach.shared.mode).count
            )
    }

    /// The list, as the second line under line 4's line opens it.
    static var route: NavigationRoute {
        NavigationRoute(id: "hearth-downloads") {
            HearthDownloadsPage()
        }
    }
}
