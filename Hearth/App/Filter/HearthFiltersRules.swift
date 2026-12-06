//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthFiltersRules.swift: the rules of Filters, the page at the gear, then House, then Filters
// (order 2026-11-16-1943-CJO, F12) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check compiles it.
// Every row, line and word of a row comes from the house's answer (GET /media/filter/settings, order CJB): the app keeps
// no copy of a row, a position, a level word or a line, and nothing of the answer is written to the device. The app's own
// words are the page's and the rows' labels the answer does not carry (Filters, For, Me, Reset), the stand-in's name
// on a screen (Walk, order CJF) and the one line for a house that does not answer (USER-SCRIPT.md section 6 item 3c).
//

import Foundation

enum HearthFiltersWords {
    /// The row in House and the page's title (Job 8 step 2: "The gear in Hearth Watch, then House, then Filters").
    static let filters = "Filters"
    static let forRow = "For"
    static let me = "Me"
    static let reset = "Reset"
    /// Section 4 line 16: when the house cannot answer, on the Filters page.
    static let unreachable = "Can't change the rows until the house answers. They stay as they are."
}

/// The house's answer to GET /media/filter/settings, as the page draws it. Memory only.
struct HearthFiltersAnswer: Equatable {

    struct Row: Equatable, Hashable {
        let key: String
        let name: String
        let position: String
        let line: String
    }

    struct Choice: Equatable, Hashable {
        let name: String
        let line: String
        /// A level word's rows (presets only): what Clean to sets each row to.
        var rows: [String: String] = [:]
    }

    var user = ""
    var inForce = "family"
    var rows: [Row] = []
    var positions: [Choice] = []
    var presets: [Choice] = []
    /// The page's lines: top, set (only once a PIN exists), clean_to, clean_to_line, reset, foot, name_slot.
    var lines: [String: String] = [:]
    var pinSet = false
    var forList: [String] = []
    /// A pinned profile's own device: the house hands it its rows and nothing else (no line, no for, no presets).
    /// Not the answer's `pinned`, which also marks a boy's rows opened from an adult's phone.
    var pinned = false

    static func parse(_ data: Data?) -> HearthFiltersAnswer? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = o["rows"] as? [[String: Any]] else { return nil }

        var a = HearthFiltersAnswer()
        a.user = o["user"] as? String ?? ""
        a.inForce = o["in_force"] as? String ?? "family"
        let cats = (o["categories"] as? [[String: Any]]) ?? []
        let lineOf = Dictionary(
            cats.compactMap { c -> (String, String)? in
                guard let k = c["key"] as? String else { return nil }

                return (k, c["line"] as? String ?? "")
            },
            uniquingKeysWith: { a, _ in a }
        )
        let nameOf = Dictionary(
            cats.compactMap { c -> (String, String)? in
                guard let k = c["key"] as? String, let n = c["name"] as? String else { return nil }

                return (k, n)
            },
            uniquingKeysWith: { a, _ in a }
        )
        // the rows in the order of the answer, which is the page's order
        a.rows = rows.compactMap { r in
            guard let k = r["key"] as? String, let p = r["position"] as? String else { return nil }

            return Row(key: k, name: r["name"] as? String ?? nameOf[k] ?? k, position: p, line: lineOf[k] ?? "")
        }
        a.positions = ((o["positions"] as? [[String: Any]]) ?? []).compactMap {
            guard let n = $0["name"] as? String else { return nil }

            return Choice(name: n, line: $0["line"] as? String ?? "")
        }
        a.presets = ((o["presets"] as? [[String: Any]]) ?? []).compactMap {
            guard let n = $0["level"] as? String else { return nil }

            return Choice(name: n, line: $0["line"] as? String ?? "", rows: ($0["rows"] as? [String: String]) ?? [:])
        }
        a.lines = (o["lines"] as? [String: String]) ?? [:]
        a.pinSet = o["pin_set"] as? Bool ?? false
        a.forList = (o["for"] as? [String]) ?? []
        // a pinned device's own answer carries no lines; an adult's view of a boy's rows says pinned of the boy, not of
        // this device, and is drawn
        a.pinned = o["lines"] == nil
        return a
    }

    /// The positions of the six rows, by key.
    var byKey: [String: String] {
        Dictionary(rows.map { ($0.key, $0.position) }, uniquingKeysWith: { a, _ in a })
    }
}

/// One entry of For: Me (no key), or a pinned profile by its first name.
struct HearthFiltersPerson: Equatable, Hashable {
    let key: String?
    let name: String
}

enum HearthFiltersRule {

    /// The grown-ups of the house: never an entry of For, whatever an answer holds.
    static let adults = Set(HearthConfig.adults)
    /// The walk recipe's pinned stand-in (order CJF): its name on a screen is "Walk", nobody's.
    static let standIn = "walkpinned"
    static let standInName = "Walk"

