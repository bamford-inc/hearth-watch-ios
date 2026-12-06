//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSeries.swift: a film series, in the app (order 2026-11-17-0038-CLB, house media C5) [via Engineer].
// Ours, MPL-2.0. The one read (as the person signed in: which series that person may see and each one's films, kept as
// a map of film to series for the mode the house said), the series' page (upstream's own item page; its head as order
// CLA's picked render series-page-head-3 draws it, the films one under another, first to last), and the Movies list
// and search arranged by that map. The rules are Hearth/App/HearthSeriesRules.swift; the home's rows are order CLC's.
//

import JellyfinAPI
import SwiftUI

// MARK: - The one read

@MainActor
final class HearthSeriesStore {

    static let shared = HearthSeriesStore()

    struct Read {
        let mode: String
        let at: Date
        let entries: [HearthSeriesEntry]
        let map: [String: String]
        let shown: Set<String>
        /// Each series as a list row draws it: the house's own item with the name the script says.
        let rows: [String: ItemPatch]
    }

    private var last: Read?
    /// Order DQG: the last read, for the stop time's count of a series' films that end in time.
    var lastRead: Read? {
        last
    }

    /// The series already drawn on earlier pages of one Movies list, by the list's id.
    var placed: [String: Set<String>] = [:]

    private init() {}

    /// The mode the house said for this person: a switch move reads again.
    static var modeKey: String {
        let r = HearthSwitch.shared.reading
        return "\(r?.mode ?? "-")/\(r?.level ?? "-")"
    }

    /// As the person signed in: every series the house shows that person, and each one's films. Kept 20 seconds.
    func read(_ session: UserSession) async throws -> Read {
        let mode = Self.modeKey
        if let last, last.mode == mode, Date().timeIntervalSince(last.at) < 20 {
            return last
        }

        var p = Paths.GetItemsParameters()
        p.userID = session.user.id
        p.includeItemTypes = [.boxSet]
        p.isRecursive = true
        p.fields = PosterSubtitleField.itemFields
        let boxes = try await session.client.send(Paths.getItems(parameters: p)).value.items ?? []

        var entries: [HearthSeriesEntry] = []
        var rows: [String: ItemPatch] = [:]
        for box in boxes where box.type == .boxSet {
            guard let id = box.id else { continue }

            let films = try await Self.films(of: id, session: session)
            entries.append(HearthSeriesEntry(id: id, houseName: box.name ?? "", films: films.map(Self.film)))
            var named = box
            named.name = HearthSeriesRule.name(box.name ?? "")
            rows[id] = try? ItemPatch.snapshot(named)
        }

        let read = Read(
            mode: mode,
            at: Date(),
            entries: entries,
            map: HearthSeriesRule.map(entries),
            shown: HearthSeriesRule.shown(entries),
            rows: rows
        )
        last = read
        return read
    }

    /// One series' films, as the person signed in: the house's answer is the whole truth.
    static func films(of id: String, session: UserSession) async throws -> [BaseItemDto] {
        var p = Paths.GetItemsParameters()
        p.userID = session.user.id
        p.parentID = id
        p.includeItemTypes = [.movie]
        p.enableUserData = true
        p.fields = PosterSubtitleField.itemFields
        return try await session.client.send(Paths.getItems(parameters: p)).value.items ?? []
    }

    static func film(_ d: BaseItemDto) -> HearthSeriesFilm {
        HearthSeriesFilm(
            id: d.id ?? "",
            title: d.name ?? "",
            premiere: d.premiereDate,
            year: d.productionYear,
            runTimeTicks: d.runTimeTicks, // order DQG: the stop time counts it
            placeTicks: d.userData?.playbackPositionTicks
        )
    }
}

// MARK: - The Movies list and search

@MainActor
enum HearthSeriesList {

