//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOutsideWatch.swift: a film playing for a person outside the house when the owner takes them out
// (order GAQ, script 5h step 316, 2026-12-07) [via Archiver]. Ours, MPL-2.0. The shelf reads the house every 30 s, but
// not while the player is up, and a film already loaded plays on after the house disables the person. So while a film
// plays on a phone outside the house, GET /media/ask is read every 20 s; taken out (or gone) pauses the film, closes the
// player and has the gate read the house, which draws line 64 in place of the whole app. The rules:
// HearthOutsideRule.readsWhilePlaying and closesPlayer in HearthOutsideRules.swift.
//

import FactoryKit
import Foundation

@MainActor
final class HearthOutsideWatch {

    private static var shared: HearthOutsideWatch?

    private var timer: Timer?
    private var lastRead = Date.distantPast
    private var asking = false

    static func start() {
        guard shared == nil else { return }

        let w = HearthOutsideWatch()
        shared = w
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            Task { @MainActor in HearthOutsideWatch.shared?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        w.timer = t
    }

    private func tick() {
        let outside = HearthHousehold.shared.current()?.source == .outside
        let session = Container.shared.mediaPlayerManager().currentSession
        let playing = session.map { $0.state != .stopped } ?? false
        guard !asking, let token = HearthOutside.token,
              HearthOutsideRule.readsWhilePlaying(outside: outside, playing: playing, sinceLast: Date().timeIntervalSince(lastRead))
        else { return }

        asking = true
        lastRead = Date()
        Task { @MainActor in
            let state = await HearthOutside.read(token)
            self.asking = false
            guard HearthOutsideRule.closesPlayer(state),
                  let s = Container.shared.mediaPlayerManager().currentSession, s.state != .stopped else { return }

            HearthLog.line("outside: taken out during a film: paused, the player closed")
            #if DEBUG
            NSLog("%@", "HWOUT watch closed the player state=\(state.word)")
            #endif
            s.setPlaybackRequestStatus(status: .paused)
            let session = s
            session.stop()
            NotificationCenter.default.post(name: HearthOutside.recheck, object: nil)
        }
    }
}