    /// The Filters row in House: an adult's phone only. A pinned profile's device (a boy's, the wall, the stand-in) never
    /// draws it, and neither does a phone whose reading has not come yet.
    static func showsRow(pinned: Bool?) -> Bool {
        pinned == false
    }

    /// The six rows in the page's order: the answer's order, as the house sends it.
    static func pageRows(_ a: HearthFiltersAnswer) -> [HearthFiltersAnswer.Row] {
        a.pinned ? [] : a.rows
    }

    /// Section 4 line 16: the mode line shows only once a PIN exists (the house sends it only then), never on a boy's rows.
    static func modeLine(_ a: HearthFiltersAnswer, other: Bool) -> String? {
        guard !other, a.pinSet, let s = a.lines["set"], !s.isEmpty else { return nil }

        return s
    }

    /// A pinned profile's first name on a screen: the stand-in reads Walk; a boy's user name capitalised.
    static func name(_ key: String) -> String {
        key == standIn ? standInName : HearthSwitchRule.person(key)
    }

    /// For: Me, then each pinned profile the house lets this person open, never an adult and never the person.
    static func people(_ a: HearthFiltersAnswer) -> [HearthFiltersPerson] {
        [HearthFiltersPerson(key: nil, name: HearthFiltersWords.me)]
            + a.forList
            .filter { !adults.contains($0.lowercased()) && $0 != a.user }
            .map { HearthFiltersPerson(key: $0, name: name($0)) }
    }

    /// A line of the house's with the name put in its slot ("<name>'s rows. ...").
    static func named(_ line: String, _ name: String, slot: String = "<name>") -> String {
        line.replacing(slot, with: name)
    }

    /// The order of the positions, from the answer: a later one takes more out.
    static func rank(_ position: String, in a: HearthFiltersAnswer) -> Int {
        a.positions.firstIndex { $0.name == position } ?? 0
    }

    /// True when any row would take less out after than before.
    static func looser(_ before: [String: String], _ after: [String: String], in a: HearthFiltersAnswer) -> Bool {
        before.contains { k, p in rank(after[k] ?? p, in: a) < rank(p, in: a) }
    }

    enum Action: Equatable {
        case move(key: String, position: String)
        case cleanTo(level: String)
        case reset
    }

    /// The rows an action would leave, read from the answer (the house's answer to the POST is what is drawn).
    static func after(_ action: Action, _ a: HearthFiltersAnswer) -> [String: String] {
        var out = a.byKey
        switch action {
        case let .move(key, position):
            out[key] = position

        case let .cleanTo(level):
            let rows = a.presets.first { $0.name == level }?.rows ?? [:]
            for k in out.keys {
                out[k] = rows[k] ?? out[k]
            }

        case .reset:
            if let off = a.positions.first?.name {
                for k in out.keys {
                    out[k] = off
                }
            }
        }
        return out
    }

    /// Section 4 line 17: whether a change asks for the house PIN. Before a PIN exists, nothing does. Taking more out is
    /// free, by a row, by Clean to or by Reset; taking less out asks. A boy's rows (other) are opened behind the PIN, and
    /// once open they move both ways with the PIN the page holds until it closes.
    static func asks(_ action: Action, _ a: HearthFiltersAnswer, other: Bool) -> Bool {
        guard a.pinSet else { return false }

        if other {
            return true
        }
        return looser(a.byKey, after(action, a), in: a)
    }

    /// POST /media/filter/settings {action, category?, position?, level?, for?, pin?}.
    static func body(_ action: Action, other: String?, pin: String?) -> [String: String] {
        var b: [String: String] = switch action {
        case let .move(key, position): ["action": "move", "category": key, "position": position]
        case let .cleanTo(level): ["action": "clean_to", "level": level]
        case .reset: ["action": "reset"]
        }
        if let other {
            b["for"] = other
        }
        if let pin {
            b["pin"] = pin
        }
        return b
    }

    enum Outcome: Equatable {
        /// 200: the house's answer, which the page draws.
        case done
        /// 403 pin_needed: the pad, with the house's line under it.
        case pad(String)
        /// A wrong PIN, the lock-out or a refusal, in the house's words.
        case sentence(String)
        /// No answer.
        case unreachable
    }

    static func outcome(status: Int, data: Data?) -> Outcome {
        let o = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let error = o?["error"] as? String
        switch status {
        case 200: return .done
        case 0, 502, 503, 504: return .unreachable
        case 403 where o?["pin_needed"] as? Bool == true: return .pad(error ?? "")
        default: return error.map { .sentence($0) } ?? .unreachable
        }
    }
}
