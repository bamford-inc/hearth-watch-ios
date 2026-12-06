//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSwitchRules.swift: the switch's rules (order 2026-11-15-1914-CGK, W8) [via Ultra]. Ours, MPL-2.0.
// Foundation only, so Hearth/Check compiles it: the pill's words, the picker's five lines, which moves ask for a PIN, how
// each refusal reads, the read rhythm, the lock-out time. The screens and the calls: HearthSwitch.swift.
//

import Foundation

/// The script's words (USER-SCRIPT.md section 4, lines 1, 3, 4, 7 and 8), word for word.
enum HearthSwitchWords {
    /// Line 3. The app's own sentence, never the server's (the server's still names a path inside Hearth and Home).
    static let notArmed = "Set the house PIN first: the gear in Hearth Watch, then House."
    /// Line 4, a tap on the pill while the house does not answer.
    static let unreachable = "Can't change Family mode until the house answers. It stays as it is."
    /// Line 7.
    static let untilFive = "Unfiltered until 05:00"
    static let unfiltered = "Unfiltered"
    static let familyPrefix = "Family: "
    /// Line 1, search with nothing to show (the second line only in Family mode).
    static func nothingFor(_ query: String) -> String {
        "Nothing on the shelf for '\(query)'."
    }

    static let familySearch = "Family mode is on. Some films are not shown."
    /// Line 1, a film opened by a link or an old card in Family mode: no title, no poster, no Play.
    static let familyLink = "This one is not on the shelf in Family mode."
    /// Line 8, under the PIN pad; the name is the person's.
    static func reaches(_ name: String) -> String {
        "This changes every screen signed in as \(name), the TV included."
    }
}

/// One line of the picker: a Family level (its rating code) or Unfiltered (no code).
struct HearthLevel: Equatable, Hashable {
    let code: String?
    let word: String

    var unfiltered: Bool {
        code == nil
    }
}

enum HearthSwitchRule {

    /// The plan's rating ladder, in the picker's order (plan section "The design, settled"; the server's WORDS).
    static let ladder: [HearthLevel] = [
        HearthLevel(code: "G", word: "Little kids"),
        HearthLevel(code: "PG", word: "Up to PG"),
        HearthLevel(code: "PG-13", word: "Up to PG-13"),
        HearthLevel(code: "R", word: "Up to R"),
        HearthLevel(code: nil, word: "Unfiltered"),
    ]

    /// The house's Family level (switch.json default_level, the script's "Up to PG"): at or below it no PIN is asked.
    static let houseLevel = "PG"

    /// GET /media/switch while the app is on screen.
    static let every: TimeInterval = 30
    /// Once the return time has passed, until the house says Family (the house's own pass runs every minute).
    static let afterReturnEvery: TimeInterval = 5
    static let afterReturnFor: TimeInterval = 120

    static func level(_ code: String?) -> HearthLevel? {
        ladder.first { $0.code == code }
    }

    /// The pill (line 7): "Family: up to PG", the level word changing with the level; "Unfiltered until 05:00"; and
    /// "Unfiltered" with no time only before a house PIN exists (the house gives no return time then).
    static func pill(mode: String?, level: String?, until: Int?) -> String {
        if mode == "unfiltered" {
            return until == nil ? HearthSwitchWords.unfiltered : HearthSwitchWords.untilFive
        }
        let word = Self.level(level ?? houseLevel)?.word ?? "Up to PG"
        return HearthSwitchWords.familyPrefix + word.prefix(1).lowercased() + word.dropFirst()
    }

    /// The line that carries the tick.
    static func ticked(mode: String?, level: String?) -> String {
        mode == "unfiltered" ? "Unfiltered" : (Self.level(level ?? houseLevel)?.word ?? "Up to PG")
    }

    /// Up, or Unfiltered, asks for the PIN; Family at the house level or lower never does.
    static func needsPIN(_ target: HearthLevel) -> Bool {
        guard let code = target.code else { return true }

        let codes = ladder.compactMap(\.code)
        guard let i = codes.firstIndex(of: code), let h = codes.firstIndex(of: houseLevel) else { return true }

        return i > h
    }

    /// POST /media/switch's body: {mode, level?, pin?}; the PIN only on a move that asks for it.
    static func body(_ target: HearthLevel, pin: String?) -> [String: String] {
        var b = ["mode": target.unfiltered ? "unfiltered" : "family"]
        if let code = target.code {
            b["level"] = code
        }
        if needsPIN(target), let pin {
            b["pin"] = pin
        }
        return b
    }

    enum Answer: Equatable {
        case done
        /// A sentence under the picker; the pad (if up) stays.
        case sentence(String)
        /// A wrong PIN: the server's count, the pad cleared for the next try.
        case wrong(String)
        /// The lock-out: the server's sentence with its time; the pad takes no digits until then.
        case locked(String)
    }

    /// How a refusal reads. 409 is the not-armed answer: the app's own sentence. No answer: line 4's sentence.
    static func answer(status: Int, server: String?) -> Answer {
        switch status {
        case 200:
            return .done

        case 409:
            return .sentence(HearthSwitchWords.notArmed)

        case 429:
            return .locked(server ?? HearthSwitchWords.unreachable)

        case 403:
            guard let server else { return .sentence(HearthSwitchWords.unreachable) }

            return server.hasPrefix("Wrong PIN.") ? .wrong(server) : .sentence(server)

        default:
            return .sentence(HearthSwitchWords.unreachable)
        }
    }

    /// The person's name under the pad: the house's user, capitalised ("robin" reads Robin).
    static func person(_ user: String?) -> String {
        guard let user, !user.isEmpty else { return "this person" }

        return user.prefix(1).uppercased() + user.dropFirst()
    }

    /// The lock-out's end, from the time in the server's sentence ("try again at 9:42 PM"); an hour on if unreadable.
    static func lockedUntil(_ sentence: String, now: Date, calendar: Calendar = .current) -> Date {
        let fallback = now.addingTimeInterval(3600)
        guard let m = sentence.firstMatch(of: #/at (\d{1,2}):(\d{2}) (AM|PM)/#),
              var hour = Int(m.output.1), let minute = Int(m.output.2) else { return fallback }

        hour = hour % 12 + (m.output.3 == "PM" ? 12 : 0)
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        parts.hour = hour
        parts.minute = minute
        guard var at = calendar.date(from: parts) else { return fallback }

        if at <= now {
            at = calendar.date(byAdding: .day, value: 1, to: at) ?? fallback
        }
        return at
    }

    /// Seconds to the next read: 30 while on screen; every 5 once an Unfiltered return time has passed (for two minutes);
    /// a return time due before the next read is read one second after it.
    static func nextRead(now: Date, mode: String?, until: Int?) -> TimeInterval {
        guard mode == "unfiltered", let until else { return every }

        let due = Date(timeIntervalSince1970: TimeInterval(until))
        let since = now.timeIntervalSince(due)
        if since >= 0, since < afterReturnFor {
            return afterReturnEvery
        }
        if since < 0, -since < every {
            return -since + 1
        }
        return every
    }
}
