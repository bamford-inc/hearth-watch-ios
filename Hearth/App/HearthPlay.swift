//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthPlay.swift: play, resume and the away cap (order 2026-11-15-1914-CGJ, W7) [via Ultra]. Ours, MPL-2.0.
// HearthHome (which of the stored server's two addresses the session uses), HearthCap (the bitrate and height the
// player may ask for), HearthMeter (the bytes the player counted), HearthPlayerLine (the player's line, the step down,
// the away post) and HearthResume (the film page's "Resume from"). The rules are in HearthPlayRules.swift.
//

import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import Network
import SwiftUI

// MARK: - At home or away

@MainActor
final class HearthHome: ObservableObject {

    static let shared = HearthHome()

    private static let serverIDKey = "hwServerID"
    private static let lanKey = "hwLanURL"
    private static let publicKey = "hwPublicURL"

    /// At home: the house's media address answered inside 1 s with the house's own id.
    @Published
    private(set) var home = false

    private var monitor: NWPathMonitor?
    private var lastPath: NWPath.Status?

    /// The addresses and the id POST /media/token gave (an id and two addresses, never a token).
    static func remember(lan: URL, public pub: URL, serverID: String) {
        let d = UserDefaults.standard
        d.set(serverID, forKey: serverIDKey)
        d.set(lan.absoluteString, forKey: lanKey)
        d.set(pub.absoluteString, forKey: publicKey)
    }

    static func forget() {
        for k in [serverIDKey, lanKey, publicKey] {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    /// On every open, every return to the foreground (the gate) and every network change (the monitor).
    func check(why: String, opening: Bool) async {
        startWatching()
        guard let session = Container.shared.userSessionManager().currentSession else { return }

        let d = UserDefaults.standard
        let serverID = d.string(forKey: Self.serverIDKey) ?? session.server.id
        // order GAP: a person outside the house is given no house address: no probe, the public name only
        let lan: URL? = HearthOutside.isOutside ? nil : d.string(forKey: Self.lanKey).flatMap(URL.init(string:)) ?? HearthCap.lanURL
        let pub = d.string(forKey: Self.publicKey).flatMap(URL.init(string:)) ?? HearthCap.publicURL

        var answerID: String?
        if let lan, !HearthDebug.unreachable {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = HearthHomeRule.limit
            cfg.timeoutIntervalForResource = HearthHomeRule.limit
            let probe = URLSession(configuration: cfg)
            var req = URLRequest(url: lan.appending(path: "System/Info/Public"), timeoutInterval: HearthHomeRule.limit)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, resp) = try? await probe.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 {
                answerID = HearthHomeRule.answerID(data)
            }
            probe.invalidateAndCancel()
        }
        let atHome = HearthDebug.atHome || HearthHomeRule.isHome(answerID: answerID, serverID: serverID)
        home = atHome

        // which of the stored server's two addresses the session uses (order CVW: the Debug -hwAtHome keeps the public one)
        if let target = atHome && !HearthDebug.atHome ? lan : pub {
            let want = target.normalizedServerConnectionURL ?? target
            let connections = session.server.ensureServerConnections()
            if let c = connections.first(where: { $0.url == want }), session.server.activeServerConnection?.id != c.id {
                session.server.activeServerConnection = c
            }
        }
        HearthLog.line(atHome ? "media: at home (\(why))" : "media: away (\(why))")
        #if DEBUG
        NSLog("%@", "HWPLAY home=\(atHome) why=\(why) answered=\(answerID != nil)")
        #endif
    }

    private func startWatching() {
        guard monitor == nil else { return }

        let m = NWPathMonitor()
        m.pathUpdateHandler = { path in
            Task { @MainActor in
                let shared = HearthHome.shared
                defer { shared.lastPath = path.status }
                guard shared.lastPath != nil, shared.lastPath != path.status || path.status == .satisfied else { return }

                await shared.check(why: "network change", opening: false)
            }
        }
        m.start(queue: DispatchQueue(label: "hearth.home.path"))
        monitor = m
    }
}

// MARK: - The cap

@MainActor
enum HearthCap {

