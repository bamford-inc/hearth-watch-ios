//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// The id the media side knows this phone by: the household device id POST /media/token signed in with, so the house's
/// sign-out (which removes that id from the media side's Devices) ends the app's session too. Nil before any household.
enum HearthDevice {
    static var mediaDeviceID: String? {
        HearthKeychain.readShared(HearthKeys.deviceItem) ?? HearthKeychain.getOwn(HearthKeys.deviceItem)
    }
}
