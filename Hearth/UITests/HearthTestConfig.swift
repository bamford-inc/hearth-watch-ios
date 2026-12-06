//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// The house's own values for the UI tests (order GKB, the owner 2026-12-05, ledger A0587) [via Engineer]. Ours, MPL-2.0.
// The same build settings as the app's `HearthConfig` (Hearth/App/HearthConfig.swift), read from this test bundle's own
// Info.plist (`Hearth/UITests-Info.plist`, merged into the generated one), so the tests compare with what the app was
// built with: the house's values with `XcodeConfig/House.xcconfig`, the example file's stand-ins without it.
enum HearthTestConfig {
    private final class Anchor {}

    static func value(_ key: String) -> String {
        (Bundle(for: Anchor.self).infoDictionary?[key] as? String) ?? ""
    }

    static func list(_ key: String) -> [String] {
        value(key).components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The grown-ups' user names at the house, lower case.
    static var adults: [String] {
        list("HWAdults")
    }

    /// The same people as the house sentences print them; the first holds the phone the house PIN is set on.
    static var adultNames: [String] {
        list("HWAdultNames")
    }

    static var owner: String {
        adultNames.first ?? "the owner"
    }

    static var adultsLine: String {
        guard adultNames.count > 1 else { return adultNames.first ?? "the adults" }

        return adultNames.dropLast().joined(separator: ", ") + " and " + adultNames.last!
    }
}
