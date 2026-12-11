//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthShelf.swift: browse on the borrowed screens (order 2026-11-15-1914-CGI) [via Ultra]. Ours, MPL-2.0.
// The kept shelf (the home's rows and posters as last drawn, per mode, drawn first and replaced by the answer), the
// house-unreachable line with Play greyed, the "No rating" line, what the house hides on the film's page, and the
// Debug-only switches of the walk (-hwUnreachable, -hwFixtureUnrated). The rules themselves: HearthShelfRules.swift.
//

import FactoryKit
import JellyfinAPI
import SwiftUI
import UIKit

// MARK: - Debug switches (Release carries none; archive.sh counts the strings)

enum HearthDebug {
    #if DEBUG
    /// Both house addresses and the media address answer nothing (step 7 of the walk).
    static let unreachable = ProcessInfo.processInfo.arguments.contains("-hwUnreachable")
    /// The fixture shelf: every film on it is drawn as having no rating (step 6; the live shelf holds no unrated film).
    static let fixtureUnrated = ProcessInfo.processInfo.arguments.contains("-hwFixtureUnrated")
    /// Order CVW: the walk's play at home from the build Mac, which is not on the house's network: the app keeps the
    /// house's public name (the LAN never answers from the office) and treats the play as at home (no cap, the at-home
    /// wait for a channel). The at-home start itself is measured on the house's LAN (tools/live_start.py).
    static let atHome = ProcessInfo.processInfo.arguments.contains("-hwAtHome")
    /// Order DUM: the seed takes its at-home branch on a simulator at the office, as a seed made on the house's Wi-Fi does
    /// (the gate's other calls keep the public name; the LAN never answers from the office).
    static let seedAtHome = ProcessInfo.processInfo.arguments.contains("-hwSeedAtHome")
    #else
    static let unreachable = false
    static let fixtureUnrated = false
    static let atHome = false
    static let seedAtHome = false
    #endif

    /// A local port nobody listens on: a request there is refused at once.
    static let nowhere = URL(string: "http://127.0.0.1:9")!

    static func mediaURL(_ url: URL) -> URL {
        unreachable ? nowhere : url
    }
}

// MARK: - Reach and mode

@MainActor
final class HearthReach: ObservableObject {

    static let shared = HearthReach()

    /// Neither address answered the last ask.
    @Published
    private(set) var unreachable = false
    /// The mode the house said in this open; nil until it answers.
    @Published
    private(set) var freshMode: String?
    /// The mode kept rows are drawn in: the one said in this open, else the last one said.
    @Published
    private(set) var mode: String?

    private static let modeKey = "hearth.kept.mode"
    private static let lastOpenKey = "hearth.kept.lastOpen"

    private init() {
        mode = UserDefaults.standard.string(forKey: Self.modeKey)
    }

    /// The household device the house last opened the shelf to, on this phone.
    var lastOpenDevice: String? {
        UserDefaults.standard.string(forKey: Self.lastOpenKey)
    }

    func answered(_ answer: SwitchAnswer?, open: Bool, device: String) {
        unreachable = false
        guard open else {
            forget()
            return
        }

        UserDefaults.standard.set(device, forKey: Self.lastOpenKey)
        let key = HearthShelfRule.modeKey(mode: answer?.mode, level: answer?.level)
        freshMode = key
        if let key {
            mode = key
            UserDefaults.standard.set(key, forKey: Self.modeKey)
        }
        HearthOffline.shared.houseAnswered() // order DAZ: the place, the megabytes, a release, a stopped download
    }

    func noAnswer() {
        unreachable = true
        freshMode = nil
    }

    /// A closed tab, a household sign-out: nothing kept is ever drawn again.
    func forget() {
        UserDefaults.standard.removeObject(forKey: Self.lastOpenKey)
        UserDefaults.standard.removeObject(forKey: Self.modeKey)
        freshMode = nil
        mode = nil
        HearthKept.forgetAll()
    }
}

// MARK: - The kept shelf on disk

@MainActor
protocol HearthKeepable {
    func hearthRow() -> (title: String, landscape: Bool, items: [BaseItemDto])?
}

extension PosterGroup: HearthKeepable {
    func hearthRow() -> (title: String, landscape: Bool, items: [BaseItemDto])? {
        let items: [BaseItemDto] = viewModel.elements.compactMap { element in
            if let item = element as? BaseItemDto {
                return item
            }
            if let entry = element as? ItemEntry {
                return entry.snapshot
            }
            return nil
        }
        guard items.isNotEmpty else { return nil }

        return (displayTitle, posterDisplayType == .landscape, Array(items.prefix(12)))
    }
}

@MainActor
enum HearthKept {

    /// DefaultContentGroupProvider's id: the home is the one screen that keeps its rows.
    static let homeID = "default-content-group-provider"

