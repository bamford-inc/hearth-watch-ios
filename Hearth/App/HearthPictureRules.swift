//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthPictureRules.swift: the header a picture is asked with, and which addresses get it
// (order 2026-12-11-0833-IBK, build 48) [via Engineer]. Ours, MPL-2.0. In the check (Hearth/Check/run.sh).
// The house's outside door answers a picture with no token 401 (order IBE), so every picture the app asks its house
// for carries the person's token as the header the SDK's own requests send (its PassthroughAPIClientDelegate),
// never on the address: no picture address and no cached URL holds a token.
//

import Foundation

enum HearthPictureRule {

    /// The SDK's own header: `MediaBrowser DeviceId=..., Device=..., Client=..., Version=..., Token=...`.
    /// Nil with no token: a picture is then asked as before.
    static func header(token: String?, deviceID: String, device: String, client: String, version: String) -> String? {
        guard let token, !token.isEmpty else { return nil }

        let fields = [
            ("DeviceId", deviceID),
            ("Device", device),
            ("Client", client),
            ("Version", version),
            ("Token", token),
        ]
        return "MediaBrowser " + fields.map { "\($0.0)=\($0.1)" }.joined(separator: ", ")
    }

    /// The token goes only to the house the person is signed in to: same scheme, host and port as the client's
    /// address. A picture from anywhere else (a provider's address on an admin page) is asked with no header.
    static func sameHouse(_ url: URL, base: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == base.scheme?.lowercased(),
              let host = url.host?.lowercased(), host == base.host?.lowercased()
        else { return false }

        return port(url) == port(base)
    }

    private static func port(_ url: URL) -> Int? {
        if let port = url.port {
            return port
        }

        switch url.scheme?.lowercased() {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }
}