    /// The Movies list under Media: a series once, by its name, and none of its films beside it (the house's map).
    /// Search: a series whose name holds what was typed first, then the films. Any other list as the house sent it.
    static func arrange(
        _ patches: [ItemPatch],
        parent: BaseItemDto,
        filters: ItemFilterCollection,
        pageState: LibraryPageState
    ) async -> [ItemPatch] {
        let movies = parent.collectionType == .movies && filters.query == nil
        let search = filters.query != nil && filters.itemTypes == [.movie]
        guard movies || search, let read = try? await HearthSeriesStore.shared.read(pageState.userSession) else {
            return patches
        }

        let rows = patches.map { p in
            p.value.type == .boxSet ? HearthSeriesRow.series(p.value.id ?? "") : .film(p.value.id ?? "")
        }
        let byID = Dictionary(patches.map { ($0.value.id ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        let arranged: [HearthSeriesRow]
        if movies {
            let key = parent.id ?? "-"
            var placed = pageState.pageOffset == 0 ? [] : (HearthSeriesStore.shared.placed[key] ?? [])
            arranged = HearthSeriesRule.arrangeList(rows, map: read.map, shown: read.shown, placed: &placed)
            HearthSeriesStore.shared.placed[key] = placed
        } else {
            guard pageState.pageOffset == 0 else { return patches }

            arranged = HearthSeriesRule.arrangeSearch(query: filters.query ?? "", entries: read.entries, rows: rows)
        }
        return arranged.compactMap { row in
            switch row {
            case let .film(id): byID[id]
            case let .series(id): read.rows[id]
            }
        }
    }
}

// MARK: - The series' page

@MainActor
enum HearthSeriesPage {

    static func isSeries(_ item: BaseItemDto) -> Bool {
        item.type == .boxSet
    }

    /// The bar over a series' page holds the back control only: the name is at the head (render series-page-head-3).
    static func barTitle(_ item: BaseItemDto) -> String {
        isSeries(item) ? "" : item.displayTitle
    }

    /// The page's groups: the head and the films, first to last. A series this person may see fewer than two films of
    /// is no series: the page is the page that did not load (in Family mode, the script's one sentence).
    static func groups(for item: BaseItemDto, userSession: UserSession) async throws -> [any ContentGroup] {
        guard let id = item.id else { throw ItemStore.StoreError.itemUnavailable }

        let films = try await HearthSeriesStore.films(of: id, session: userSession)
        let rules = films.map(HearthSeriesStore.film)
        guard case let .series(count) = HearthSeriesRule.shape(rules) else { throw ItemStore.StoreError.itemUnavailable }

        let byID = Dictionary(films.compactMap { f in f.id.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
        let ordered = HearthSeriesRule.ordered(rules).compactMap { byID[$0.id] }
        return [
            HearthSeriesHead(name: HearthSeriesRule.name(item.name ?? ""), count: count, films: ordered),
            HearthSeriesFilms(films: ordered),
        ]
    }
}

/// The head: the name, large, and under it the count in the ember outline (render series-page-head-3).
struct HearthSeriesHead: ContentGroup {

    let id: String = "hw-series-head"
    let name: String
    let count: Int
    /// Order DQG: the films, so the count under a stop time is of those that end in time.
    var films: [BaseItemDto] = []

    func body(with viewModel: Empty) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(name)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityIdentifier("hw.series.name")
            HearthSeriesCountChip(count: count, films: films)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .edgePadding(.horizontal)
    }
}

/// The films, one under another, each with its poster, title and year; a tap opens the film's page as any poster does.
/// The count under a series' name: the house's count, or under a stop time the count of its films that end in time
/// (order DQG; line 50 as line 28): none with fewer than two.
struct HearthSeriesCountChip: View {

    let count: Int
    let films: [BaseItemDto]

    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        let words = fit.standing
            ? HearthStopFitRule.tileCount(fit.keep(films, place: "series-count").count)
            : HearthSeriesRule.countWords(count)
        if let words {
            Text(words)
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundStyle(HearthPalette.ember)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(HearthPalette.ember, lineWidth: 1.5))
                .accessibilityIdentifier("hw.series.count")
        }
    }
}

struct HearthSeriesFilms: ContentGroup {

    let id: String = "hw-series-films"
    let films: [BaseItemDto]

    func body(with viewModel: Empty) -> some View {
        HearthSeriesFilmList(films: films)
    }
}

struct HearthSeriesFilmList: View {

    @Router
    private var router

    let films: [BaseItemDto]

    // order DQG: under a stop time only the films that end in time, and line 50's two lines when none does
    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        let films = fit.keep(self.films, place: "series")
        if films.isEmpty, fit.standing {
            HearthStopNothingFits()
        }
        VStack(spacing: 12) {
            ForEach(Array(films.enumerated()), id: \.offset) { _, film in
                let year = HearthSeriesRule.year(HearthSeriesStore.film(film))
                Button {
                    router.route(to: .item(item: film))
                } label: {
                    HStack(spacing: 16) {
                        ImageView(film.imageSource(.primary, itemID: film.id, environment: ImageSourceOptions(maxWidth: 160)))
                            .aspectRatio(2 / 3, contentMode: .fill)
                            .frame(width: 72, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(film.name ?? "")
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .foregroundStyle(HearthPalette.ink)
                                .multilineTextAlignment(.leading)
                            if let year {
                                Text(String(year))
                                    .font(.system(size: 16, design: .rounded))
                                    .foregroundStyle(HearthPalette.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HearthPalette.card))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(year.map { "\(film.name ?? ""), \($0)" } ?? (film.name ?? ""))
                .accessibilityIdentifier("hw.series.film")
            }
        }
        .edgePadding(.horizontal)
    }
}