    private static var shelves: [String: KeptShelf] = [:]
    private static var images: [String: UIImage] = [:]

    private static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "HearthKept", directoryHint: .isDirectory)
    }

    private static func folder(_ mode: String) -> URL {
        root.appending(path: mode, directoryHint: .isDirectory)
    }

    static func shelf(_ mode: String?) -> KeptShelf? {
        guard let mode else { return nil }

        if let s = shelves[mode] {
            return s
        }
        guard let data = try? Data(contentsOf: folder(mode).appending(path: "shelf.json")),
              let read = try? JSONDecoder().decode(KeptShelf.self, from: data),
              // order CLC: only a shelf kept in this mode, and of its tiles only those of the map kept beside them
              let s = HearthSeriesShelfRule.drawable(read, mode: mode)
        else { return nil }

        shelves[mode] = s
        return s
    }

    static func image(_ mode: String, _ file: String) -> UIImage? {
        let path = folder(mode).appending(path: file).path
        if let i = images[path] {
            return i
        }
        guard let i = UIImage(contentsOfFile: path) else { return nil }

        images[path] = i
        return i
    }

    static func forgetAll() {
        try? FileManager.default.removeItem(at: root)
        shelves = [:]
        images = [:]
    }

    /// Keeps the rows the home has just drawn, under the mode the house said in this open, with their posters.
    static func keep(groups: [any ContentGroup], mode: String) async {
        let dir = folder(mode)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rows: [KeptRow] = []
        for group in groups {
            guard let keepable = group as? HearthKeepable, let row = keepable.hearthRow() else { continue }

            var items: [KeptItem] = []
            for item in row.items {
                guard let id = item.id else { continue }

                let file = "\(id)-\(row.landscape ? "l" : "p").jpg"
                var poster: String?
                // order CLC: the first source that answers (a series with no picture of its own: its first film's)
                var fetched: UIImage?
                if !FileManager.default.fileExists(atPath: dir.appending(path: file).path) {
                    for source in item.imageSources(for: row.landscape ? .landscape : .portrait, size: .medium) {
                        guard let url = source.url,
                              let (data, resp) = try? await URLSession.shared
                                .data(for: HearthPictureAuth.signed(URLRequest(url: url))), // order IBK
                              (resp as? HTTPURLResponse)?.statusCode == 200,
                              let img = UIImage(data: data)
                        else { continue }

                        fetched = img
                        break
                    }
                }
                if FileManager.default.fileExists(atPath: dir.appending(path: file).path) {
                    poster = file
                } else if let img = fetched {
                    let width: CGFloat = row.landscape ? 480 : 320
                    let size = CGSize(width: width, height: width * img.size.height / max(img.size.width, 1))
                    let small = img.preparingThumbnail(of: size) ?? img
                    if let jpeg = small.jpegData(compressionQuality: 0.8),
                       (try? jpeg.write(to: dir.appending(path: file), options: .atomic)) != nil
                    {
                        poster = file
                    }
                }
                items.append(KeptItem(
                    id: id,
                    name: item.displayTitle,
                    year: item.productionYear,
                    poster: poster,
                    json: try? JSONEncoder().encode(item),
                    films: HearthSeriesShelf.keptCount(item)
                ))
            }
            rows.append(KeptRow(title: row.title, landscape: row.landscape, items: items))
        }
        // order CLC: a tile is kept only with the map this mode drew it with, so a mode's folder holds no tile it may
        // not show
        let map = await HearthSeriesShelf.keptMap()
        rows = HearthSeriesShelfRule.keptRows(rows, map: map)
        guard HearthShelfRule.keepable(freshMode: mode, rows: rows) else { return }

        let answer = KeptShelf(mode: mode, savedAt: Date(), rows: rows, series: map)
        let next = HearthShelfRule.replace(kept: shelf(mode), with: answer)
        guard let data = try? JSONEncoder().encode(next) else { return }

        if (try? data.write(to: dir.appending(path: "shelf.json"), options: .atomic)) != nil {
            shelves[mode] = next
            images = images.filter { !$0.key.hasPrefix(dir.path) }
            HearthLog.line(
                "kept shelf: \(rows.count) rows, \(rows.reduce(0) { $0 + $1.items.count }) posters, "
                    + "\(HearthSeriesShelfRule.tiles(next)) series tiles (\(mode))"
            )
        }
    }

    /// The film's page from the kept item while the house is unreachable, or for a film on the device that is gone
    /// from the house's shelf (order DBB, step 180: it plays from the list).
    static func showsKeptPage(_ item: BaseItemDto) -> Bool {
        HearthOfflineTimer.keptPage(
            reachable: !HearthReach.shared.unreachable,
            named: item.name != nil && !HearthOffline.shared.hiddenOnDevice(item.id), // order DBD
            goneOnDevice: HearthOffline.shared.gone(item.id)
        )
    }
}

