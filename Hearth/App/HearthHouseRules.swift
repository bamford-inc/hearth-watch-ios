//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthHouseRules.swift: the rules of House, the house's page in the app's Settings (order
// 2026-11-15-1914-CGL, W9) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check compiles it: the words
// (USER-SCRIPT.md section 2b, section 4 lines 2 and 9, steps 29 to 36), which rows show on an admin-marked and a plain
// phone, the two-entry rule and when the arming sentence is drawn, the no-rating row's words, the GB figure.
//

import Foundation

enum HearthHouseWords {
    /// The section in Settings and the page's title (section 2b: "The gear in Hearth Watch, then House").
    static let house = "House"
    static let pinRow = "House PIN"
    static let notSet = "not set"
    static let set = "set"
    static let levelRow = "Family level"
    static let awayRow = "Away from home this month"
    /// Step 30.
    static let mismatch = "Those two didn't match. Nothing changed."
    /// Section 4 line 9, before the last digit of the second entry.
    static let arming = "From now on Family mode is on for \(HearthConfig.adultsLine), and Unfiltered asks for this PIN."
    static let cancel = "Cancel"
    /// Section 4 line 2, with none.
    static let everyRated = "Every film has a rating."
    /// Step 36, a phone without the admin mark; before a PIN exists the order's own words.
    static let plainSet = "The house PIN is set on \(HearthConfig.owner)'s phone."
    static let plainBefore = "The house PIN is set from \(HearthConfig.owner)'s phone."
    /// The pad's line for each entry (section 2b: "picks four digits, then types them again"; changing a PIN asks for the
    /// one there is first). Plain words in the script's voice, named in the proof.
    static let pick = "Pick four digits."
    static let again = "Type them again."
    static let old = "Type the PIN there is now."

    /// The row's words as the walk reads them (step 29 "not set", step 32 "House PIN: set").
    static func pinLabel(_ pinSet: Bool) -> String {
        "\(pinRow): \(pinSet ? set : notSet)"
    }

    /// Section 4 line 2: "3 films have no rating and are hidden in Family mode"; with none "Every film has a rating."
    static func unrated(_ n: Int) -> String {
        switch n {
        case ..<1: everyRated
        case 1: "1 film has no rating and is hidden in Family mode"
        default: "\(n) films have no rating and are hidden in Family mode"
        }
    }

    /// The away row's figure: the house gives GB to a tenth; a whole figure drops its ".0", ten and up is whole.
    static func gb(_ value: Double) -> String {
        let v = max(0, value)
        if v >= 10 {
            return "\(Int(v.rounded())) GB"
        }
        let tenth = (v * 10).rounded() / 10
        if tenth == tenth.rounded() {
            return "\(Int(tenth)) GB"
        }
        return String(format: "%.1f GB", tenth)
    }
}

enum HearthHouseRow: String, Equatable {
    case pin
    case level
    case unrated
    case away
    case plainLine
}

enum HearthHouseRule {

    /// The admin-marked phone is the one the house hands `away_month_gb` (GET /media/switch); there is no other sign.
    static func admin(_ switchAnswer: [String: Any]) -> Bool {
        switchAnswer["away_month_gb"] != nil
    }

    /// The page's rows: four on the admin-marked phone (step 29); on any other phone the level and one line (step 36).
    static func rows(admin: Bool) -> [HearthHouseRow] {
        admin ? [.pin, .level, .unrated, .away] : [.level, .plainLine]
    }

    /// Whether a row opens anything: the PIN pad and the picker only on the admin-marked phone; a plain phone has none.
    static func opens(_ row: HearthHouseRow, admin: Bool, unrated: Int) -> Bool {
        guard admin else { return false }

        switch row {
        case .pin, .level: return true
        case .unrated: return unrated > 0
        case .away, .plainLine: return false
        }
    }

    static func plainLine(pinSet: Bool) -> String {
        pinSet ? HearthHouseWords.plainSet : HearthHouseWords.plainBefore
    }

    /// The Family level row: the picker's word for the person's level.
    static func level(mode: String?, level: String?) -> String {
        HearthSwitchRule.ticked(mode: mode, level: level)
    }

    /// POST /media/pin {old?, new}: old only when a PIN exists.
    static func body(old: String?, new: String) -> [String: String] {
        var b = ["new": new]
        if let old {
            b["old"] = old
        }
        return b
    }

    enum Answer: Equatable {
        case done
        case sentence(String)
    }

    /// The house's answer to POST /media/pin: 200 done; a wrong or locked old PIN, or the PIN's shape, in the house's
    /// words (the script's); no answer, the script's unreachable line.
    static func answer(status: Int, server: String?) -> Answer {
        switch status {
        case 200: .done
        case 0: .sentence(HearthSwitchWords.unreachable)
        default: .sentence(server ?? HearthSwitchWords.unreachable)
        }
    }
}

/// The House PIN flow: (the PIN there is now, when one exists), four digits, the same four again. The digits live in
/// this value only and are emptied by every outcome.
struct HearthPinFlow: Equatable {

    enum Phase: Equatable {
        case old
        case first
        case again
    }

    enum Outcome: Equatable {
        case none
        case mismatch
        case submit(old: String?, new: String)
    }

    let pinSet: Bool
    private(set) var phase: Phase
    private(set) var typed = ""
    private var oldPIN: String?
    private var firstPIN: String?

    init(pinSet: Bool) {
        self.pinSet = pinSet
        phase = pinSet ? .old : .first
    }

    var count: Int {
        typed.count
    }

    var isEmpty: Bool {
        typed.isEmpty
    }

    /// The pad's line for this entry.
    var prompt: String {
        switch phase {
        case .old: HearthHouseWords.old
        case .first: HearthHouseWords.pick
        case .again: HearthHouseWords.again
        }
    }

    /// Section 4 line 9: the arming sentence, with Cancel beside it, is on screen for the whole second entry of a first
    /// PIN, so it is drawn before its last digit can be typed (the fourth digit sends; nothing is drawn after that).
    var showsArming: Bool {
        !pinSet && phase == .again
    }

    mutating func back() {
        typed = String(typed.dropLast())
    }

    mutating func press(_ digit: Character) -> Outcome {
        guard digit.isASCII, digit.isNumber, typed.count < 4 else { return .none }

        typed.append(digit)
        guard typed.count == 4 else { return .none }

        let entry = typed
        typed = ""
        switch phase {
        case .old:
            oldPIN = entry
            phase = .first
            return .none

        case .first:
            firstPIN = entry
            phase = .again
            return .none

        case .again:
            let first = firstPIN
            let old = oldPIN
            firstPIN = nil
            guard entry == first else {
                // two entries that differ change nothing: back to the first entry (the old PIN, if any, is kept)
                phase = .first
                return .mismatch
            }

            oldPIN = nil
            phase = pinSet ? .old : .first
            return .submit(old: old, new: entry)
        }
    }

    /// Cancel, or a call returned: nothing is kept.
    mutating func clear() {
        typed = ""
        oldPIN = nil
        firstPIN = nil
        phase = pinSet ? .old : .first
    }
}