    /// `away_max_bitrate` as GET /media/server gave it on this open; never a number in the build.
    private(set) static var awayMax: Int?
    private(set) static var lanURL: URL?
    private(set) static var publicURL: URL?
    /// The rung of the play now running (0 at Play; the step down raises it).
    static var rung = 0
    /// The rate the film was playing at, bits a second (order DFT): its own rate under the ask, set by the ask before any
    /// stall; the step down starts from it. Nil when the house gave no rate: the step down then takes what the meter counted.
    static var playing: Int?

    /// GET /media/server's answer, read on every open.
    static func took(status: Int, data: Data?) {
        guard status == 200 else {
            HearthLog.line("GET /media/server answered \(status)")
            return
        }

        awayMax = HearthCapRule.serverCap(data) ?? awayMax
        if let data, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            lanURL = (obj["lan_url"] as? String).flatMap(URL.init(string:)) ?? lanURL
            publicURL = (obj["public_url"] as? String).flatMap(URL.init(string:)) ?? publicURL
        }
        #if DEBUG
        NSLog("%@", "HWPLAY cap_from_server=\(awayMax ?? 0)")
        #endif
    }

    #if DEBUG
    /// The probe's switch (order CJR): `-hwForceConverted <bits per second>` asks for less than the film's own rate,
    /// so the house converts the stream. Debug only; Release carries none of it.
    static let forcedConverted: Int? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-hwForceConverted"), i + 1 < a.count, let n = Int(a[i + 1]), n > 0 else { return nil }

        return n
    }()
    #endif

    /// Where the player reads its maximum bitrate (order DFT): before any stall, at home and away, upstream's own ask and
    /// never under the film's own rate (`film`, the media source's bitrate), the house's figure only a ceiling; after a
    /// stall, the step's ask, below the rate the film was playing at.
    static func maxBitrate(film: Int?, upstream: () async throws -> Int) async throws -> Int {
        #if DEBUG
        if let forced = forcedConverted {
            NSLog("%@", "HWPLAY ask max_bitrate=\(forced) rung=\(rung) forced=converted")
            return forced
        }
        #endif
        if rung > 0, let playing {
            let rate = HearthLadder.rate(playing: playing, rung: rung)
            #if DEBUG
            NSLog("%@", "HWPLAY ask max_bitrate=\(rate) rung=\(rung) playing=\(playing) film=\(film ?? 0)")
            #endif
            return rate
        }
        let own = try await upstream()
        let home = HearthHome.shared.home
        let rate = HearthCapRule.maxBitrate(home: home, upstream: own, film: film, serverCap: awayMax)
        playing = film.flatMap { $0 > 0 ? min($0, rate) : nil }
        #if DEBUG
        NSLog("%@", "HWPLAY ask max_bitrate=\(rate) rung=\(rung) film=\(film ?? 0) upstream=\(own) home=\(home)")
        #endif
        return rate
    }

    /// No height limit, at home or away (order DFT; order CGJ's 720 lines away are gone).
    static func maxResolution(_ r: PlaybackResolution) -> PlaybackResolution {
        let h = HearthCapRule.maxHeight(home: HearthHome.shared.home, upstream: r == .max ? nil : r.rawValue)
        guard let h else { return r }

        return PlaybackResolution(rawValue: h) ?? r
    }
}

// MARK: - The bytes the player counted

@MainActor
enum HearthMeter {

    private(set) static var bytes: Int64 = 0
    private static var last: ContinuousClock.Instant?

    static func reset() {
        bytes = 0
        last = nil
    }

    /// One sample of the engine's own input rate (bytes a second), from its timing stream.
    static func sample(rate: Int64) {
        let now = ContinuousClock.now
        if let last {
            let dt = min(last.duration(to: now).seconds, 2)
            bytes += Int64(Double(max(rate, 0)) * dt)
        }
        last = now
    }
}

// MARK: - The player's line, the step down and the away post

@MainActor
@Observable
final class HearthPlayWatch {

    private(set) var line: String?

    private var home = false
    private var engine = "-"
    private var start = Date()
    private var moved = false
    private var firstSeen: Duration?
    private var slowUntil: TimeInterval?
    private var floorAt: Int?
    private var stallSince: Date?
    private var stalls = 0
    private var watched: Double = 0
    private var itemID = ""
    private var posted = false
    private var lastLog = Date()
    private var lastAt = 0
    private var steppedAt: Date?
    private var live = false // order CPV
    private var gaveUp = false
    private var offline = false // order DAZ: the device's copy plays: no line, no step down, no away post

