//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthStopEnd.swift: a stop time's end (order 2026-11-22-1240-DQI) [via Archiver]. Ours, MPL-2.0.
// Under a stop time nothing starts that would end past it, by any way in (upstream's PlayMediaAction, which every Play,
// resume, episode, trailer, shuffle, guide row and remote play command goes through, and MediaSession.playNewItem, the
// queue's next and previous); at an end nothing plays by itself, whatever the next-episode setting (MediaSession.ended);
// at the time a film playing or paused is paused, its place kept as a stop keeps it (upstream's stopped report carries
// the place), the player closed, and the closing screen drawn (USER-SCRIPT.md section 4 lines 52 and 53), to order DPZ's
// picked render closing-2: the pill at its top, the house with its lights out, "All done for now." and "Ask Mom or Dad
// for more time.", and "Your place is saved." when a film was closed. No shelf, search, Play or PIN pad: while it stands
// it is drawn in place of the whole app (HearthGate), so nothing of the shelf shows, not even for a moment. It stands after Watch is closed
// and opened and after a restart (the device keeps the
// last stop time it read), and with nothing connected the kept stop time holds on the device's clock until its 05:00
// (line 54). It gives way by itself when the stop time is moved later or lifted, and at 05:00. The rules:
// HearthStopEndRule in HearthStopRules.swift.
//

import Combine
import FactoryKit
import JellyfinAPI
import SwiftUI

@MainActor
final class HearthStopEnd: ObservableObject {

    static let shared = HearthStopEnd()

    /// Whether the closing screen stands, and why.
    @Published
    private(set) var closing: HearthStopEndRule.Closing = .none
    /// Line 53's third line: a film playing or paused at the time was closed.
    @Published
    private(set) var placeSaved = false

    /// The home's rows: nothing on them ends in time (HearthStopShelf tells it as it draws).
    var shelfNothingFits = false

    private static let keptKey = "hearth.stop.kept"

    /// Order DVQ: the kept stop time read straight from the device (no `shared`, so the shelf's watch can ask it first).
    static func keptOnDisk() -> HearthStopEndRule.Kept? {
        guard let d = UserDefaults.standard.data(forKey: keptKey) else { return nil }

        return try? JSONDecoder().decode(HearthStopEndRule.Kept.self, from: d)
    }

