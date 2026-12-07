//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// Order GAQ (Hearth Watch G11, 2026-12-06) [via Ultra]: People on the owner's House page: who has asked, let in at a level,
// take out, open again, and each person's month. Rulings: the owner 2026-11-17 (ledger A0251), family members only, by
// invitation, his alone; 2026-12-03 (A0560, A0561), never true public, each a sign-in of their own at a level he sets
// per person. Script: USER-SCRIPT.md section 4 lines 66 and 67, Jobs 13 and 14, section 5h groups AC (steps 294 to
// 302) and AE (steps 313 to 319). Everything is keyed on the house's answers (GET /media/people's rows and codes),
// never on its sentences. Hearth/Check compiles this file and compares every sentence with the script.

/// The script's words, letter for letter (section 4 lines 66 and 67, steps 294 to 300 and 313 to 318).
enum HearthPeopleWords {
    /// Line 66.
    static let head = "People"
    static let nobody = "Nobody outside the house has asked."
    static let asking = "Asking to come in"
    static let letInHead = "Let in"
    static let askFirst = "Ask them for their two words first."
    static let level = "Level"
    static let letIn = "Let in"
    static let cancel = "Cancel"
    static let addsPhone = "Adds this phone to their profile."
    static let ceiling = "Eight people is the most the house lets in."
    static let cantLetIn = "Can't let anyone in until the house answers."
    /// Line 67.
    static let lowerNever = "They can set themselves lower, never higher."
    static let takeOut = "Take out"
    static let takeOutBody = "A film they are watching stops. Their profile is kept."
    static let takenOut = "Taken out"
    static let openAgain = "Open again"
    static let cantChange = "Can't change this until the house answers."
    /// Step 19's order, the five level words; the let-in sheet opens on Up to PG-13 (line 66).
    static let levels = ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]
    static let startLevel = "Up to PG-13"

    static func letInTitle(_ name: String) -> String {
        "Let \(name) in?"
    }

    static func samePerson(_ name: String) -> String {
        "Same person as \(name)"
    }

    static func isLetIn(_ name: String) -> String {
        "\(name) is let in. Their phone opens by itself."
    }

    static func takeOutTitle(_ name: String) -> String {
        "Take \(name) out?"
    }

    static func isOpenAgain(_ name: String) -> String {
        "\(name) is open again."
    }

    /// "1 device", "2 devices".
    static func devices(_ n: Int) -> String {
        n == 1 ? "1 device" : "\(max(0, n)) devices"
    }

    /// The month to one decimal, "0.0 GB this month" before anything is played.
    static func month(_ gb: Double) -> String {
        String(format: "%.1f GB this month", max(0, gb))
    }

    /// A let-in person's line: "Up to PG-13, 1 device, 12.4 GB this month" (the level the owner set).
    static func personLine(level: String, devices n: Int, gb: Double) -> String {
        "\(level), \(devices(n)), \(month(gb))"
    }

    /// The foot of the group, once a person is let in.
    static func foot(_ gb: Double) -> String {
        String(format: "People outside the house this month: %.1f GB", max(0, gb))
    }

    /// The kind of device the ask came from: the model the phone sent with its ask ("iPhone", "iPad").
    static func kind(_ deviceName: String) -> String {
        deviceName.lowercased().hasPrefix("ipad") ? "iPad" : "iPhone"
    }

    /// The ask's third line: "iPhone, asked 7:42 PM"; on a later day "asked yesterday", then "asked 3 days ago".
    static func asked(deviceName: String, at: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 0
        let when: String
        switch days {
        case ..<1:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.dateFormat = "h:mm a"
            f.amSymbol = "AM"
            f.pmSymbol = "PM"
            when = "asked " + f.string(from: at)

        case 1:
            when = "asked yesterday"

        default:
            when = "asked \(days) days ago"
        }
        return "\(kind(deviceName)), \(when)"
    }
}

/// One row of GET /media/people: an ask waiting, a person let in, or a person taken out.
struct HearthPeopleRow: Equatable, Identifiable {

    enum State: String, Equatable {
        case waiting
        case letIn = "in"
        case shut
    }

    let id: String
    let name: String
    let state: State
    /// The level the owner set (a person's row), as the house's level word.
    let level: String?
    let devices: Int
    /// The house's two words (an ask's row).
    let words: [String]
    let monthGB: Double
    /// When the ask was made, and the model the phone sent with it (an ask's row; absent from a house that does not
    /// send them, and then the third line is not drawn).
    let asked: Date?
    let deviceName: String
}

/// The house's list and its total.
struct HearthPeopleList: Equatable {
    let rows: [HearthPeopleRow]
    let totalGB: Double

    var asks: [HearthPeopleRow] {
        rows.filter { $0.state == .waiting }
    }

    var people: [HearthPeopleRow] {
        rows.filter { $0.state != .waiting }
    }