    func run(_ session: MediaSession) async {
        home = HearthHome.shared.home
        start = Date()
        live = HearthLive.isLive(session.item)
        if live, let id = session.item.id {
            HearthLiveSeen.add([id])
        }
        HearthCap.rung = 0
        HearthCap.playing = nil
        HearthMeter.reset()
        AppHealth.begin("first-picture")
        var tick = Date()
        while !Task.isCancelled {
            let now = Date()
            let dt = now.timeIntervalSince(tick)
            tick = now
            step(session, dt: dt, now: now)
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func step(_ s: MediaSession, dt: TimeInterval, now: Date) {
        if let id = s.item.id {
            itemID = id
        }
        if let p = s.player {
            engine = p.displayTitle
        }
        if s.playbackItem?.url.isFileURL == true {
            offline = true
        }
        if s.state == .playback, s.seconds > .zero {
            lastAt = Int(s.seconds.seconds) // the last second actually played, kept past the close
        }
        let playing = s.state == .playback && s.playbackState.isPlaying
        let waiting = s.activity == .loading || s.activity == .buffering || s.playbackState.isBuffering

        if !moved {
            if playing, !waiting {
                if let firstSeen, s.seconds - firstSeen >= .milliseconds(300) {
                    moved = true
                    AppHealth.finish("first-picture")
                    #if DEBUG
                    NSLog("%@", "HWPLAY first-picture ms=\(Int(now.timeIntervalSince(start) * 1000)) home=\(home) engine=\(engine)")
                    #endif
                } else if firstSeen == nil {
                    firstSeen = s.seconds
                }
            }
        } else if floorAt == nil {
            if playing, !waiting {
                watched += dt
            }
            let stalled = waiting && s.playbackRequestStatus == .playing && s.state != .stopped && s.state != .error
            if stalled {
                if stallSince == nil {
                    stallSince = now
                    stalls += 1
                    AppHealth.failed("play-stall", detail: home ? "home" : "away")
                    #if DEBUG
                    NSLog("%@", "HWPLAY stall n=\(stalls) at=\(Int(s.seconds.seconds))")
                    #endif
                } else if let since = stallSince, !home, !offline, now.timeIntervalSince(since) >= HearthLadder.stallSeconds {
                    stepDown(s, now: now)
                }
            } else {
                stallSince = nil
                if playing, let stepped = steppedAt {
                    steppedAt = nil
                    #if DEBUG
                    NSLog("%@", "HWPLAY going-on at=\(lastAt) after_ms=\(Int(now.timeIntervalSince(stepped) * 1000))")
                    #endif
                }
            }
        }

        // order CPV: a live channel with no picture that failed or waited too long: the script's line, then it closes
        if !gaveUp, HearthLiveRule.notAnswering(
            isLive: live, moved: moved, failed: s.state == .error, sinceOpen: now.timeIntervalSince(start), home: home
        ) {
            gaveUp = true
            #if DEBUG
            NSLog("%@", "HWLIVE not-answering ms=\(Int(now.timeIntervalSince(start) * 1000)) failed=\(s.state == .error) home=\(home)")
            #endif
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(HearthLiveRule.lineSeconds))
                s.stop()
            }
        }
        if gaveUp {
            line = HearthLiveWords.notAnswering
            return
        }

        line = offline ? nil : HearthPlayLine.line(
            home: home,
            sincePlay: now.timeIntervalSince(start),
            moved: moved,
            slowUntil: slowUntil,
            floorAt: floorAt
        )
        #if DEBUG
        if now.timeIntervalSince(lastLog) >= 30 {
            lastLog = now
            NSLog("%@", "HWPLAY counters \(counters)")
        }
        #endif
    }

