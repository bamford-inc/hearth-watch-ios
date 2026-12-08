//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthFilter.swift: words at play (order 2026-11-16-1943-CJJ, F11) [via Engineer]. Ours, MPL-2.0.
// The ask (GET /media/filter/track/<id>, held in memory for the page, again on Play when older than 30 s, every 30 s
// with ?rev= while the film plays), the observer (started in MediaPlayerItem.activate() after upstream's segment
// observer; MPV only), the mute (mpv's own, by the position), the blank caption (at the one place a text caption is
// stored), the hidden picture caption, the two lines, the AirPlay rule and the events (POST /media/filter/events).
// The rules themselves: HearthFilterRules.swift. Nothing of an answer is written to the device or logged.
//

import Combine
import Foundation
import JellyfinAPI
import MPVUI
import SwiftUI

enum HearthFilterDebug {
    #if DEBUG
    /// Draws the house's `hold` answer for every film (step 92 when no stand-in exists).
    static let hold = ProcessInfo.processInfo.arguments.contains("-hwFilterHold")
    /// Chooses the film's text (`text`) or picture (`picture`) caption when a play starts (the walk's captions).
    static let captions: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-hwFilterCaptions"), i + 1 < a.count else { return nil }

        return a[i + 1]
    }()
    #else
    static let hold = false
    static let captions: String? = nil
    #endif
}

// MARK: - The ask, held in memory

@MainActor
final class HearthFilter: ObservableObject {

    static let shared = HearthFilter()

    struct Held {
        var answer: FilterAnswer?
        var status: Int
        var at: Date
    }

    /// One answer a film, in memory only, for the page and the play.
    @Published
    private(set) var held: [String: Held] = [:]
    /// The answer in force for the film playing (the AirPlay rule reads it).
    @Published
    private(set) var playing: FilterAnswer?
    /// The five second line in the player.
    @Published
    private(set) var playerLine: String?

    private init() {}

    private var pinned: Bool {
        HearthSwitch.shared.reading?.pinned ?? false
    }

    func line(_ id: String?) -> FilterPageLine {
        guard let id, let h = held[id] else { return .none }

        return HearthFilterRule.pageLine(h.answer, status: h.status, pinned: pinned)
    }

    func playAllowed(_ id: String?) -> Bool {
        HearthFilterRule.playAllowed(line(id))
    }

