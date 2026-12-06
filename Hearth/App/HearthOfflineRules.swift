//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOfflineRules.swift: offline films, the rules and the script's words (order 2026-11-21-0902-DAZ)
// [via Engineer]. Ours, MPL-2.0. The owner's ruling 2026-11-21, ledger A0349. Script: USER-SCRIPT.md section 4 lines 34 to 42,
// section 5f group Q. Foundation only, so Hearth/Check compiles it. The store, the download and the play are
// HearthOffline.swift; the control and the list are HearthOfflineViews.swift.
//

import Foundation

/// The script's words, letter for letter (section 4, lines 34 to 42; Job 11).
enum HearthOfflineWords {
    static let download = "Download"
    static let gettingReady = "Getting it ready"
    static let gettingReadyLine =
        "The house is making a smaller copy, one film at a time. A long film can take an hour. It downloads by itself when it is ready."
    static func downloading(_ percent: Int) -> String {
        "Downloading: \(percent)%"
    }

    static func paused(_ percent: Int) -> String {
        "Paused at \(percent)%"
    }

    static let pausedLine = "It goes on by itself when the house answers."
    static let downloaded = "Downloaded"
    static let stop = "Stop the download"
    static let remove = "Remove download"
    static let couldNot = "The house couldn't get this film ready. Nothing was downloaded."
    static let keepFor = "Keep it for"
    static let lengths = ["2 days", "7 days", "30 days"]
    static let removedByItself = "When the time is up the film is removed by itself."
    static func about(_ gb: String) -> String {
        "About \(gb)"
    }

    static func noRoom(need: String, free: String) -> String {
        "Not enough room. This film needs about \(need) and \(free) is free."
    }

    /// Line 40: under line 4's line, with a film on the device ("this iPhone" on an iPhone, step 171).
    static func except(_ n: Int, device: String) -> String {
        "Except what is on this \(device): \(n) \(n == 1 ? "film" : "films")."
    }

    static func removed(_ gb: String) -> String {
        "Removed. \(gb) freed."
    }

    static let listTitle = "Downloads"
    static let listEmpty = "Nothing downloaded. Download a film from its page."
    static func total(_ n: Int, _ gb: String) -> String {
        "\(n) \(n == 1 ? "film" : "films"), \(gb)"
    }
}

enum HearthOfflineRule {

    // MARK: the length (line 35; plan assumption 1)

    static let lengths = [2, 7, 30]
    static let defaultDays = 7

    /// 2, 7 or 30; anything else is 7 (the house reads it the same way, media_offline.py).
    static func days(_ picked: Int?) -> Int {
        guard let picked, lengths.contains(picked) else { return defaultDays }

        return picked
    }

    // MARK: sizes

    /// About 1.4 GB for each hour of film (plan section 1, an estimate), before the house says the copy's own size.
    static let gbPerHour = 1.4

    static func estimateBytes(runTimeTicks: Int?) -> Int64 {
        let hours = Double(max(runTimeTicks ?? 0, 0)) / 10_000_000 / 3600
        return Int64((hours * gbPerHour * 1_000_000_000).rounded(.up))
    }

    /// "2.8 GB": one decimal, never under 0.1 (a three-minute film is "0.1 GB", never "0.0 GB").
    static func gb(_ bytes: Int64) -> String {
        let tenths = max(1, Int((Double(max(bytes, 0)) / 100_000_000).rounded()))
        return "\(tenths / 10).\(tenths % 10) GB"
    }

    /// Line 39: room for the film, before the house is asked, and again when the copy's size is known.
    static func fits(need: Int64, free: Int64) -> Bool {
        free >= need
    }

    /// The made-up room of the walk's full device (Debug -hwOfflineFull, step 167): less than the film needs.
    static func fullDeviceFree(need: Int64) -> Int64 {
        max(0, need - max(need / 3, 200_000_000))
    }

    // MARK: the control (line 34)

    enum Phase: Equatable {
        case none
        /// Asked for: the house makes its copy (or waits behind another).
        case gettingReady
        case downloading(Int)
        case paused(Int)
        case downloaded
    }

    /// The control's two lines: its title and the line under it (the time left is the timer's, beside it).
    static func words(_ p: Phase, failed: Bool) -> (title: String, line: String?) {
        switch p {
        case .none: (HearthOfflineWords.download, failed ? HearthOfflineWords.couldNot : nil)
        case .gettingReady: (HearthOfflineWords.gettingReady, HearthOfflineWords.gettingReadyLine)
        case let .downloading(n): (HearthOfflineWords.downloading(n), nil)
        case let .paused(n): (HearthOfflineWords.paused(n), HearthOfflineWords.pausedLine)
        case .downloaded: (HearthOfflineWords.downloaded, nil)
        }
    }

    /// The one choice behind a tap on the control, or none (a tap on "Download" opens the three lengths).
    static func choice(_ p: Phase) -> String? {
        switch p {
        case .none: nil
        case .gettingReady, .downloading, .paused: HearthOfflineWords.stop
        case .downloaded: HearthOfflineWords.remove
        }
    }

    /// How far, in whole per cent: it never falls, and reads 100 only once every byte is on the device.
    static func percent(done: Int64, total: Int64, shown: Int, complete: Bool) -> Int {
        if complete {
            return 100
        }
        guard total > 0 else { return max(0, min(shown, 99)) }

        let now = Int(Double(max(done, 0)) * 100 / Double(total))
        return max(shown, min(now, 99))
    }

    /// "Paused at": a download with no byte for this long, or one the system stopped, while it is not complete.
    static let pausedAfter: TimeInterval = 12

    static func isPaused(lastByte: Date?, started: Date, now: Date, stopped: Bool) -> Bool {
        if stopped {
            return true
        }
        return now.timeIntervalSince(lastByte ?? started) >= pausedAfter
    }

