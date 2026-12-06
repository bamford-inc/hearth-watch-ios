//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOfflineTimerRules.swift: offline films, the timer and renew (order 2026-11-21-0902-DBB) [via Engineer].
// Ours, MPL-2.0. The owner's ruling 2026-11-21, ledger A0349: "with a timer for them to expire". Script: USER-SCRIPT.md section 4
// lines 36 to 38, section 5f group R. Foundation only, so Hearth/Check compiles it. The store that uses it is
// HearthOffline.swift; the words on screen are HearthOfflineViews.swift.
//
// The time the timer counts from is the latest of three: the device's clock; the latest time the app has ever seen,
// kept on the device and carried forward by the device's own running time (a monotonic clock that a clock change does
// not move) while the device has not restarted; and the house's own time whenever the house answers, kept the same way.
// So a clock set back adds nothing, and a clock set forward ends a film early (renew puts that right).
//

import Foundation

/// The script's words for the timer and renew, letter for letter (section 4, lines 37 and 38).
enum HearthOfflineTimerWords {
    static let ranOut = "Time ran out. The download was removed."
    static let renew = "Renew"
    static func renewed(_ days: Int) -> String {
        "Renewed. \(days) \(days == 1 ? "day" : "days") left."
    }

    static let renewFoot = "A film can be renewed when the house answers."
    static let gone = "No longer on the house's shelf. It can't be renewed."
}

/// The latest time the app has seen, and where the device's running time stood at that moment.
struct HearthOfflineClock: Codable, Equatable {
    /// Seconds since 1970.
    var high: Double
    /// The device's running time at that moment (seconds, monotonic, counting through sleep).
    var running: Double
    /// The device's boot it was read in: the running time starts again at a restart.
    var boot: String
}

enum HearthOfflineTimer {

    static let day: Double = 86400

    // MARK: the time it counts from

    /// The latest of the device's clock and the kept time carried forward by the running time since it was kept. After
    /// a restart (another boot, or a running time behind the kept one) the kept time is not carried, only held.
    static func now(device: Double, kept: HearthOfflineClock?, running: Double, boot: String) -> Double {
        guard let kept else { return device }

        let carried = kept.boot == boot && running >= kept.running ? kept.high + (running - kept.running) : kept.high
        return max(device, carried)
    }

    /// The kept time raised: to the time it counts from now, or to the house's own time when that is later.
    static func raise(
        _ kept: HearthOfflineClock?,
        device: Double,
        running: Double,
        boot: String,
        house: Double? = nil
    ) -> HearthOfflineClock {
        let t = max(now(device: device, kept: kept, running: running, boot: boot), house ?? 0)
        return HearthOfflineClock(high: t, running: running, boot: boot)
    }

    // MARK: the end

    /// The length of a day the timer counts: a day, or a minute on the walk's short clock.
    static func dayLength(short: Bool) -> Double {
        short ? 60 : day
    }

    /// The end: the length picked, from the moment the control reads "Downloaded" (line 35).
    static func end(from start: Double, days: Int, dayLength: Double = day) -> Double {
        start + Double(HearthOfflineRule.days(days)) * dayLength
    }

    /// Renew: the same length again, from now (line 38).
    static func renewed(now: Double, days: Int, dayLength: Double = day) -> Double {
        end(from: now, days: days, dayLength: dayLength)
    }

    /// The end and the now the words are read against. On the short clock the length's start stays where it was and
    /// each minute since reads as a day, so a 2 day film counts down through days, hours and "Leaves today at" one fixed
    /// time in two minutes. Otherwise the end and the now themselves.
    static func wordsClock(end: Double, now: Double, days: Int, dayLength: Double = day) -> (end: Double, now: Double) {
        guard dayLength != day else { return (end, now) }

        let k = day / dayLength
        let start = end - Double(HearthOfflineRule.days(days)) * dayLength
        return (start + (end - start) * k, start + (now - start) * k)
    }

    // MARK: leaving

    enum Leave: Equatable {
        case stays
        /// Removed now: the file, the record, the room back; the house told at its next answer.
        case now
        /// It is playing: it plays to its end, and is removed when the player closes.
        case afterPlay
    }

    static func leave(end: Double?, now: Double, playing: Bool) -> Leave {
        guard let end, now >= end else { return .stays }

        return playing ? .afterPlay : .now
    }

    /// The device's own clock time to ask iOS for background time at: the earliest end still to come, moved by however far
    /// the time it counts from is ahead of the device's clock. Nil with nothing to end.
    static func wake(ends: [Double], now: Double, device: Double) -> Double? {
        guard let first = ends.filter({ $0 > now }).min() else { return ends.isEmpty ? nil : device }

        return device + (first - now)
    }

    // MARK: renew and the house's shelf

    /// "Renew" shows while the house answers, on a film on the device that is still on the house's shelf (line 38).
    static func renewShown(reachable: Bool, onDevice: Bool, gone: Bool) -> Bool {
        reachable && onDevice && !gone
    }

    /// The film's page from what is kept on the device: while the house cannot be reached, and also for a film on
    /// the device the house no longer has on its shelf (its page answers 404), so it still plays (step 180).
    static func keptPage(reachable: Bool, named: Bool, goneOnDevice: Bool) -> Bool {
        named && (!reachable || goneOnDevice)
    }

    /// The foot line of the list: while the house cannot be reached and a film is in the list.
    static func footShown(reachable: Bool, films: Int) -> Bool {
        !reachable && films > 0
    }

    /// Renew's answer (POST /media/offline/renew, order DAX: the ask's shape): read only whole.
    struct Renewed: Equatable {
        var end: Double
        var now: Double
        var days: Int
        var pass: String
    }

    static func renewAnswer(_ o: [String: Any]) -> Renewed? {
        guard let a = HearthOfflineRule.ask(o) else { return nil }

        return Renewed(end: a.end, now: a.now, days: a.days, pass: a.pass)
    }

    /// The film's own page asked of the house as the person: 404 (or 400) while the film shows by the pill is a film gone
    /// from the house's shelf; any answer of the film is on it; no answer leaves it as it was.
    static func gone(status: Int, shows: Bool, was: Bool) -> Bool {
        switch status {
        case 200: false
        case 400, 404: shows ? true : was
        default: was
        }
    }

    /// The house's own time from any of its offline answers ("now", seconds since 1970); nil when absent or absurd.
    static func houseTime(_ o: [String: Any]?) -> Double? {
        guard let n = (o?["now"] as? NSNumber)?.doubleValue, n > 1_700_000_000, n < 5e9 else { return nil }

        return n
    }

    // MARK: the line where a run-out film's row was (line 37)

    /// The titles that show the line: kept until the list is closed, and shown once.
    static func ranOut(_ kept: [String], adding title: String) -> [String] {
        kept.contains(title) ? kept : kept + [title]
    }
}