    /// Asks the house; returns the ms it took. `rev` true sends the held answer's rev (a playing film).
    @discardableResult
    func ask(_ id: String, rev: Bool = false) async -> Int {
        let t0 = Date()
        if HearthFilterDebug.hold {
            held[id] = Held(answer: .holdFixture, status: 200, at: Date())
            #if DEBUG
            NSLog("%@", "HWFILTER hold")
            #endif
            return 0
        }
        guard let m = HearthHousehold.shared.current() else { return 0 }

        let old = held[id]?.answer
        let (status, data) = await Self.call(
            "GET", "media/filter/track/\(id)", query: rev ? old?.rev : nil, token: m.token, body: nil
        )
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        var answer = old
        if status == 200, let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if !FilterAnswer.isUnchanged(o) {
                answer = FilterAnswer.parse(o)
                HearthOffline.shared.keepFilter(id, data) // order DAZ: a film on the device keeps the newest answer
            }
        }
        // order DAZ: with nothing connected, a film on the device plays by the answer it last had from the house
        if status == 0, let kept = HearthOffline.shared.keptFilter(id) {
            held[id] = Held(answer: FilterAnswer.parse(kept), status: 200, at: Date())
            #if DEBUG
            NSLog("%@", "HWFILTER ask state=kept mutes=\(held[id]?.answer?.mutes.count ?? 0) ms=\(ms)")
            #endif
            return ms
        }
        held[id] = Held(answer: status == 200 ? answer : old, status: status, at: Date())
        #if DEBUG
        let a = held[id]?.answer
        let st = status == 200 ? (a?.state ?? "-") : "status-\(status)"
        let counts = "mutes=\(a?.mutes.count ?? 0) cues=\(a?.cues.count ?? 0) blank=\(a?.blank.count ?? 0) ms=\(ms)"
        NSLog("%@", "HWFILTER ask state=\(st) on=\(a?.on ?? false) " + counts)
        if line(id) == .hold {
            NSLog("%@", "HWFILTER hold")
        }
        #endif
        return ms
    }

    /// On Play: ask again only when the page's answer is older than 30 seconds.
    func askIfOld(_ id: String) async -> Int {
        guard HearthFilterRule.askAgain(age: held[id].map { Date().timeIntervalSince($0.at) }) else { return 0 }

        return await ask(id)
    }

    func setPlaying(_ a: FilterAnswer?) {
        playing = a
    }

    func showPlayerLine(_ text: String?) {
        guard let text else { return }

        playerLine = text
        Task {
            try? await Task.sleep(for: .seconds(HearthFilterRule.lineSeconds))
            if playerLine == text {
                playerLine = nil
            }
        }
    }

    // MARK: the house

    /// The house's address of the moment, then the tunnel when that one says nothing (the gate's way).
    static func call(_ method: String, _ path: String, query: String?, token: String, body: Data?) async -> (Int, Data?) {
        if HearthOutsideShelf.holds(house: path, outside: HearthOutsideShelf.isOutside) { // order GAS
            return HearthOutsideShelf.held(method, path)
        }
        var out = await once(method, path, base: HearthLink.base, query: query, token: token, body: body)
        if out.0 == 0, HearthLink.base != HearthLink.tunnel {
            out = await once(method, path, base: HearthLink.tunnel, query: query, token: token, body: body)
        }
        return out
    }

    private static func once(
        _ method: String,
        _ path: String,
        base: URL,
        query: String?,
        token: String,
        body: Data?
    ) async -> (Int, Data?) {
        var url = base.appending(path: path)
        if let query, !query.isEmpty {
            url = url.appending(queryItems: [URLQueryItem(name: "rev", value: query)])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

// MARK: - The line under Play (build 3's "No rating" style), and Play greyed

struct HearthFilterPageLine: View {

    let itemID: String?

    @ObservedObject
    private var filter = HearthFilter.shared

    var body: some View {
        // never an empty view: SwiftUI runs no task on one, and the page must ask when it opens
        VStack(spacing: 0) {
            Color.clear.frame(width: 1, height: 0)
            if let text = HearthFilterRule.text(filter.line(itemID)) {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.filter.line")
            }
        }
        .task(id: itemID) {
            guard let itemID else { return }

            await filter.ask(itemID)
            // a screen that waits asks again every 30 seconds and comes back by itself
            while !Task.isCancelled, filter.line(itemID) == .hold {
                try? await Task.sleep(for: .seconds(HearthFilterRule.againSeconds))
                guard !Task.isCancelled else { return }

                await filter.ask(itemID)
            }
        }
    }
}

// MARK: - The text caption, at the one place it is stored

@MainActor
enum HearthFilterCaption {
    /// The caption with each entry of the answer's `blank` as blank space of its length (counts only are logged).
    static func blanked(_ s: TextSubtitleSnapshot) -> TextSubtitleSnapshot {
        guard let o = HearthFilterObserver.current, !s.isEmpty else { return s }

        #if DEBUG
        if !o.firstCaption {
            o.firstCaption = true
            NSLog("%@", "HWFILTER caption first")
        }
        #endif

        let entries = HearthFilterRule.blankEntries(o.answer)
        guard !entries.isEmpty else { return s }

        var n = 0
        let regions = s.regions.map { r in
            let (text, k) = HearthFilterRule.blank(r.text, entries: entries)
            n += k
            return k == 0 ? r : TextSubtitleRegion(text: text, placement: r.placement, trackID: r.trackID, role: r.role)
        }
        guard n > 0 else { return s }

        o.blanked(n)
        return TextSubtitleSnapshot(regions: regions)
    }
}

// MARK: - The observer

@MainActor
final class HearthFilterObserver {

    /// The one film playing.
    private(set) static var current: HearthFilterObserver?

    private weak var item: MediaPlayerItem?
    private weak var session: MediaSession?
    private let mpv: MPVMediaPlayer
    private let itemID: String
    private let converted: Bool
    private(set) var answer: FilterAnswer?
    private var mute = HearthFilterRule.Mute()
    private var hiddenCaption = false
    private var events: [[String: Any]] = []
    private var bag: AnyCancellable?
    private var loops: [Task<Void, Never>] = []
    private var eventTimes: [Double] = []
    private var gapRead = false
    private var finished = false
    private var asked = false
    private var captionPending = true
    var firstCaption = false
    private var textChecked = false

    /// Hooked into upstream's MediaPlayerItem.activate() by one line, after the segment observer.
    static func start(_ item: MediaPlayerItem, _ session: MediaSession) {
        current?.finish()
        current = nil
        guard item.baseItem.mediaType != .audio, let id = item.baseItem.id else { return }
        guard HearthFilterRule.observerStarts(engine: session.player is MPVMediaPlayer ? "mpv" : "other"),
              let mpv = session.player as? MPVMediaPlayer
        else {
            HearthLog.line("filter: not started, the player is not the default engine")
            return
        }

        let o = HearthFilterObserver(item, session, mpv, id)
        current = o
        o.begin()
    }

    private init(_ item: MediaPlayerItem, _ session: MediaSession, _ mpv: MPVMediaPlayer, _ id: String) {
        self.item = item
        self.session = session
        self.mpv = mpv
        itemID = id
        // order DAZ: the device's copy is the maker's, so its moments are applied as on a converted stream
        converted = item.mediaSource.transcodingURL != nil || item.url.isFileURL
        #if DEBUG
        NSLog("%@", "HWFILTER stream converted=\(converted)")
        #endif
    }

    private var position: Double {
        let c = mpv.player.position.components
        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    private func begin() {
        bag = session?.playbackEvents.sink { [weak self] e in
            guard case .positionChanged = e else { return }

            MainActor.assumeIsolated {
                self?.positionEvent()
            }
        }
        loops.append(Task { [weak self] in
            guard let self else { return }

            let ms = await HearthFilter.shared.askIfOld(itemID)
            apply(HearthFilter.shared.held[itemID]?.answer)
            record(["kind": "ask", "n": ms])
            if HearthFilter.shared.line(itemID) == .notCleaned {
                HearthFilter.shared.showPlayerLine(HearthFilterWords.notCleaned)
            }
            asked = true
            tick()
            // every 30 seconds while the film plays: the answer with ?rev=, then the batch
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HearthFilterRule.againSeconds))
                guard !Task.isCancelled, !finished else { return }

                if session?.playbackItem !== item {
                    finish()
                    return
                }
                await HearthFilter.shared.ask(itemID, rev: true)
                apply(HearthFilter.shared.held[itemID]?.answer)
                post()
            }
        })
    }

    /// The player's Filters at Done (order CJP): the film's moments asked for again at once, with ?rev=, and applied
    /// before the film goes on, so the change holds from that second. Returns the ms the ask took.
    func askNow() async -> Int {
        let ms = await HearthFilter.shared.ask(itemID, rev: true)
        apply(HearthFilter.shared.held[itemID]?.answer)
        record(["kind": "ask", "n": ms])
        return ms
    }

    private func apply(_ a: FilterAnswer?) {
        answer = a
        HearthFilter.shared.setPlaying(a)
        tick()
    }

    /// The film's text caption while the filter mutes; then the walk's Debug choice. Once the player takes a track.
    private func chooseCaption() {
        guard let item, item.canSelectTracks else { return }

        captionPending = false
        let streams = item.subtitleStreams
        let current = item.subtitlesEnabled ? item.subtitleTrackIndex(secondary: false) : -1
        let selected = streams.first { $0.index == current }
        let texts = streams.filter { $0.isTextSubtitleStream == true }.compactMap { s in s.index.map { ($0, s.language) } }
        if let i = HearthFilterRule.preferText(
            muting: !HearthFilterRule.mutes(answer, converted: converted).isEmpty,
            selectedIsText: selected.map { $0.isTextSubtitleStream == true },
            selectedLanguage: selected?.language,
            texts: texts
        ) {
            item.setSubtitleTrack(index: i, secondary: false)
        }
        if let want = HearthFilterDebug.captions,
           let s = streams.first(where: { want == "picture" ? $0.isTextSubtitleStream == false : $0.isTextSubtitleStream == true }),
           let i = s.index
        {
            item.setSubtitleTrack(index: i, secondary: false)
            if !item.subtitlesEnabled {
                item.setSubtitlesEnabled(true)
            }
            #if DEBUG
            NSLog("%@", "HWFILTER caption chosen picture=\(s.isTextSubtitleStream == false) on=\(item.subtitlesEnabled)")
            #endif
        }
    }

    /// The item's text caption choice did not reach the engine: select the engine's own text track of it.
    private func textCaptionReached() {
        guard let item, item.subtitlesEnabled,
              item.subtitleStreams.first(where: { $0.index == item.subtitleTrackIndex(secondary: false) })?.isTextSubtitleStream == true,
              mpv.player.selectedSubtitle(for: .primary) == nil,
              let t = mpv.player.subtitleTracks.first(where: { $0.subtitleCapabilities?.supportsLiveText == true })
        else { return }

        mpv.player.selectSubtitle(t.id, for: .primary)
        #if DEBUG
        NSLog("%@", "HWFILTER caption engine text selected")
        #endif
    }

    private func positionEvent() {
        if !gapRead {
            eventTimes.append(Date().timeIntervalSince1970)
            if eventTimes.count >= 60, let gap = HearthFilterRule.medianGapMs(eventTimes) {
                gapRead = true
                #if DEBUG
                NSLog("%@", "HWFILTER gap ms=\(gap)")
                #endif
                if HearthFilterRule.addReader(gapMs: gap) {
                    loops.append(Task { [weak self] in
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .milliseconds(HearthFilterRule.readerMs))
                            guard let self, !finished else { return }

                            if !HearthFilterRule.mutes(answer, converted: converted).isEmpty {
                                tick()
                            }
                        }
                    })
                }
            }
        }
        tick()
    }

    /// One reading of the position: the mute, then a picture caption.
    private func tick() {
        guard !finished else { return }

        if captionPending, asked {
            chooseCaption()
        } else if !captionPending, !textChecked, position > 2 {
            textChecked = true
            textCaptionReached()
        }
        let pos = position
        let windows = HearthFilterRule.mutes(answer, converted: converted)
        let actions = HearthFilterRule.step(&mute, pos: pos, windows: windows, playerMuted: mpv.player.isMuted)
        for a in actions {
            switch a {
            case let .on(w):
                mpv.player.setMuted(true)
                record(["kind": "mute", "pos": r3(pos), "start": w.start, "end": w.end])
                #if DEBUG
                NSLog("%@", "HWFILTER mute on pos=\(r3(pos)) window=\(w.start)-\(w.end)")
                #endif

            case let .off(w):
                if mpv.player.isMuted {
                    mpv.player.setMuted(false)
                }
                #if DEBUG
                NSLog("%@", "HWFILTER mute off pos=\(r3(pos)) window=\(w.start)-\(w.end)")
                #endif

            case .hold:
                mpv.player.setMuted(true)
            }
        }

        // a picture caption (the text one is blanked where it is stored) is hidden for each cue of a mute
        let picture = item.map { i in
            i.subtitlesEnabled && i.subtitleStreams
                .first { $0.index == i.subtitleTrackIndex(secondary: false) }?
                .isTextSubtitleStream == false
        } ?? false
        let hide = picture && HearthFilterRule.captionHidden(at: pos, cues: HearthFilterRule.cues(answer))
        if hide != hiddenCaption {
            hiddenCaption = hide
            mpv.player.setSubtitlesVisible(!hide)
            if hide {
                record(["kind": "blank", "pos": r3(pos), "n": 1])
            }
            #if DEBUG
            NSLog("%@", "HWFILTER caption \(hide ? "hidden" : "shown") pos=\(r3(pos))")
            #endif
        }
    }

    /// A text caption was blanked (from HearthFilterCaption): counts and the time only.
    func blanked(_ n: Int) {
        let pos = r3(position)
        record(["kind": "blank", "pos": pos, "n": n])
        #if DEBUG
        NSLog("%@", "HWFILTER caption blanked=\(n) pos=\(pos)")
        #endif
    }

    private func r3(_ x: Double) -> Double {
        (x * 1000).rounded() / 1000
    }

    private func record(_ e: [String: Any]) {
        var e = e
        e["at"] = Int(Date().timeIntervalSince1970 * 1000)
        events.append(e)
    }

    /// One batch to the house, in posts of at most 40 events; a refused or failed post is dropped, never retried.
    private func post() {
        guard !events.isEmpty, let m = HearthHousehold.shared.current() else { return }

        let all = events
        events = []
        let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        let id = itemID
        let converted = converted
        for r in HearthFilterRule.batches(all.count) {
            let body: [String: Any] = ["item": id, "build": build, "converted": converted, "events": Array(all[r])]
            guard let data = try? JSONSerialization.data(withJSONObject: body) else { continue }

            Task {
                let (status, _) = await HearthFilter.call("POST", "media/filter/events", query: nil, token: m.token, body: data)
                #if DEBUG
                NSLog("%@", "HWFILTER post status=\(status) events=\(r.count)")
                #endif
            }
        }
    }

    /// The end of a play: the filter's own mute lifted, a hidden caption shown, the last batch posted.
    func finish() {
        guard !finished else { return }

        finished = true
        if mute.ours, mpv.player.isMuted {
            mpv.player.setMuted(false)
        }
        if hiddenCaption {
            mpv.player.setSubtitlesVisible(true)
        }
        post()
        loops.forEach { $0.cancel() }
        bag = nil
        HearthFilter.shared.setPlaying(nil)
        if Self.current === self {
            Self.current = nil
        }
    }
}
