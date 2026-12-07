//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// The words the house adds, letter for letter from Alfred/apps/HearthWatch/USER-SCRIPT.md (section 4 lines 13 and 14,
/// section 5c steps 8, 58 and 60). Hearth/Check compares each with the script.
enum HearthWords {
    static let notOpenTitle = "Hearth Watch isn't open on this phone yet."
    static let notOpenBody = "Nothing to set up. It opens by itself when the house turns it on."
    static let codeTitle = "Type your household code."
    static let codeHelp = "Ask Alfred for one. A code works once."
    static let codeWrong = "That code didn't work. A code works once. Ask Alfred for a new one."
    /// Ours, from Hearth and Home's HouseholdAuth.swift: the house did not answer the code at all.
    static let codeOffline = "The house did not answer. Check the connection and try again."
}

/// The house's names: the shared group of order CGG, its three items, and the app's own service (the values: HearthConfig, order GKB).
enum HearthKeys {
    /// Hearth and Home copies its three items here; Hearth Watch only reads them, never writes or deletes.
    static let sharedGroup = HearthConfig.group(HearthConfig.householdGroup)
    /// The service Hearth and Home keeps its items under (Data/HomeServices.swift, enum Keychain).
    static let sharedService = HearthConfig.householdService
    /// The app's own group (first in the entitlements, so the default for every write the app makes).
    static let ownGroup = HearthConfig.group(HearthConfig.bundleID)
    static let ownService = HearthConfig.bundleID
    static let tokenItem = "householdToken"
    static let deviceItem = "householdDevice"
    static let keyItem = "houseProofKey"
}

/// The first screens, in the gate's order.
enum HearthScreen: Equatable {
    case loading
    /// Order GAO: a phone the house does not know, with no ask kept (line 62).
    case nameCard
    /// Order GAO: the ask is kept; the card gave way to the asked screen (step 284, line 63).
    case asked
    case codeCard
    case notOpen
    case open
    /// Order GAP: a person outside the house taken out (line 64).
    case outsideShut
}

/// GET /media/switch, the two fields the gate reads.
struct SwitchAnswer: Equatable {
    var tab: Bool?
    var tabSetting: String?
    /// The person's mode and level (order CGI: the kept shelf is kept per mode).
    var mode: String?
    var level: String?

    static func parse(_ data: Data?) -> SwitchAnswer? {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        return SwitchAnswer(
            tab: obj["tab"] as? Bool,
            tabSetting: obj["tab_setting"] as? String,
            mode: obj["mode"] as? String,
            level: obj["level"] as? String
        )
    }
}

/// The gate: no household shows the name card (order GAO; the code card is one tap from it, and a kept ask shows the
/// asked screen, HearthFirstRule); then the server's tab decides; no answer is the calm screen, never a shelf.
enum HearthGateRule {
    static func screen(hasHousehold: Bool, answer: SwitchAnswer?) -> HearthScreen {
        guard hasHousehold else { return .nameCard }
        guard let answer, answer.tab == true, answer.tabSetting != "off" else { return .notOpen }

        return .open
    }
}

/// POST /media/token's answer (order CFT): the only thing a media session is ever seeded from.
struct TokenAnswer {
    let userID: String
    let accessToken: String
    let lanURL: URL
    let publicURL: URL
    let serverID: String

    private init(userID: String, accessToken: String, lanURL: URL, publicURL: URL, serverID: String) {
        self.userID = userID
        self.accessToken = accessToken
        self.lanURL = lanURL
        self.publicURL = publicURL
        self.serverID = serverID
    }

    /// Every field present and the two addresses real URLs, else nil. Order GAP: for a person outside the house
    /// (`outside`) any `lan_url` is ignored and the public name stands in both places: they are given no house address.
    static func parse(_ data: Data?, outside: Bool = false) -> TokenAnswer? {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let user = obj["user_id"] as? String, !user.isEmpty,
              let token = obj["access_token"] as? String, !token.isEmpty,
              let pub = (obj["public_url"] as? String).flatMap(URL.init(string:)), pub.scheme != nil,
              let server = obj["server_id"] as? String, !server.isEmpty
        else { return nil }

        if outside {
            return TokenAnswer(userID: user, accessToken: token, lanURL: pub, publicURL: pub, serverID: server)
        }
        guard let lan = (obj["lan_url"] as? String).flatMap(URL.init(string:)), lan.scheme != nil else { return nil }

        return TokenAnswer(userID: user, accessToken: token, lanURL: lan, publicURL: pub, serverID: server)
    }
}

/// The app's log: every line is scrubbed, so a token, a code or a key never reaches one.
enum HearthLog {
    private static let patterns = [
        "[A-HJKMNP-Z2-9]{4}-?[A-HJKMNP-Z2-9]{4}", // a household code (no 0 O 1 I L), with or without its dash
        "[0-9a-fA-F]{32,}", // a media token (32 hex) or the house key (64 hex)
        "[A-Za-z0-9_\\-]{24,}", // a household token (url-safe, long)
    ]

    static func scrub(_ s: String) -> String {
        var out = s
        for p in patterns {
            out = out.replacingOccurrences(of: p, with: "<hidden>", options: .regularExpression)
        }
        return out
    }

    static func line(_ s: String) {
        NSLog("%@", "[HearthWatch] " + scrub(s))
    }
}

/// What a typed code becomes before it is sent: upper case, letters and digits, eight at most.
enum HearthCode {
    static func clean(_ s: String) -> String {
        String(s.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
    }
}
