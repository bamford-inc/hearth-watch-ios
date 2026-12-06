//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthWordsRules.swift: the rules of Words, the page at the gear, then House, then Filters, then
// Words (order 2026-11-16-1943-CJQ, F13) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check compiles it.
// The page reads GET /media/filter/words (the three groups and their counts, no entry) and, only when a group is tapped,
// GET /media/filter/words?group=<key> (that group's entries); a change is one POST /media/filter/words (order CJN). Every
// line on the page is the house's answer (section 4 line 24); the app's own words are the row's and the title's
// ("Words"), the count's word ("word" for one, "words" for many) and the one line for a house that does not answer.
// Nothing of the answer is written to the device or to a log line: a group's entries live in the page's memory while
// that group is open, and are dropped when it closes.
//

import Foundation

enum HearthWordsWords {
    /// Section 4 line 24: the row on the Filters page, and the page's title.
    static let words = "Words"
    /// The script has none for a house that does not answer here; the shape of section 4 line 4's pill sentence.
    static let unreachable = "Can't open the list until the house answers. It stays as it is."
}

/// One group of the list, as the house names and counts it. No entry.
struct HearthWordsGroup: Equatable, Hashable {
    let key: String
    let name: String
    let count: Int
}

/// The house's answer to the plain GET or to a POST: the groups with their counts, and the lines. Memory only.
struct HearthWordsAnswer: Equatable {

    var groups: [HearthWordsGroup] = []
    /// pad, top, add, move, remove (the plain GET); saved (a POST's "line").
    var lines: [String: String] = [:]
    var pinSet = false

    static func parse(_ data: Data?) -> HearthWordsAnswer? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gs = o["groups"] as? [[String: Any]] else { return nil }

        var a = HearthWordsAnswer()
        a.groups = gs.compactMap { g in
            guard let k = g["key"] as? String, let n = g["name"] as? String else { return nil }

            return HearthWordsGroup(key: k, name: n, count: (g["count"] as? Int) ?? 0)
        }
        a.lines = (o["lines"] as? [String: String]) ?? [:]
        if let saved = o["line"] as? String {
            a.lines["saved"] = saved
        }
        a.pinSet = o["pin_set"] as? Bool ?? false
        return a
    }

    /// The counts in the groups' order (for the Debug line: numbers only).
    var counts: String {
        groups.map { String($0.count) }.joined(separator: ",")
    }
}

enum HearthWordsRule {

    /// The Words row on the Filters page: an adult's phone only, on the person's own rows. A pinned profile's device (a
    /// boy's, the wall, the stand-in) never draws it, nor a phone whose reading has not come yet, nor a boy's rows
    /// opened from an adult's phone (the list is the house's, not his).
    static func showsRow(pinned: Bool?, other: Bool) -> Bool {
        pinned == false && !other
    }

    /// Section 4 line 24: "Strongest: 12 words"; one is "1 word".
    static func countLine(_ name: String, _ n: Int) -> String {
        "\(name): \(n) \(n == 1 ? "word" : "words")"
    }

    /// The query of a GET: none for the plain ask (the counts); a group only when one was tapped.
    static func query(group: String?) -> [URLQueryItem] {
        group.map { [URLQueryItem(name: "group", value: $0)] } ?? []
    }

    /// What the page draws of a group: its entries only while it is the open one; nothing for a closed group.
    static func shown(open: String?, key: String, entries: [String]) -> [String] {
        open == key ? entries : []
    }

    /// One group's entries from GET ?group=<key>, only when the answer is that group's.
    static func entries(_ data: Data?, group: String) -> [String]? {
        guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              o["group"] as? String == group, let e = o["entries"] as? [String] else { return nil }

        return e
    }

    /// Move to: the groups a word can go to (every group but the one it is in), in the house's order.
    static func targets(_ groups: [HearthWordsGroup], from: String) -> [HearthWordsGroup] {
        groups.filter { $0.key != from }
    }

    /// The typed word as the house reads it (lower case, one space between parts, a curly apostrophe plain).
    static func cleaned(_ typed: String) -> String {
        typed.replacing("\u{2019}", with: "'")
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    enum Change: Equatable {
        case add(word: String, group: String)
        case move(word: String, to: String)
        case remove(word: String, from: String)

        /// For the Debug line: the kind of change, never the word.
        var kind: String {
            switch self {
            case .add: "add"
            case .move: "move"
            case .remove: "remove"
            }
        }
    }

    /// POST /media/filter/words {action, word, group, pin?}: move names where it goes, remove the group it is in.
    static func body(_ c: Change, pin: String?) -> [String: String] {
        var b: [String: String] = switch c {
        case let .add(word, group): ["action": "add", "word": word, "group": group]
        case let .move(word, to): ["action": "move", "word": word, "group": to]
        case let .remove(word, from): ["action": "remove", "word": word, "group": from]
        }
        if let pin {
            b["pin"] = pin
        }
        return b
    }
}