    func row(_ id: String) -> HearthPeopleRow? {
        rows.first { $0.id == id }
    }
}

/// One part of the group, top to bottom.
enum HearthPeoplePart: Equatable {
    case nobody
    case askingHead
    case ask(String)
    case letInHead
    case person(String)
    case foot
}

/// What the house answered to a let-in or a change on a person's row.
enum HearthPeopleAnswer: Equatable {
    case done
    /// 409: the eighth person is in; the ask stays.
    case ceiling
    /// 404: the ask or the person is gone; the list is read again.
    case gone
    /// No answer, or one this build does not know.
    case unreachable
}

enum HearthPeopleRule {

    /// Whether the group is drawn and the people route asked at all: the house's admin mark (the away figure only the
    /// admin-marked phone is given, `HearthHouseRule.admin`) or the house's `people` mark on GET /media/switch (the
    /// trial admin mark). Any other phone draws nothing and sends nothing to /media/people.
    static func shows(_ switchAnswer: [String: Any]) -> Bool {
        (switchAnswer["people"] as? Bool) == true || HearthHouseRule.admin(switchAnswer)
    }

    /// GET /media/people's answer: {"people": [{id, name, state, level, devices, words, month_gb, asked?,
    /// device_name?}], "total_gb"}. A row of a state this build does not know is left out.
    static func parse(_ data: Data?) -> HearthPeopleList? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = o["people"] as? [[String: Any]] else { return nil }

        let rows = raw.compactMap { r -> HearthPeopleRow? in
            guard let id = r["id"] as? String, let s = r["state"] as? String, let state = HearthPeopleRow.State(rawValue: s)
            else { return nil }

            let asked = (r["asked"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            return HearthPeopleRow(
                id: id,
                name: (r["name"] as? String) ?? "",
                state: state,
                level: r["level"] as? String,
                devices: (r["devices"] as? NSNumber)?.intValue ?? 0,
                words: (r["words"] as? [String]) ?? [],
                monthGB: (r["month_gb"] as? NSNumber)?.doubleValue ?? 0,
                asked: asked,
                deviceName: (r["device_name"] as? String) ?? ""
            )
        }
        return HearthPeopleList(rows: rows, totalGB: (o["total_gb"] as? NSNumber)?.doubleValue ?? 0)
    }

    /// Line 66: with nobody asking and nobody let in, one line; neither head is drawn with nothing under it; the foot
    /// once a person is let in.
    static func parts(_ list: HearthPeopleList) -> [HearthPeoplePart] {
        if list.asks.isEmpty, list.people.isEmpty {
            return [.nobody]
        }
        var out: [HearthPeoplePart] = []
        if !list.asks.isEmpty {
            out.append(.askingHead)
            out += list.asks.map { .ask($0.id) }
        }
        if !list.people.isEmpty {
            out.append(.letInHead)
            out += list.people.map { .person($0.id) }
            out.append(.foot)
        }
        return out
    }

    /// A person's row's second line: the level the owner set, the devices and the month; taken out, "Taken out".
    static func personLine(_ r: HearthPeopleRow) -> String {
        r.state == .shut ? HearthPeopleWords.takenOut
            : HearthPeopleWords.personLine(level: r.level ?? HearthPeopleWords.startLevel, devices: r.devices, gb: r.monthGB)
    }

    /// The house offers "Same person as" only where the ask's name is that of a person already let in.
    static func match(_ ask: HearthPeopleRow, in list: HearthPeopleList) -> HearthPeopleRow? {
        let key = ask.name.trimmingCharacters(in: .whitespaces).lowercased()
        return list.people.first { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == key }
    }

    /// The let-in's body: the ask and the level, or the ask and the person it joins (no level: the person's own stands).
    static func letInBody(ask: String, level: String, sameAs: String?) -> [String: String] {
        if let sameAs {
            return ["ask": ask, "same_as": sameAs]
        }
        return ["ask": ask, "level": level]
    }

    static func letInAnswer(status: Int) -> HearthPeopleAnswer {
        switch status {
        case 200: .done
        case 409: .ceiling
        case 404: .gone
        default: .unreachable
        }
    }

    static func changeAnswer(status: Int) -> HearthPeopleAnswer {
        switch status {
        case 200: .done
        case 404: .gone
        default: .unreachable
        }
    }

    /// The line under the let-in sheet's buttons for an answer; none when it went through.
    static func letInLine(_ a: HearthPeopleAnswer) -> String? {
        switch a {
        case .done, .gone: nil
        case .ceiling: HearthPeopleWords.ceiling
        case .unreachable: HearthPeopleWords.cantLetIn
        }
    }

    /// The line on a person's sheet for an answer; none when it went through.
    static func changeLine(_ a: HearthPeopleAnswer) -> String? {
        a == .unreachable ? HearthPeopleWords.cantChange : nil
    }

    /// The three-second line, in seconds.
    static let flash: Double = 3
}
