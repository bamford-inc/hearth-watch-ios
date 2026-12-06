//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSeriesShelf.swift: a film series on the home (order 2026-11-17-0038-CLC, house media C6) [via
// Engineer]. Ours, MPL-2.0. Recently Added and Latest Movies draw a film of a series as that series' tile, once, at the
// place of its first film in the row, from order CLB's one read as the person signed in (HearthSeries.swift). The tile
// is order CLA's first-ranked render, series-tile-2: the series' own picture (with none, its first film's poster) with
// two soft card edges behind it, the name, and the count under it. The kept shelf keeps the tiles with the mode that
// drew them and the map beside them (HearthShelf.swift). The rules: HearthSeriesShelfRules.swift.
//

import JellyfinAPI
import SwiftUI

// MARK: - The count under a tile's name

/// The count of each tile the home drew in the mode the phone is in now. Read by the poster's subtitle, which upstream
/// calls off the main actor, so it sits behind a lock.
final class HearthSeriesTiles: @unchecked Sendable {

    static let shared = HearthSeriesTiles()

    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    /// Order DQG: under a stop time, each series' films that end in time (HearthStopFit); nil with none standing.
    private var stopCounts: [String: Int]?

    func setStop(_ c: [String: Int]?) {
        lock.lock()
        stopCounts = c
        lock.unlock()
    }

    func stopCount(_ id: String) -> Int?? {
        lock.lock()
        defer { lock.unlock() }
        return stopCounts.map { $0[id] }
    }

    func set(_ c: [String: Int]) {
        lock.lock()
        counts = c
        lock.unlock()
    }

    func count(_ id: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return counts[id]
    }

    /// "6 films" under a tile's name: only a series tile the home drew in this mode, with the count it drew.
    static func words(_ item: BaseItemDto) -> String? {
        guard item.type == .boxSet, let id = item.id, let n = item.childCount, n >= 2, shared.count(id) == n else { return nil }

        if let under = shared.stopCount(id) { // order DQG: a stop time stands
            return HearthStopFitRule.tileCount(under ?? 0)
        }
        return HearthSeriesRule.countWords(n)
    }
}

// MARK: - The two rows

@MainActor
enum HearthSeriesShelf {

    /// The person the home's rows were last drawn for: the kept shelf asks again as that person.
    private static var session: UserSession?
    /// The series already drawn on earlier pages of one row, by the row.
    private static var placed: [String: Set<String>] = [:]
    /// A series with no picture of its own: its first film's poster, by mode and series.
    private static var stand: [String: (id: String, tag: String?)] = [:]

    /// Recently Added (upstream's row of the home, an item list with no parent of its own). Any other list as it came.
    static func recentlyAdded(
        _ patches: [ItemPatch],
        parent: BaseItemDto,
        filters: ItemFilterCollection,
        pageState: LibraryPageState
    ) async -> [ItemPatch] {
        guard parent.id == nil, parent.name == L10n.recentlyAdded.localizedCapitalized, filters.query == nil else {
            return patches
        }

        return await row(patches, kind: .recentlyAdded, key: "recently-added", pageState: pageState)
    }

    /// Latest Movies (upstream's latest row of a library).
    static func latest(_ patches: [ItemPatch], libraryID: String?, pageState: LibraryPageState) async -> [ItemPatch] {
        await row(patches, kind: .latest, key: "latest-" + (libraryID ?? "-"), pageState: pageState)
    }