    /// A stall of 8 s away: ask again a step below the rate the film was playing at, from the same second (order DFT);
    /// after the smallest step, the place is saved.
    private func stepDown(_ s: MediaSession, now: Date) {
        let at = Int(s.seconds.seconds)
        stallSince = nil
        if HearthCap.playing == nil { // the house gave no rate: what the meter counted while it played
            let counted = Int(HearthAwayRule.averageMbps(bytes: HearthMeter.bytes, seconds: max(watched, 1)) * 1_000_000)
            HearthCap.playing = counted > 0 ? counted : HearthLadder.smallest
        }
        let playing = HearthCap.playing ?? HearthLadder.smallest
        if let next = HearthLadder.next(after: HearthCap.rung, playing: playing) {
            HearthCap.rung = next
            slowUntil = now.timeIntervalSince(start) + HearthPlayWords.slowLineSeconds
            steppedAt = now
            #if DEBUG
            NSLog("%@", "HWPLAY stepdown rung=\(next) at=\(at) playing=\(playing) ask=\(HearthLadder.rate(playing: playing, rung: next))")
            #endif
            if let item = s.playbackItem {
                s.reload(item)
            }
        } else {
            floorAt = at
            s.setPlaybackRequestStatus(status: .paused)
            #if DEBUG
            NSLog("%@", "HWPLAY floor at=\(at)")
            #endif
        }
    }

    private var counters: String {
        let secs = Date().timeIntervalSince(start)
        return "engine=\(engine) home=\(home) minutes=\(HearthAwayRule.minutes(seconds: watched)) stalls=\(stalls) "
            + "average_mbps=\(HearthAwayRule.averageMbps(bytes: HearthMeter.bytes, seconds: max(watched, 1))) "
            + "megabytes=\(HearthAwayRule.megabytes(bytes: HearthMeter.bytes)) cap_from_server=\(HearthCap.awayMax ?? 0) "
            + "rung=\(HearthCap.rung) at=\(lastAt) open_s=\(Int(secs))"
    }

    /// The player closed: one POST /media/away for an away play.
    func finish() {
        AppHealth.finish("first-picture")
        #if DEBUG
        NSLog("%@", "HWPLAY end \(counters)")
        #endif
        // order DAZ: a play of the device's copy keeps its place on the device, told to the house when it answers;
        // a film whose time ran out while it played leaves the device now
        if offline {
            HearthOfflinePlaying.id = nil
            HearthOffline.shared.keepPlace(itemID, seconds: Double(lastAt))
            HearthOffline.shared.sweep()
            return
        }
        guard !home, !posted, let body = HearthAwayRule.body(itemID: itemID, seconds: watched, bytes: HearthMeter.bytes),
              let m = HearthHousehold.shared.current()
        else { return }

        posted = true
        Task {
            var req = URLRequest(url: HearthLink.base.appending(path: "media/away"), timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("Bearer \(m.token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            let status = await ((try? URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            HearthLog.line("POST /media/away answered \(status)")
            #if DEBUG
            NSLog("%@", "HWPLAY away-post status=\(status)")
            #endif
        }
    }
}

/// The line over the player: getting ready (away, until the picture moves), slow signal, too slow.
struct HearthPlayerLine: View {

    let mediaSession: MediaSession

    @State
    private var watch = HearthPlayWatch()

    // order CJJ: the not-cleaned line, five seconds when the film starts
    @ObservedObject
    private var filter = HearthFilter.shared

    var body: some View {
        VStack {
            if let line = watch.line ?? filter.playerLine {
                Text(line)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(HearthPalette.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.ember.opacity(0.6), lineWidth: 1)
                    }
                    .padding(.top, 128) // below the player's title bar when its controls show
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("hw.play.line")
                    .transition(.opacity)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity) // order CJP: the whole player, so the panel below fills it
        .allowsHitTesting(false)
        .overlay { HearthPlayerFiltersPanel() } // order CJP: the player's Filters, over the paused film
        .animation(.easeOut(duration: 0.2), value: watch.line)
        .task(id: mediaSession.id) {
            await watch.run(mediaSession)
        }
        .onDisappear {
            watch.finish()
            HearthFilterObserver.current?.finish() // order CJJ: the last batch at the end of a play
        }
    }
}

/// Upstream's bitrate and resolution choosers in the player's menu stay hidden (order CGI hid them in Settings).
enum HearthPlayerChoosers {
    static let shown = false
}

// MARK: - Resume from

enum HearthResume {
    /// "Resume from 20:14" on a film's page when the house holds a place in it (Job 2); nil leaves upstream's label.
    static func label(_ item: BaseItemDto?) -> String? {
        guard let item, item.type == .movie, let ticks = item.userData?.playbackPositionTicks, ticks > 0 else { return nil }

        return HearthPlayWords.resume(from: HearthClock.text(seconds: Int(ticks / 10_000_000)))
    }
}
