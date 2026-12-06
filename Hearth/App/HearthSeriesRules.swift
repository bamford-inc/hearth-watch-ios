//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSeriesRules.swift: a film series, its rules as plain code (order 2026-11-17-0038-CLB, house media
// C5) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check compiles it beside its cases. USER-SCRIPT.md
// section 4 line 28 and section 5c group M; the plan note's last section, "A film series is one tile, listed first to
// last (the owner 2026-11-16)". Whatever the house answers the person signed in is the whole truth: these rules never work out
// what a level hides, they only shape the house's answer.
//

import Foundation

/// One film of a series as the house answered the person signed in.
struct HearthSeriesFilm: Equatable {
    let id: String
    let title: String
    let premiere: Date?
    let year: Int?
    /// Order DQG: its running time and its kept place, for the stop time's rule.
    var runTimeTicks: Int?
    var placeTicks: Int?
}

/// One series as the house answered the person signed in: its own id, the house's name, the films in the answer.
struct HearthSeriesEntry: Equatable {
    let id: String
    let houseName: String
    let films: [HearthSeriesFilm]
}

/// What a series is to the person: one tile with its count, one film alone, or nothing.
enum HearthSeriesShape: Equatable {
    case series(count: Int)
    case film(id: String)
    case nothing
}

/// A row of a list, by its id: a film or a series.
enum HearthSeriesRow: Equatable, Hashable {
    case film(String)
    case series(String)
}

enum HearthSeriesRule {

    /// The house's name without a last word "Collection" (script section 4 line 28); nothing is put in its place.
    static func name(_ houseName: String) -> String {
        let trimmed = houseName.trimmingCharacters(in: .whitespaces)
        let words = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        guard words.count > 1, words.last == "Collection" else { return trimmed }

        return words.dropLast().joined(separator: " ")
    }

    /// The count under the name: the number of films in the answer, never a count field the house sends.
    static func countWords(_ n: Int) -> String {
        "\(n) films"
    }

    /// One film's year as a row shows it: the house's year, else its release date's.
    static func year(_ f: HearthSeriesFilm) -> Int? {
        if let y = f.year {
            return y
        }
        guard let d = f.premiere else { return nil }

        return utc.component(.year, from: d)
    }

    /// One row a film: the same id once, and two rows of one title and one year are one film in several versions.
    static func onePerFilm(_ films: [HearthSeriesFilm]) -> [HearthSeriesFilm] {
        var ids = Set<String>()
        var titled = Set<String>()
        var out: [HearthSeriesFilm] = []
        for f in films {
            let key = f.title.lowercased() + "|" + (year(f).map(String.init) ?? "-")
            guard !ids.contains(f.id), !titled.contains(key) else { continue }

            ids.insert(f.id)
            titled.insert(key)
            out.append(f)
        }
        return out
    }

    /// First to last: release date ascending; a film with no date takes 1 January of its year; the same date, or none
    /// and the same year, by title. A film with neither goes last, by title.
    static func ordered(_ films: [HearthSeriesFilm]) -> [HearthSeriesFilm] {
        onePerFilm(films).sorted { a, b in
            let ka = sortDate(a), kb = sortDate(b)
            if ka != kb {
                return ka < kb
            }
            let ta = a.title.lowercased(), tb = b.title.lowercased()
            return ta != tb ? ta < tb : a.id < b.id
        }
    }

    static func sortDate(_ f: HearthSeriesFilm) -> Date {
        if let d = f.premiere {
            return d
        }
        if let y = f.year, let d = utc.date(from: DateComponents(year: y, month: 1, day: 1)) {
            return d
        }
        return .distantFuture
    }

    /// Two or more films the person may see: a series. One: that film alone. None: nothing.
    static func shape(_ films: [HearthSeriesFilm]) -> HearthSeriesShape {
        let one = onePerFilm(films)
        switch one.count {
        case 0: return .nothing
        case 1: return .film(id: one[0].id)
        default: return .series(count: one.count)
        }
    }

    /// The map of film to series, for the series that are series to this person (two or more films).
    static func map(_ entries: [HearthSeriesEntry]) -> [String: String] {
        var m: [String: String] = [:]
        for e in entries {
            guard case .series = shape(e.films) else { continue }

            for f in e.films where m[f.id] == nil {
                m[f.id] = e.id
            }
        }
        return m
    }

    /// The series that are series to this person, by id.
    static func shown(_ entries: [HearthSeriesEntry]) -> Set<String> {
        Set(entries.filter {
            if case .series = shape($0.films) {
                true
            } else {
                false
            }
        }
        .map(\.id))
    }

    /// The Movies list: a series once, at the place of the first of its films in the list, and none of its films
    /// beside it. `placed` carries the series already drawn on an earlier page of the same list.
    static func arrangeList(_ rows: [HearthSeriesRow], map: [String: String], shown: Set<String>, placed: inout Set<String>)
        -> [HearthSeriesRow]
    {
        var out: [HearthSeriesRow] = []
        for row in rows {
            switch row {
            case let .film(id):
                if let s = map[id] {
                    if !placed.contains(s) {
                        placed.insert(s)
                        out.append(.series(s))
                    }
                } else {
                    out.append(row)
                }

            case let .series(s):
                if shown.contains(s), !placed.contains(s) {
                    placed.insert(s)
                    out.append(row)
                }
            }
        }
        return out
    }

    /// Search: the series whose name holds what was typed come first, then the house's own answer, films by their own
    /// titles. Only series that are series to this person are ever added.
    static func arrangeSearch(query: String, entries: [HearthSeriesEntry], rows: [HearthSeriesRow]) -> [HearthSeriesRow] {
        let hits = entries
            .filter { matches(query: query, name: name($0.houseName)) && shown([$0]).isNotEmptySet }
            .sorted { name($0.houseName).lowercased() < name($1.houseName).lowercased() }
            .map { HearthSeriesRow.series($0.id) }
        let rest = rows.filter {
            if case .series = $0 {
                false
            } else {
                true
            }
        }
        return hits + rest
    }

    /// The name holds what was typed, case and accent blind.
    static func matches(query: String, name: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return false }

        return name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}

private extension Set {
    var isNotEmptySet: Bool {
        !isEmpty
    }
}
