//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// The house's own values (order GKB, the owner 2026-12-05, ledger A0587) [via Engineer]. Ours, MPL-2.0.
// They come from the build: `XcodeConfig/House.xcconfig`, never tracked, or when it is absent the stand-ins of the tracked
// `XcodeConfig/House.example.xcconfig`, through the HW keys of `Swiftfin/Resources/Info.plist`. The rules check has no
// Info.plist: `Hearth/Check/run.sh` hands it the same file by `HEARTH_CONFIG`, and with neither it reads `standIns`, which
// are the example file's. The UI tests read the same keys from their own Info.plist (`Hearth/UITests-Info.plist`).
enum HearthConfig {
    /// Info.plist key -> the build setting it is made from.
    nonisolated static let settings: [String: String] = [
        "HWBundleID": "HW_BUNDLE_ID",
        "HWTeamID": "HW_TEAM_ID",
        "HWHouseholdGroup": "HW_HOUSEHOLD_GROUP",
        "HWHouseholdService": "HW_HOUSEHOLD_SERVICE",
        "HWLanURL": "HW_LAN_URL",
        "HWTunnelURL": "HW_TUNNEL_URL",
        "HWAdults": "HW_ADULTS",
        "HWAdultNames": "HW_ADULT_NAMES",
    ]

    /// `XcodeConfig/House.example.xcconfig`, word for word (the check holds the two equal).
    nonisolated static let standIns: [String: String] = [
        "HWBundleID": "com.example.hearthwatch",
        "HWTeamID": "",
        "HWHouseholdGroup": "com.example.hearth.household",
        "HWHouseholdService": "com.example.homehub",
        "HWLanURL": "http://192.0.2.10:8095",
        "HWTunnelURL": "https://house.example",
        "HWAdults": "robin,sam",
        "HWAdultNames": "Robin,Sam",
    ]

    /// An xcconfig's assignments, `$()` (the way a `//` is written there) taken out; comments and includes skipped.
    nonisolated static func parse(xcconfig text: String) -> [String: String] {
        var out: [String: String] = [:]
        for raw in text.components(separatedBy: "\n") {
            var line = raw
            if let c = line.range(of: "//") {
                line = String(line[..<c.lowerBound])
            }
            guard !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }

            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                out[key] = value.replacing("$()", with: "")
            }
        }
        return out
    }

    nonisolated static let values: [String: String] = {
        if let info = Bundle.main.infoDictionary, info["HWBundleID"] is String {
            var v: [String: String] = [:]
            for key in settings.keys {
                v[key] = (info[key] as? String) ?? ""
            }
            return v
        }
        if let path = ProcessInfo.processInfo.environment["HEARTH_CONFIG"],
           let text = try? String(contentsOfFile: path, encoding: .utf8)
        {
            let file = parse(xcconfig: text)
            var v = standIns
            for (key, setting) in settings {
                if let s = file[setting] {
                    v[key] = s
                }
            }
            return v
        }
        return standIns
    }()

    nonisolated static func value(_ key: String) -> String {
        values[key] ?? ""
    }

    nonisolated static func list(_ key: String) -> [String] {
        value(key).components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The app's bundle id; the background task ids and the UI test id are made from it.
    nonisolated static let bundleID = value("HWBundleID")
    nonisolated static let teamID = value("HWTeamID")
    /// Hearth and Home's bundle id, whose group the household's three items are shared in.
    nonisolated static let householdGroup = value("HWHouseholdGroup")
    /// The service Hearth and Home keeps those items under.
    nonisolated static let householdService = value("HWHouseholdService")
    nonisolated static let lanURL = value("HWLanURL")
    nonisolated static let tunnelURL = value("HWTunnelURL")
    /// The grown-ups' user names at the house, lower case; the first holds the phone the house PIN is set on.
    nonisolated static let adults = list("HWAdults")
    /// The same people as the house sentences print them, in the same order.
    nonisolated static let adultNames = list("HWAdultNames")

    /// The name in "The house PIN is set on <name>'s phone."
    nonisolated static var owner: String {
        adultNames.first ?? "the owner"
    }

    /// "<first> and <second>", or the names joined by commas and a last "and".
    nonisolated static var adultsLine: String {
        guard adultNames.count > 1 else { return adultNames.first ?? "the adults" }

        return adultNames.dropLast().joined(separator: ", ") + " and " + adultNames.last!
    }

    /// A keychain group as the entitlements make it: `$(AppIdentifierPrefix)` and the id.
    nonisolated static func group(_ id: String) -> String {
        teamID.isEmpty ? id : teamID + "." + id
    }
}
