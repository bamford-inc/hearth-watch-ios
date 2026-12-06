//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSeriesShelfRules.swift: a film series on the home's rows and on the kept shelf, its rules as plain
// code (order 2026-11-17-0038-CLC, house media C6) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check
// compiles it beside its cases. USER-SCRIPT.md section 4 line 28 and section 5c group M steps 130 to 133, 139 and 142;
// the plan note's last section, "Where a series is one tile". The map of film to series and the rule of what a series
// is to a person are order CLB's (HearthSeriesRules.swift); these rules only place its tiles in a row and keep them.
//

import Foundation

/// The rows of the home, by what they hold.
enum HearthShelfRowKind: Equatable {
    case resume
    case nextUp
    case recentlyAdded
    case latest
    case other
}

enum HearthSeriesShelfRule {

    /// Recently Added and Latest Movies draw a series once. Continue watching, Next Up and every other row never:
    /// a person goes back to a film, not to a series.
    static func collapses(_ kind: HearthShelfRowKind) -> Bool {
        kind == .recentlyAdded || kind == .latest
    }

    /// One row of the home: each film of a series this person may see is drawn as that series' tile, once, at the place
    /// of its first film in the row. `placed` carries the series already drawn on an earlier page of the same row.
    static func collapse(
        _ rows: [HearthSeriesRow],
        kind: HearthShelfRowKind,
        map: [String: String],
        placed: inout Set<String>
    ) -> [HearthSeriesRow] {
        guard collapses(kind) else { return rows }

        return HearthSeriesRule.arrangeList(rows, map: map, shown: Set(map.values), placed: &placed)
    }

    /// The count each tile carries: the films of the house's answer to this person, only for a series that is a series
    /// to them (two or more).
    static func counts(_ entries: [HearthSeriesEntry]) -> [String: Int] {
        var out: [String: Int] = [:]
        for e in entries {
            if case let .series(n) = HearthSeriesRule.shape(e.films) {
                out[e.id] = n
            }
        }
        return out
    }

    /// The rows kept for one mode: a tile only for a series of the map kept beside them, which is the map that mode
    /// drew with. A film is kept as it was drawn.
    static func keptRows(_ rows: [KeptRow], map: [String: String]) -> [KeptRow] {
        let series = Set(map.values)
        return rows.map { row in
            var r = row
            r.items = row.items.filter { $0.films == nil || series.contains($0.id) }
            return r
        }
    }

    /// What a kept shelf may draw in the mode the phone is in now: nothing kept in another mode, and of its tiles only
    /// those of the map kept beside it.
    static func drawable(_ kept: KeptShelf?, mode: String?) -> KeptShelf? {
        guard var kept, let mode, kept.mode == mode else { return nil }

        kept.rows = keptRows(kept.rows, map: kept.series ?? [:])
        return kept
    }

    /// The tiles a kept shelf holds (the walk's read of the Family file counts these).
    static func tiles(_ kept: KeptShelf) -> Int {
        kept.rows.reduce(0) { $0 + $1.items.count(where: { $0.films != nil }) }
    }
}
