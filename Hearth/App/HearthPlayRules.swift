//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthPlayRules.swift: the player's house rules (order 2026-11-15-1914-CGJ, W7) [via Ultra]. Ours, MPL-2.0.
// Foundation only, so Hearth/Check compiles and runs them as they are: the at-home rule, the cap, the step down ladder,
// the away line's numbers, and the words of USER-SCRIPT.md section 4 lines 5 and 6.
//

import Foundation

/// At home only when the house's media address answered inside the limit with the id POST /media/token gave.
enum HearthHomeRule {

    /// The limit on the LAN's GET /System/Info/Public, seconds.
    static let limit: TimeInterval = 1

    private static func clean(_ id: String?) -> String? {
        guard let id else { return nil }

        let c = id.lowercased().replacing("-", with: "").trimmingCharacters(in: .whitespaces)
        return c.isEmpty ? nil : c
    }

    /// `answerID` is the `Id` of the LAN's answer (nil: no answer inside the limit); `serverID` is the token's.
    /// Another network's same address is not the house: only the same id is.
    static func isHome(answerID: String?, serverID: String?) -> Bool {
        guard let a = clean(answerID), let s = clean(serverID) else { return false }

        return a == s
    }

    /// The `Id` of a GET /System/Info/Public answer.
    static func answerID(_ data: Data?) -> String? {
        guard let data, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }

        return obj["Id"] as? String
    }
}

/// The address a seed is made at (order DUM, 2026-11-22): always the public one, at home or away. The LAN address
/// is never asked by the seed: since order CYT the house may answer a placeholder nobody listens on as `lan_url`,
/// so a seed on the house's Wi-Fi asked there failed at every open. The LAN is used only after the at-home probe
/// (HearthHome.check, the house's own id inside 1 s) has proved it, on the session the seed made.
enum HearthSeedRule {
    static func address(lan: URL, public pub: URL, home: Bool) -> URL {
        pub
    }
}

/// The step down (order DFT): a stall of 8 s away asks again a real step below the rate the film was playing at, its
/// own rate halved, and halved again on each stall, never under the smallest step; after the smallest step, the
/// too-slow line. (Order CGJ halved the house's cap: 4, then 2, then 1 Mbps.)
enum HearthLadder {

    static let stallSeconds: TimeInterval = 8
    /// The smallest step, 1 Mbps: the last rung of order CGJ's ladder at the house's first figure.
    static let smallest = 1_000_000

    /// The ask of rung `rung` (1 after the first stall): `playing`, the rate the film was playing at in bits a second,
    /// halved `rung` times, never under the smallest step. Rung 0 is the film's own ask (HearthCapRule).
    static func rate(playing: Int, rung: Int) -> Int {
        max(smallest, max(playing, 0) >> min(max(rung, 0), 40))
    }

    /// The next rung after a stall, nil once the smallest step was asked. A film at or under the smallest step gets
    /// one step, to it.
    static func next(after rung: Int, playing: Int) -> Int? {
        rung <= 0 || rate(playing: playing, rung: rung) > smallest ? max(rung, 0) + 1 : nil
    }
}

/// The ask before any stall (order DFT, the owner 2026-11-21: "Don't cap the speed of watching"): at home and away the same,
/// upstream's own ask and never under the film's own rate, so a film plays at the size and rate it sits at; no height
/// limit. Away the house's `away_max_bitrate` is honoured only as a ceiling on the picture, the house's to set again
/// one day: it binds a film whose own rate is above it, and today's figure (120 Mbps, order DFR) binds none.
enum HearthCapRule {

    /// `upstream`: upstream's own ask; `film`: the film's own rate (nil when the house gave none); `serverCap`: the
    /// house's figure.
    static func maxBitrate(home: Bool, upstream: Int, film: Int?, serverCap: Int?) -> Int {
        let own = max(upstream, film ?? 0)
        guard !home, let serverCap, serverCap > 0, serverCap < (film ?? own) else { return own }

        return serverCap
    }

    /// The height the player may ask for: upstream's own (nil, no limit), at home and away (order CGJ's 720 away is gone).
    static func maxHeight(home: Bool, upstream: Int?) -> Int? {
        upstream
    }

    /// GET /media/server's `away_max_bitrate`.
    static func serverCap(_ data: Data?) -> Int? {
        guard let data, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }

        if let n = obj["away_max_bitrate"] as? Int, n > 0 {
            return n
        }
        if let d = obj["away_max_bitrate"] as? Double, d > 0 {
            return Int(d)
        }
        return nil
    }
}

/// One POST /media/away per away play: the film, the minutes watched, the megabytes the player counted.
enum HearthAwayRule {

    static func megabytes(bytes: Int64) -> Double {
        (Double(max(bytes, 0)) / 1_000_000 * 10).rounded() / 10
    }

    static func minutes(seconds: Double) -> Double {
        (max(seconds, 0) / 60 * 10).rounded() / 10
    }

    /// Megabits a second over the seconds the bytes came in.
    static func averageMbps(bytes: Int64, seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }

        return (Double(max(bytes, 0)) * 8 / seconds / 1_000_000 * 100).rounded() / 100
    }

    /// The body, or nil when nothing was watched (an away open that never played posts nothing).
    static func body(itemID: String, seconds: Double, bytes: Int64) -> Data? {
        guard seconds >= 1 else { return nil }

        let obj: [String: Any] = ["item_id": itemID, "minutes": minutes(seconds: seconds), "megabytes": megabytes(bytes: bytes)]
        return try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    }
}

/// A place in a film as the script writes it: 41:10, or 1:02:03 past the hour.
enum HearthClock {
    static func text(seconds: Int) -> String {
        let s = max(seconds, 0)
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
}

/// The words of USER-SCRIPT.md section 4 lines 5 and 6, and the two places of Job 2, letter for letter.
enum HearthPlayWords {
    static let slow = "Slow signal. Lowering the picture to keep it playing."
    static func tooSlow(at place: String) -> String {
        "The signal is too slow to play right now. Your place is saved at \(place)."
    }

    static let ready = "Getting it ready."
    static let stillReady = "Still getting it ready. It will start by itself."
    static let continueWatching = "Continue watching"
    static func resume(from place: String) -> String {
        "Resume from \(place)"
    }

    /// When the second getting-ready line replaces the first. Order DFL: no line on opening Watch (the films live at
    /// the office since 2026-11-21, so every play is the outside path and an away line told nobody anything).
    static let stillAfter: TimeInterval = 30
    /// How long the slow-signal line stays after a step down.
    static let slowLineSeconds: TimeInterval = 6
}

/// What the player's line says, from the state of one play.
enum HearthPlayLine {
    /// `sincePlay`: seconds since Play; `moved`: the picture has moved; `slowUntil`: the slow line's end, as seconds since
    /// Play; `floorAt`: the place saved at the floor.
    static func line(home: Bool, sincePlay: TimeInterval, moved: Bool, slowUntil: TimeInterval?, floorAt: Int?) -> String? {
        if let floorAt {
            return HearthPlayWords.tooSlow(at: HearthClock.text(seconds: floorAt))
        }
        if let slowUntil, sincePlay < slowUntil {
            return HearthPlayWords.slow
        }
        if home || moved {
            return nil // at home a film starts as it sits on the shelf, and no line shows
        }
        return sincePlay < HearthPlayWords.stillAfter ? HearthPlayWords.ready : HearthPlayWords.stillReady
    }
}