    /// Asked again every this while the house makes the copy, and a stopped piece tried again, while the app is open.
    static let pollSeconds: TimeInterval = 5

    /// The control on a film's page: never on a pinned profile; with no answer yet, only for a film on the device
    /// (a pinned profile never has one).
    static func controlShown(pinned: Bool?, onDevice: Bool) -> Bool {
        if pinned == true {
            return false
        }
        return pinned == false || onDevice
    }

    /// Line 34's last bullet: with the house out of reach and the film not on the device, "Download" is greyed.
    static func downloadGreyed(unreachable: Bool, phase: Phase) -> Bool {
        unreachable && phase == .none
    }

    // MARK: pieces (the copy comes down in ranges, so a stopped download goes on from the pieces it has)

    static func pieceSize(_ total: Int64) -> Int64 {
        min(max(total / 20, 256 * 1024), 16 * 1024 * 1024)
    }

    static func pieces(_ total: Int64) -> [ClosedRange<Int64>] {
        guard total > 0 else { return [] }

        let size = pieceSize(total)
        return stride(from: Int64(0), to: total, by: Int(size)).map { $0 ... min($0 + size, total) - 1 }
    }

    // MARK: the time left (line 36) and the floor

    /// "7 days left" past 24 hours (a part of a day a day, never one day); "23 hours left" down to "1 hour left" when
    /// it ends on tomorrow's date; "Leaves today at 9:42 PM" when it ends today. Nil once the end has passed.
    static func timeLeft(end: Date, now: Date, calendar: Calendar = .current) -> String? {
        let left = end.timeIntervalSince(now)
        guard left > 0 else { return nil }

        if calendar.isDate(end, inSameDayAs: now) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.dateFormat = "h:mm a"
            f.amSymbol = "AM"
            f.pmSymbol = "PM"
            return "Leaves today at \(f.string(from: end))"
        }
        if left > 86400 {
            let d = max(2, Int((left / 86400).rounded(.up)))
            return "\(d) days left"
        }
        let h = max(1, Int((left / 3600).rounded(.up)))
        return h == 1 ? "1 hour left" : "\(h) hours left"
    }

    /// The floor every build holds: a film past its end never plays from the device, and leaves it at the next open.
    static func expired(end: Date?, now: Date) -> Bool {
        guard let end else { return false }

        return now >= end
    }

    /// The device's end: the length picked, from the moment the control reads "Downloaded" (line 35).
    static func end(downloadedAt: Date, days: Int) -> Date {
        downloadedAt.addingTimeInterval(Double(Self.days(days)) * 86400)
    }

    // MARK: which films show (line 40, line 41)

    /// The pill's mode key (HearthShelfRule.modeKey) as a rank: Little kids 0, PG 1, PG-13 2, R 3, Unfiltered 4.
    static func rank(_ modeKey: String?) -> Int? {
        switch modeKey?.lowercased() {
        case "unfiltered": 4
        case "family-r": 3
        case "family-pg-13": 2
        case "family-pg": 1
        case "family-g": 0
        default: nil
        }
    }

    /// A film on the device shows while the pill reads the level it was downloaded under, or a higher one. Unknown
    /// levels show nothing (never a film above the pill).
    static func shows(downloadedUnder: String?, pill: String?) -> Bool {
        guard let p = rank(pill), let d = rank(downloadedUnder) else { return false }

        return p >= d
    }

    /// Play on the page of a film on the device plays the device's copy, unless the house answers at home (line 40).
    static func playsFromDevice(onDevice: Bool, unreachable: Bool, home: Bool) -> Bool {
        onDevice && (unreachable || !home)
    }

    static func deviceWord(isPad: Bool) -> String {
        isPad ? "iPad" : "iPhone"
    }

    // MARK: the house's answer to the ask (POST /media/offline/ask, order DAX)

    struct Ask: Equatable {
        var pass: String
        var end: Double
        var now: Double
        var days: Int
    }

    /// The ask's answer: the door's three words (u, e, s), the end and the house's clock; nil when any is missing.
    static func ask(_ o: [String: Any]) -> Ask? {
        guard let pass = o["pass"] as? String, pass.contains("u="), pass.contains("&e="), pass.contains("&s="),
              let end = (o["end"] as? NSNumber)?.doubleValue, let now = (o["now"] as? NSNumber)?.doubleValue
        else { return nil }

        return Ask(pass: pass, end: end, now: now, days: days((o["days"] as? NSNumber)?.intValue))
    }

    /// The door's state answer: waiting, making, ready (with its bytes), failed, none.
    enum Door: Equatable {
        case making
        case ready(Int64)
        case failed
        case none
    }

    static func door(status: Int, _ o: [String: Any]?) -> Door {
        guard status == 200 || status == 202 else { return .failed }

        switch o?["state"] as? String {
        case "waiting", "making": return .making

        case "ready":
            guard let b = (o?["bytes"] as? NSNumber)?.int64Value, b > 0 else { return .making }

            return .ready(b)

        case "failed": return .failed

        default: return status == 202 ? .making : .none
        }
    }
}

// MARK: order 2026-11-22-0639-DKB [via Engineer]: a copy older than the person's rows (step 172)

extension HearthOfflineRule {
    /// The copy's filter came before the rows last moved on this device (0: never moved here).
    static func olderThanRows(cleaned: Double, moved: Double) -> Bool {
        moved > 0 && cleaned < moved
    }
}

extension HearthOfflineWords {
    /// One plain line, a date and nothing of what is in the film.
    static func cleanedOn(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMMM d"
        return "Plays as it was cleaned on \(f.string(from: d)). Open Watch near the house to bring it up to date."
    }
}