    private static func row(
        _ patches: [ItemPatch],
        kind: HearthShelfRowKind,
        key: String,
        pageState: LibraryPageState
    ) async -> [ItemPatch] {
        guard let read = try? await HearthSeriesStore.shared.read(pageState.userSession) else { return patches }

        let mode = HearthReach.shared.freshMode ?? "-"
        let counts = HearthSeriesShelfRule.counts(read.entries)
        session = pageState.userSession
        HearthSeriesTiles.shared.set(counts)

        let rows = patches.map { p in
            p.value.type == .boxSet ? HearthSeriesRow.series(p.value.id ?? "") : .film(p.value.id ?? "")
        }
        let byID = Dictionary(patches.map { ($0.value.id ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        var done = pageState.pageOffset == 0 ? [] : (placed[key] ?? [])
        let arranged = HearthSeriesShelfRule.collapse(rows, kind: kind, map: read.map, placed: &done)
        placed[key] = done

        var out: [ItemPatch] = []
        for row in arranged {
            switch row {
            case let .film(id):
                if let p = byID[id] {
                    out.append(p)
                }

            case let .series(id):
                if let p = await tile(id, read: read, count: counts[id], mode: mode, session: pageState.userSession) {
                    out.append(p)
                }
            }
        }
        return out
    }

    /// The tile: the house's own series item with the name the script says, the count it carries, and, where the house
    /// holds no picture of the series, its first film's poster as this person sees it.
    private static func tile(
        _ id: String,
        read: HearthSeriesStore.Read,
        count: Int?,
        mode: String,
        session: UserSession
    ) async -> ItemPatch? {
        guard let count, let entry = read.entries.first(where: { $0.id == id }), var dto = read.rows[id]?.value else {
            return nil
        }

        dto.childCount = count
        if dto.imageTags?["Primary"] == nil, let first = HearthSeriesRule.ordered(entry.films).first {
            let key = mode + "|" + id
            if stand[key]?.id != first.id {
                let films = await (try? HearthSeriesStore.films(of: id, session: session)) ?? []
                stand[key] = (first.id, films.first { $0.id == first.id }?.imageTags?["Primary"])
            }
            dto.parentPrimaryImageItemID = stand[key]?.id
            dto.parentPrimaryImageTag = stand[key]?.tag
        }
        return try? ItemPatch.snapshot(dto)
    }

    /// The map to keep beside the rows of the mode the house said: the one read asked again as the person, now (the
    /// house's answer in the mode it is in), so a tile that mode may not show is never kept in its folder. With no
    /// answer, none, and then no tile is kept.
    static func keptMap() async -> [String: String] {
        guard let session, let read = try? await HearthSeriesStore.shared.read(session) else { return [:] }

        return read.map
    }

    /// The count a kept item carries: a tile's (the count the home drew it with), else nil.
    nonisolated static func keptCount(_ item: BaseItemDto) -> Int? {
        guard item.type == .boxSet, let id = item.id else { return nil }

        return HearthSeriesTiles.shared.count(id)
    }

    static func isTile(_ item: Any) -> Bool {
        let dto = (item as? BaseItemDto) ?? (item as? ItemEntry)?.snapshot
        guard let dto else { return false }

        return HearthSeriesTiles.words(dto) != nil
    }
}

// MARK: - The tile's look (render series-tile-2: two soft card edges behind the picture)

struct HearthSeriesCardEdges: View {

    var corner: CGFloat = 8

    var body: some View {
        ZStack(alignment: .trailing) {
            edge
                .padding(.vertical, 9)
                .offset(x: 8)
            edge
                .padding(.vertical, 4.5)
                .offset(x: 4)
        }
        .accessibilityHidden(true)
    }

    private var edge: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(HearthPalette.card)
            .overlay(RoundedRectangle(cornerRadius: corner).stroke(HearthPalette.hairline, lineWidth: 1))
    }
}

@MainActor
extension View {

    /// The edges behind a tile's picture (upstream's poster button, one line).
    @ViewBuilder
    func hearthSeriesEdges(_ item: Any) -> some View {
        if HearthSeriesShelf.isTile(item) {
            background(alignment: .trailing) { HearthSeriesCardEdges() }
        } else {
            self
        }
    }

    /// The tile's mark for the walk (upstream's poster button, one line).
    @ViewBuilder
    func hearthSeriesTileID(_ item: Any) -> some View {
        if HearthSeriesShelf.isTile(item) {
            accessibilityIdentifier("hw.series.tile")
        } else {
            self
        }
    }
}