// MARK: - Timing (Debug HWPERF; the screen timings go through AppHealth)

@MainActor
final class HearthPerf: ObservableObject {

    static let shared = HearthPerf()

    /// "shelf-appear ms=<n> source=<kept|live>", once per launch (the walk's UI test reads it in Debug builds).
    @Published
    private(set) var first: String?
    private var marks = Set<String>()

    static func shelfAppear(source: String, rows: Int, posters: Int) {
        guard shared.first == nil else { return }

        let ms = AppHealth.sinceProcessStart()
        shared.first = "shelf-appear ms=\(ms) source=\(source)"
        AppHealth.screen("shelf-" + source)
        #if DEBUG
        NSLog("%@", "HWPERF shelf-appear ms=\(ms) source=\(source) rows=\(rows) posters=\(posters)")
        #endif
    }

    /// One Debug line per named moment of the open, so a slow open can be read part by part.
    static func mark(_ name: String) {
        guard shared.marks.insert(name).inserted else { return }

        #if DEBUG
        NSLog("%@", "HWPERF mark=\(name) ms=\(AppHealth.sinceProcessStart())")
        #endif
    }
}

/// Debug only: the first shelf's figure as an accessibility element for the walk's UI test (step 3).
struct HearthPerfMark: View {

    @ObservedObject
    private var perf = HearthPerf.shared

    var body: some View {
        #if DEBUG
        if let first = perf.first {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(first)
                .accessibilityIdentifier("hw.perf")
        }
        #endif
    }
}

// MARK: - The home's hook

/// Draws the kept shelf in place of the borrowed wait or error while the home has no answer yet.
struct HearthKeptShelfGate<Fallback: View>: View {

    let providerID: String
    @ViewBuilder
    let fallback: () -> Fallback

    @ObservedObject
    private var reach = HearthReach.shared

    var body: some View {
        if providerID == HearthKept.homeID,
           let shelf = HearthKept.shelf(reach.mode),
           HearthShelfRule.source(kept: shelf, mode: reach.mode, liveRows: 0) == .kept
        {
            HearthKeptShelfView(shelf: shelf)
        } else {
            fallback()
        }
    }
}

/// Before the borrowed app has started (its data store first): the kept rows, read-only, on a phone the house last
/// opened to, so the posters are on screen at once; the gate then opens the shell over the same rows.
struct HearthEarlyShelf<Fallback: View>: View {

    @ViewBuilder
    let fallback: () -> Fallback

    private var shelf: KeptShelf? {
        let reach = HearthReach.shared
        guard let device = reach.lastOpenDevice,
              UserDefaults.standard.string(forKey: HearthSeed.seededForKey) == device,
              let shelf = HearthKept.shelf(reach.mode),
              HearthShelfRule.source(kept: shelf, mode: reach.mode, liveRows: 0) == .kept
        else { return nil }

        return shelf
    }

    var body: some View {
        if let shelf {
            NavigationStack {
                HearthKeptShelfView(shelf: shelf, early: true)
                    .navigationTitle(L10n.home)
            }
        } else {
            fallback()
        }
    }
}

struct HearthKeptShelfView: View {

    let shelf: KeptShelf
    /// Drawn before the shell exists: the posters do not open anything yet.
    var early = false

    @Router
    private var router

