//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

@MainActor
enum HearthLink {
    // order CGI: the Debug switch -hwUnreachable points both addresses at a port nobody listens on (step 7 of the walk)
    nonisolated static let lan = HearthDebug.unreachable ? HearthDebug.nowhere : URL(string: HearthConfig.lanURL)!
    nonisolated static let tunnel = HearthDebug.unreachable ? HearthDebug.nowhere : URL(string: HearthConfig.tunnelURL)!

    /// The LAN answered the last proof on this network.
    private(set) static var home = false

    static var base: URL {
        home ? lan : tunnel
    }

    /// One 1 s GET /house/proof on the LAN with a fresh challenge and no token, on every open and return.
    static func check(keyHex: String?) async {
        guard let keyHex, HouseProof.key(hex: keyHex) != nil else { home = false
            return
        }

        let challenge = HouseProof.challenge()
        let session = URLSession(configuration: .ephemeral)
        guard let (data, resp) = try? await session.data(for: HouseProof.request(lan: lan, challenge: challenge)),
              (resp as? HTTPURLResponse)?.statusCode == 200
        else {
            home = false
            HearthLog.line("away: through the tunnel")
            return
        }

        home = HouseProof.verify(answer: data, keyHex: keyHex, challenge: challenge)
        HearthLog.line(home ? "home network" : "the LAN answer did not prove the house: tunnel")
    }
}
