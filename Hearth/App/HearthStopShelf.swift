//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthStopShelf.swift: the shelf and search under a stop time (order 2026-11-22-1240-DQG) [via Alfred seat].
// Ours, MPL-2.0. Under a stop time every place a poster is offered holds only what ends by it on the house's clock
// (script section 4 line 50; the rule is HearthStopFitRule in HearthStopRules.swift): the rows of the home and Continue
// watching (upstream's PosterHStackLibrarySection), Media's lists (PagingLibraryView), a series' tile and its page
// (HearthSeriesShelf.swift, HearthSeries.swift), search (SearchView), the kept shelf (HearthShelf.swift) and Downloads
// (HearthOfflineViews.swift). What does not fit is absent, with no mark, count or line. When nothing fits, line 50's two
// lines where the rows were. The time left once at the top of the home (line 49), drawn to order DPZ's picked render
// shelf-time-left-1: the words, then one fixed hairline track with the deep green ribbon anchored at the left. A film's
// page reached when it cannot end in time: line 51's two lines where Play would be. With no stop time, and in
// Unfiltered, every place reads as it did before. The rows are asked again every 10 s while a stop time stands, and never
// while a finger is on the screen.
//

import Combine
import JellyfinAPI
import SwiftUI
import UIKit

// MARK: - The rows' clock

@MainActor
final class HearthStopFit: ObservableObject {

    static let shared = HearthStopFit()

    /// The stop time the rows were last drawn against, on the house's clock; nil with none standing (or Unfiltered).
    @Published
    private(set) var stopAt: TimeInterval?
    /// The house's clock the rows were last drawn against.
    @Published
    private(set) var now: TimeInterval = 0

    private var timer: Timer?
    private var heldSince: Date?
    #if DEBUG
    private var logged: [String: String] = [:]
    #endif

