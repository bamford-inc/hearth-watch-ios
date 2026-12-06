//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthShelfRules.swift: the browse rules of Hearth Watch as plain values (order 2026-11-15-1914-CGI)
// [via Ultra]. Ours, MPL-2.0. No SwiftUI, no network: compiled into the app and into Hearth/Check.
//

import Foundation

/// USER-SCRIPT.md section 4, lines 2 and 4, letter for letter (the check compares them with the script).
extension HearthWords {
    static let noRating = "No rating. Hidden in Family mode."
    static let unreachableHead = "Can't reach the house. This is the shelf as of "
    static let unreachableTail = ". Nothing plays until the house answers."

    static func unreachable(asOf time: String) -> String {
        unreachableHead + time + unreachableTail
    }
}

/// One film or show as the home last drew it.
struct KeptItem: Codable, Equatable {
    var id: String
    var name: String
    var year: Int?
    /// The poster's file name beside the shelf file, when it was fetched.
    var poster: String?
    /// The item as the media side sent it, so a tap opens its page with no answer.
    var json: Data?
    /// A film series' tile: the count it was drawn with (order CLC). Nil for a film or a show.
    var films: Int? = nil
}

/// One row of the home as last drawn.
struct KeptRow: Codable, Equatable {
    var title: String
    var landscape: Bool
    var items: [KeptItem]
}

/// The home as last drawn in one mode.
struct KeptShelf: Codable, Equatable {
    var mode: String
    var savedAt: Date
    var rows: [KeptRow]
    /// The map of film to series the rows were drawn with, in this same mode (order CLC). Nil in a shelf kept before.
    var series: [String: String]? = nil
}

enum ShelfSource: Equatable {
    case live
    case kept
    case nothing
}

enum HearthShelfRule {

    /// The mode a kept shelf belongs to: Unfiltered is one, each Family level its own; nil when the house did not say.
    static func modeKey(mode: String?, level: String?) -> String? {
        guard let mode = mode?.lowercased(), !mode.isEmpty else { return nil }

        if mode == "unfiltered" {
            return "unfiltered"
        }
        let l = (level ?? "").filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return "family-" + (l.isEmpty ? "any" : l)
    }

    /// What the home draws: the live rows once they answered; before that the kept rows, only when they were kept in
    /// the mode the phone is in now; otherwise nothing (the borrowed wait).
    static func source(kept: KeptShelf?, mode: String?, liveRows: Int) -> ShelfSource {
        if liveRows > 0 {
            return .live
        }
        guard let kept, let mode, kept.mode == mode, kept.rows.contains(where: { !$0.items.isEmpty }) else { return .nothing }

        return .kept
    }

    /// The answer replaces the kept rows whenever it is newer than they are (a row older than the answer is replaced).
    static func replace(kept: KeptShelf?, with answer: KeptShelf) -> KeptShelf {
        guard let kept, kept.mode == answer.mode, kept.savedAt > answer.savedAt else { return answer }

        return kept
    }

    /// Rows are kept only under a mode the house said in this open: never under a mode remembered from before.
    static func keepable(freshMode: String?, rows: [KeptRow]) -> Bool {
        freshMode != nil && rows.contains { !$0.items.isEmpty }
    }

    /// "7:42 PM": the time on the unreachable line, in the script's shape.
    static func timeLabel(_ date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}

enum HearthReachRule {

    /// No answer from the house at that address: nothing came back (0), or only the tunnel's own refusal (5xx).
    static func noAnswer(_ status: Int) -> Bool {
        status == 0 || status >= 500
    }

    /// The house is unreachable when neither address answered (the LAN, when it was asked, and the tunnel).
    static func unreachable(lanStatus: Int?, tunnelStatus: Int) -> Bool {
        noAnswer(lanStatus ?? 0) && noAnswer(tunnelStatus)
    }

    /// The gate with a kept answer: no answer from either address keeps a phone the house last opened to on its kept
    /// shelf; any answer decides afresh (HearthGateRule); a phone never opened sees the calm screen.
    static func screen(lastOpen: Bool, unreachable: Bool, answer: SwitchAnswer?) -> HearthScreen {
        if unreachable {
            return lastOpen ? .open : .notOpen
        }
        return HearthGateRule.screen(hasHousehold: true, answer: answer)
    }

    /// Play only while the house answers.
    static func playAllowed(unreachable: Bool, hasIntent: Bool) -> Bool {
        hasIntent && !unreachable
    }
}