    // order DQG: under a stop time only what ends in time, and the time left once at the top
    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !early, !HearthReach.shared.unreachable {
                    HearthStopTimeLeft() // order DVQ: with nothing connected the band above carries it
                }
                let rows = shelf.rows.map { r in
                    KeptRow(title: r.title, landscape: r.landscape, items: r.items.filter { fit.fits(kept: $0) })
                }
                if fit.standing, rows.allSatisfy(\.items.isEmpty) {
                    HearthStopNothingFits()
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    if row.items.isNotEmpty {
                        rowView(row)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("hw.kept.shelf")
        .onAppear {
            HearthPerf.shelfAppear(
                source: "kept",
                rows: shelf.rows.filter(\.items.isNotEmpty).count,
                posters: shelf.rows.reduce(0) { $0 + $1.items.count(where: { $0.poster != nil }) }
            )
        }
    }

    private func rowView(_ row: KeptRow) -> some View {
        let width: CGFloat = row.landscape ? 220 : 118
        let height: CGFloat = row.landscape ? width * 9 / 16 : width * 3 / 2
        return VStack(alignment: .leading, spacing: 8) {
            Text(row.title)
                .font(.title2)
                .fontWeight(.semibold)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row.items, id: \.id) { item in
                        Button {
                            open(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                poster(item)
                                    .frame(width: width, height: height)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    // order CLC: a series' tile, as render series-tile-2 draws it
                                    .background(alignment: .trailing) {
                                        if item.films != nil {
                                            HearthSeriesCardEdges()
                                        }
                                    }
                                Text(item.name)
                                    .font(.footnote)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .frame(width: width, alignment: .leading)
                                if let n = item.films, let words = fit.standing
                                    ? HearthStopFitRule.tileCount(fit.seriesFitting(item.id))
                                    : HearthSeriesRule.countWords(n)
                                {
                                    Text(words)
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .frame(width: width, alignment: .leading)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(item.films == nil ? "hw.kept.poster" : "hw.kept.tile")
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private func poster(_ item: KeptItem) -> some View {
        if let file = item.poster, let img = HearthKept.image(shelf.mode, file) {
            Image(uiImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.2))
                .overlay(Image(systemName: "film").foregroundStyle(.secondary))
        }
    }

    private func open(_ item: KeptItem) {
        guard !early else { return }

        if let json = item.json, let dto = try? JSONDecoder().decode(BaseItemDto.self, from: json) {
            router.route(to: .item(item: dto))
        } else {
            router.route(to: .item(id: item.id))
        }
    }
}

/// Keeps the home's rows once the answer has drawn them, and asks again when the house answers after a silence.
struct HearthKeepsShelf<P: ContentGroupProvider>: ViewModifier {

    @ObservedObject
    var viewModel: ContentGroupViewModel<P>

    @ObservedObject
    private var reach = HearthReach.shared

    private var keepID: String {
        "\(viewModel.state)|\(viewModel.groups.map(\.id).joined(separator: ","))|\(reach.freshMode ?? "-")"
    }

    func body(content: Content) -> some View {
        content
            .task(id: keepID) {
                guard viewModel.provider.id == HearthKept.homeID, viewModel.state == .content, viewModel.groups.isNotEmpty
                else { return }

                HearthPerf.shelfAppear(source: "live", rows: viewModel.groups.count, posters: 0)
                guard let mode = reach.freshMode else { return }

                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }

                await HearthKept.keep(groups: viewModel.groups, mode: mode)
            }
            .onChange(of: reach.unreachable) { was, now in
                guard was, !now, viewModel.provider.id == HearthKept.homeID else { return }

                viewModel.refresh()
            }
            // order DAZ: a place kept on the device, told to the house: Continue watching asked for again
            .onReceive(HearthOffline.shared.placeTold) { _ in
                guard viewModel.provider.id == HearthKept.homeID else { return }

                viewModel.refresh()
            }
    }
}

extension View {
    func hearthKeepsShelf(_ viewModel: ContentGroupViewModel<some ContentGroupProvider>) -> some View {
        modifier(HearthKeepsShelf(viewModel: viewModel))
    }

    /// Play greyed while the house is unreachable.
    func hearthGreyed(_ on: Bool) -> some View {
        saturation(on ? 0 : 1).opacity(on ? 0.45 : 1)
    }
}

// MARK: - The unreachable line (every page while neither address answers)

struct HearthUnreachableLine: View {

    @ObservedObject
    private var reach = HearthReach.shared

    // order DVQ (walk DVF step 261): this band covers the navigation bar, so while a stop time stands it carries the
    // pill (the kept stop time and its tap: line 4's "It stays as it is" and "The stop time stays as it is too.")
    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        if reach.unreachable {
            VStack(spacing: 0) {
                if fit.standing {
                    HStack(spacing: 0) {
                        HearthPill()
                            .fixedSize()
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    HearthStopTimeLeft()
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                }
                Text(HearthWords.unreachable(asOf: HearthShelfRule.timeLabel(HearthKept.shelf(reach.mode)?.savedAt ?? Date())))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(HearthPalette.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("hw.unreachable")
                HearthOfflineExceptLine() // order DAZ: what still plays, the films on this device (line 40)
            }
            .background(HearthPalette.card)
            .overlay(alignment: .bottom) {
                HearthPalette.hairline.frame(height: 1)
            }
        }
    }
}

// MARK: - The film's page

/// Where the rating would be, for a film that has none (script section 4, line 2).
struct HearthNoRating: View {
    var body: some View {
        Text(HearthWords.noRating)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityIdentifier("hw.norating")
    }
}

enum HearthFixture {
    /// The rating as the page draws it: the fixture shelf of the walk draws every film unrated (Debug only).
    static func rating(_ rating: String?) -> String? {
        HearthDebug.fixtureUnrated ? nil : rating
    }
}

enum HearthHide {
    /// Editing, deleting, refreshing a film's details, its subtitle files, and recording (live TV): none on a page.
    static var itemActions: Set<ItemActionButton> {
        var s: Set<ItemActionButton> = [.refresh, .delete, .subtitles, .record]
        #if os(iOS)
        s.insert(.editMetadata)
        #endif
        return s
    }
}