    private init() {
        tick()
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            Task { @MainActor in HearthStopFit.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    var standing: Bool {
        stopAt != nil
    }

    /// Once a second: a new stop time, none, or the clock moved on by the ask interval. A change that could take a poster
    /// away waits while a finger is on the screen (never from under a finger), at most `holdAtMost`.
    func tick() {
        HearthTouchWatch.install()
        // order DVQ (walk DVF step 261): with nothing connected, the stop time the device kept takes the posters off too
        let at = HearthSwitch.shared.shown?.stop?.at
        let house = HearthStopClock.houseNow
        let changed = at != stopAt
        let moved = at != nil && house - now >= HearthStopFitRule.askEvery
        guard changed || moved else { return }

        var takesAway = moved
        if let at, changed {
            takesAway = takesAway || stopAt.map { at < $0 } ?? true
        }
        if takesAway, HearthTouchWatch.down {
            let since = heldSince ?? Date()
            heldSince = since
            if Date().timeIntervalSince(since) < HearthStopFitRule.holdAtMost {
                return
            }
        }
        heldSince = nil
        if changed {
            stopAt = at
        }
        now = house
        // each series' films that end in time, for its tile's count (HearthSeriesTiles.words, read off the main actor)
        HearthSeriesTiles.shared.setStop(at == nil ? nil : Dictionary(
            (HearthSeriesStore.shared.lastRead?.entries ?? []).map { ($0.id, seriesFitting($0.id)) },
            uniquingKeysWith: { a, _ in a }
        ))
        #if DEBUG
        NSLog("%@", "HWFIT ask stop_at=\(at.map { String(Int($0)) } ?? "none") house=\(Int(house))")
        #endif
    }

    /// Order DQI: asked again at once, not at the next ask interval (a refused Play, a film's end).
    func askNow() {
        stopAt = HearthSwitch.shared.reading?.stop?.at
        now = HearthStopClock.houseNow
    }

    // MARK: the rule, for each place

    func fits(_ item: BaseItemDto) -> Bool {
        guard let stopAt else { return true }

        switch item.type {
        case .movie, .episode, .video, .musicVideo:
            return HearthStopFitRule.endsInTime(
                runTimeTicks: item.runTimeTicks,
                placeTicks: item.userData?.playbackPositionTicks,
                stopAt: stopAt,
                houseNow: now
            )

        case .boxSet:
            return seriesFitting(item.id) > 0

        default:
            return true
        }
    }

    /// A series' films that end in time, from the series read as the person (HearthSeriesStore); with no read, none.
    func seriesFitting(_ id: String?) -> Int {
        guard let id, let entry = HearthSeriesStore.shared.lastRead?.entries.first(where: { $0.id == id }) else { return 0 }

        let films = entry.films.map { (runTimeTicks: $0.runTimeTicks, placeTicks: $0.placeTicks) }
        return HearthStopFitRule.seriesFitting(films, stopAt: stopAt, houseNow: now)
    }

    /// The elements of one place that end in time, in their order. An element that is not a film or a series stays.
    func keep<C: Collection>(_ elements: C, place: String) -> [C.Element] {
        guard standing else { return Array(elements) }

        let kept = elements.filter { e in Self.item(e).map(fits) ?? true }
        note(place, elements.compactMap(Self.item), shown: kept.count)
        return kept
    }

    /// The films (and series) of one place that end in time: how many.
    func fittingFilms(_ elements: [Any]) -> Int {
        elements.compactMap(Self.item).count(where: { Self.isFilm($0) && fits($0) })
    }

    static func item(_ e: Any) -> BaseItemDto? {
        (e as? BaseItemDto) ?? (e as? ItemEntry)?.snapshot
    }

    static func isFilm(_ item: BaseItemDto) -> Bool {
        [.movie, .episode, .video, .musicVideo, .boxSet].contains(item.type)
    }

    /// Nothing fits: a stop time stands and no group holds a film or a series that ends in time.
    func nothingFits(_ groups: [any ContentGroup]) -> Bool {
        guard standing else { return false }

        return groups.allSatisfy { g in
            guard let rows = g.viewModel as? HearthFitRows else { return true }

            return fittingFilms(rows.hearthElements) == 0
        }
    }

    /// The home's rows and posters as drawn now (the walk's count; on screen in Debug only).
    func drawn(_ groups: [any ContentGroup]) -> (rows: Int, posters: Int) {
        var rows = 0, posters = 0
        for g in groups {
            guard let r = g.viewModel as? HearthFitRows else { continue }

            let n = keep(r.hearthElements, place: "count").count
            if n > 0 {
                rows += 1
                posters += n
            }
        }
        return (rows, posters)
    }

    /// The film's page: Play, or line 51's two lines.
    func tooLong(_ item: BaseItemDto) -> Bool {
        standing && [.movie, .episode, .video].contains(item.type) && !fits(item)
    }

    /// Downloads: a film on the device counted from the place kept on the device, else the house's.
    func fits(offline r: HearthOfflineRecord) -> Bool {
        guard let stopAt else { return true }

        let item = HearthOffline.shared.keptItem(r.item)
        let place = r.place.map { Int($0 * HearthStopFitRule.ticksPerSecond) } ?? item?.userData?.playbackPositionTicks
        return HearthStopFitRule.endsInTime(runTimeTicks: item?.runTimeTicks, placeTicks: place, stopAt: stopAt, houseNow: now)
    }

    /// The kept shelf: a kept film from the item it kept, a kept series' tile from the series read.
    func fits(kept k: KeptItem) -> Bool {
        guard standing else { return true }

        if k.films != nil {
            return seriesFitting(k.id) > 0
        }
        guard let json = k.json, let dto = try? JSONDecoder().decode(BaseItemDto.self, from: json) else { return false }

        return fits(dto)
    }

    /// The Debug line of what one place held and showed, once each time it changes (the walk's measure: the running
    /// time and the kept place each row carried).
    private func note(_ place: String, _ items: [BaseItemDto], shown: Int) {
        #if DEBUG
        let films = items.filter { Self.isFilm($0) && $0.type != .boxSet }
        let runtime = films.count(where: { $0.runTimeTicks != nil })
        let userdata = films.count(where: { $0.userData != nil })
        let kept = films.count(where: { ($0.userData?.playbackPositionTicks ?? 0) > 0 })
        let line = "place=\(place) items=\(items.count) films=\(films.count) runtime=\(runtime) userdata=\(userdata) "
            + "place_kept=\(kept) shown=\(shown)"
        guard logged[place] != line else { return }

        logged[place] = line
        NSLog("%@", "HWFIT rows \(line)")
        #endif
    }
}

/// A group whose rows are a paging library's elements (the home's rows, search's sections).
@MainActor
protocol HearthFitRows {
    var hearthElements: [Any] { get }
}

extension PagingLibraryViewModel: HearthFitRows {
    var hearthElements: [Any] {
        elements.elements.map { $0 as Any }
    }
}

// MARK: - A finger on the screen

/// Watches every touch on the app's window and takes none: the rows wait while a finger is down.
final class HearthTouchWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {

    @MainActor
    private static var installed = false
    @MainActor
    private(set) static var fingers = 0

    @MainActor
    static var down: Bool {
        fingers > 0
    }

    @MainActor
    static func install() {
        guard !installed else { return }

        let window = UIApplication.shared
            .connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        guard let window else { return }

        let g = HearthTouchWatch(target: nil, action: nil)
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = g
        window.addGestureRecognizer(g)
        installed = true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let n = touches.count
        MainActor.assumeIsolated { Self.fingers += n }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    private func lift(_ n: Int) {
        let left = MainActor.assumeIsolated {
            Self.fingers = max(0, Self.fingers - n)
            return Self.fingers
        }
        if left == 0 {
            state = .failed
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

// MARK: - The home under a stop time: the time left once at the top, then the rows or line 50's two lines

struct HearthStopShelf: View {

    let providerID: String
    let groups: [any ContentGroup]

    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        if providerID == HearthKept.homeID {
            VStack(alignment: .leading, spacing: 0) {
                HearthStopTimeLeft()
                if fit.nothingFits(groups) {
                    HearthStopNothingFits()
                } else {
                    ContentGroupVStack(groups: groups)
                }
                #if DEBUG
                HearthStopDrawn(groups: groups)
                #endif
            }
            .onChange(of: fit.nothingFits(groups), initial: true) { _, nothing in
                HearthStopEnd.shared.shelfNothingFits = nothing // order DQI
            }
        } else {
            ContentGroupVStack(groups: groups)
        }
    }
}

#if DEBUG
/// The walk's count of the home's rows and posters as drawn (Debug only).
struct HearthStopDrawn: View {

    let groups: [any ContentGroup]

    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        let d = fit.drawn(groups)
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("hw.stop.drawn")
            .accessibilityValue("\(d.rows) rows \(d.posters) posters")
    }
}
#endif

/// Line 49, once, under the pill: the words and the ribbon (render shelf-time-left-1). Nothing with no stop time.
struct HearthStopTimeLeft: View {

    @ObservedObject
    private var sw = HearthSwitch.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let house = HearthStopClock.houseNow
            if let s = sw.shown?.stop,
               let m = HearthStopRule.minutesLeft(s, houseNow: house),
               let words = HearthStopFitRule.timeLeftWords(minutes: m)
            {
                HearthStopRibbonLine(words: words, share: HearthStopFitRule.ribbon(secondsLeft: s.at - house))
            }
        }
    }
}

struct HearthStopRibbonLine: View {

    let words: String
    let share: Double

    var body: some View {
        HStack(spacing: 14) {
            Text(words)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(HearthPalette.ink)
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier("hw.stop.left")
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(HearthPalette.hairline)
                    Capsule()
                        .fill(HearthPalette.done)
                        .frame(width: max(g.size.height * 1.4, g.size.width * share))
                }
            }
            .frame(height: 7)
            .accessibilityElement()
            .accessibilityIdentifier("hw.stop.ribbon")
            .accessibilityValue("\(Int((share * 100).rounded())) percent")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .edgePadding(.horizontal)
        .padding(.top, 4)
        .padding(.bottom, 18)
    }
}

/// Line 50, when nothing fits: where the rows were, left with the shelf's titles; the second line quieter.
struct HearthStopNothingFits: View {

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(HearthStopWords.nothingFits)
                .font(.system(size: 18))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityIdentifier("hw.stop.nothing")
            Text(HearthStopWords.askParent)
                .font(.system(size: 18))
                .foregroundStyle(HearthPalette.secondary)
                .accessibilityIdentifier("hw.stop.ask")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .edgePadding(.horizontal)
        .padding(.top, 8)
    }
}

// MARK: - Search under a stop time

/// Search's results, or line 1's words as written for that screen when no film found ends in time.
struct HearthStopSearch: View {

    let query: String
    let empty: Bool
    let groups: [any ContentGroup]

    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        if empty || fit.nothingFits(groups) {
            HearthSearchNothing(query: query)
        } else {
            ContentGroupVStack(groups: groups)
        }
    }
}

// MARK: - A film's page that cannot end in time (line 51)

struct HearthStopPlayGate<Content: View>: View {

    let item: BaseItemDto
    @ViewBuilder
    let content: () -> Content

    @ObservedObject
    private var fit = HearthStopFit.shared

    var body: some View {
        if fit.tooLong(item) {
            // order DVQ (walk DVF step 247): on a cream card, so the lines read on any film's picture and in the dark
            // appearance; the first as strong as the title, both at the phone's text size and never cut
            VStack(alignment: .leading, spacing: 8) {
                Text(HearthStopWords.tooLong)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.stop.toolong")
                Text(HearthStopWords.askParent)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.stop.ask")
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
            .environment(\.colorScheme, .light)
        } else {
            content()
        }
    }
}