    private var kept: HearthStopEndRule.Kept?
    private var timer: Timer?
    private var readingSink: AnyCancellable?
    private var lastRead = Date.distantPast
    private var asking = false
    #if DEBUG
    private var wasPlaying = false
    #endif

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.keptKey) {
            kept = try? JSONDecoder().decode(HearthStopEndRule.Kept.self, from: d)
        }
        readingSink = HearthSwitch.shared.$reading.sink { r in
            Task { @MainActor in HearthStopEnd.shared.took(r) }
        }
        tick()
        let t = Timer(timeInterval: HearthStopEndRule.watchEvery, repeats: true) { _ in
            Task { @MainActor in HearthStopEnd.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The stop time standing: the house's last answer; before any answer (a cold open, nothing connected), the one the
    /// device kept, on its own clock.
    var standing: HearthStopRule.Standing? {
        if let r = HearthSwitch.shared.reading {
            return r.stop
        }
        return HearthStopEndRule.keptStanding(kept, deviceNow: HearthStopClock.deviceNow)
    }

    var houseNow: TimeInterval {
        if HearthSwitch.shared.reading == nil, !HearthStopClock.known, let kept {
            return HearthStopClock.deviceNow + kept.offset
        }
        return HearthStopClock.houseNow
    }

    // MARK: the watch, once a second

    func tick() {
        let s = standing
        let house = houseNow
        let session = Container.shared.mediaPlayerManager().currentSession
        let playing = session.map { $0.state != .stopped } ?? false

        #if DEBUG
        if playing != wasPlaying {
            wasPlaying = playing
            NSLog("%@", "HWEND player \(playing ? "up" : "gone") stop_at=\(s.map { String(Int($0.at)) } ?? "none") house=\(Int(house))")
        }
        #endif
        if let session, HearthStopEndRule.closesPlayer(stopAt: s?.at, houseNow: house, playing: playing) {
            closePlayer(session, at: s?.at ?? house)
        }
        let c = HearthStopEndRule.closing(
            stopAt: s?.at,
            houseNow: house,
            endedUnder: kept?.endedUnder.map(TimeInterval.init),
            nothingFits: shelfNothingFits
        )
        if c != closing {
            closing = c
            HearthLog.line("stop: the closing screen \(c == .none ? "gave way" : "drew")")
            #if DEBUG
            NSLog("%@", "HWEND closing=\(c) stop_at=\(s.map { String(Int($0.at)) } ?? "none") house=\(Int(house))")
            #endif
        }
        if c == .none, placeSaved, !playing {
            placeSaved = false
        }
        // a time moved earlier or later on another screen, or lifted, is read in time while a film plays or the closing
        // screen stands (the shelf's own read, every 30 s, does not run while the player is up)
        if (s != nil && playing) || c != .none, !asking, Date().timeIntervalSince(lastRead) >= HearthStopEndRule.readEvery {
            asking = true
            lastRead = Date()
            Task { @MainActor in
                await HearthSwitch.shared.read(why: "stop watch")
                HearthStopEnd.shared.asking = false
            }
        }
    }

    /// Line 53: paused, its place kept as a stop keeps it (the stopped report carries the place), the player closed.
    private func closePlayer(_ session: MediaSession, at: TimeInterval) {
        session.setPlaybackRequestStatus(status: .paused)
        placeSaved = true
        #if DEBUG
        NSLog("%@", "HWEND close stop_at=\(Int(at)) house=\(Int(houseNow)) position_s=\(session.observedSeconds.ticks / 10_000_000)")
        #endif
        HearthLog.line("stop: the time came during a film: paused, its place kept, the player closed")
        session.stop()
    }

    // MARK: what the device keeps

    private func took(_ r: HearthSwitch.Reading?) {
        guard let r else { return }

        let k = HearthStopEndRule.keep(
            stopAt: r.stopAt,
            stopEnds: r.stopEnds,
            family: r.family,
            offset: HearthStopClock.offset,
            houseNow: HearthStopClock.houseNow,
            was: kept
        )
        if k != kept {
            kept = k
            save()
        }
    }

    private func save() {
        if let kept, let d = try? JSONEncoder().encode(kept) {
            UserDefaults.standard.set(d, forKey: Self.keptKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.keptKey)
        }
    }

    /// The household sign-out: nothing of this person stays.
    func forget() {
        kept = nil
        save()
        closing = .none
        placeSaved = false
    }

    // MARK: the hooks in upstream's files

    /// PlayMediaAction and MediaSession.playNewItem: may this play start. Under a stop time, only what is left from where
    /// it starts ends by then; with the closing screen standing, nothing. A refused Play starts nothing, and the film's
    /// page swaps Play for line 51's two lines at once.
    static func mayStart(_ intent: PlaybackIntent) -> Bool {
        let me = shared
        guard me.closing == .none else {
            me.refused(why: "the closing screen stands")
            return false
        }
        guard let s = me.standing else { return true }

        let start = intent.configuration.startSeconds?.ticks ?? intent.item.userData?.playbackPositionTicks
        let ok = HearthStopEndRule.mayStart(
            runTimeTicks: intent.item.runTimeTicks,
            startTicks: start,
            stopAt: s.at,
            houseNow: me.houseNow
        )
        if !ok {
            me.refused(why: "it would end past the stop time")
        }
        return ok
    }

    private func refused(why: String) {
        HearthStopFit.shared.askNow()
        HearthLog.line("stop: a play was not started: \(why)")
        #if DEBUG
        NSLog("%@", "HWEND refused why='\(why)' house=\(Int(houseNow))")
        #endif
    }

    /// MediaSession.ended: does the next item play by itself. Under a stop time, never, whatever the next-episode setting,
    /// and the end is kept: if nothing else fits, the closing screen draws.
    static func nextPlaysByItself(_ item: BaseItemDto, setting: Bool) -> Bool {
        let me = shared
        guard let s = me.standing else { return HearthStopEndRule.nextPlaysByItself(standing: false, setting: setting) }

        var k = me.kept ?? HearthStopEndRule.Kept(stopAt: Int(s.at), stopEnds: s.ends.map { Int($0) }, offset: HearthStopClock.offset)
        k.stopAt = Int(s.at)
        k.endedUnder = Int(s.at)
        me.kept = k
        me.save()
        HearthStopFit.shared.askNow()
        HearthLog.line("stop: a film ended under a stop time; nothing follows by itself")
        #if DEBUG
        NSLog("%@", "HWEND ended setting=\(setting) stop_at=\(Int(s.at)) house=\(Int(me.houseNow))")
        #endif
        return HearthStopEndRule.nextPlaysByItself(standing: true, setting: setting)
    }
}

// MARK: - The closing screen (line 53), drawn to order DPZ's picked render closing-2

struct HearthStopClosing: View {

    @ObservedObject
    private var end = HearthStopEnd.shared

    @Environment(\.horizontalSizeClass)
    private var size

    var body: some View {
        if end.closing != .none {
            let wide = size == .regular
            ZStack(alignment: .topLeading) {
                HearthCanvas()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Image("HearthClosingHouse")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: wide ? 600 : 300)
                        .accessibilityHidden(true)
                    Text(HearthStopWords.allDone)
                        .font(.system(size: wide ? 64 : 38, weight: .bold, design: .rounded))
                        .foregroundStyle(HearthPalette.ink)
                        .padding(.top, wide ? 32 : 40)
                        .accessibilityIdentifier("hw.closing.done")
                    Text(HearthStopWords.askMore)
                        .font(.system(size: wide ? 30 : 21))
                        .foregroundStyle(HearthPalette.secondary)
                        .padding(.top, wide ? 14 : 16)
                        .accessibilityIdentifier("hw.closing.ask")
                    if end.placeSaved {
                        Text(HearthStopWords.placeSaved)
                            .font(.system(size: wide ? 30 : 21))
                            .foregroundStyle(HearthPalette.secondary)
                            .padding(.top, wide ? 14 : 18)
                            .accessibilityIdentifier("hw.closing.saved")
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 28)
                .allowsHitTesting(false)
                // outside the shelf's toolbar the pill is offered the whole screen: its own size only
                HearthPill()
                    .fixedSize()
                    .padding(.leading, 20)
                    .padding(.top, 10)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hw.closing")
        }
    }
}
