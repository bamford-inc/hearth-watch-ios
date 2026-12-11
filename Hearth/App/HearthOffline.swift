//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOffline.swift: offline films, a film put on the device and played with nothing connected
// (order 2026-11-21-0902-DAZ) [via Engineer]. Ours, MPL-2.0. The owner's ruling 2026-11-21, ledger A0349.
//
// The ask: POST /media/offline/ask {item, days} to the hearth service (order DAX) answers the door's pass, the end and
// the film's filter; then POST /hearth-offline/ask/<film>?<pass> on the media name (order DAV's door, with the
// person's own sign-in) asks unit 1's maker (order DAT) for the smaller copy, read again every 5 s while the app is open
// until it is ready. The copy then comes down through a background URLSession in pieces (Range requests, one file a
// piece), so it goes on with the app closed and a stopped download goes on from the pieces it has: the door's copy
// carries no ETag or Last-Modified, so the system's own resume data is never made for it.
//
// Kept on the device, in Application Support/HearthOffline/<film>/ (left out of the device's backup): record.json (the
// length, the house's end and clock, the pass, the mode it was asked under, the size, the device's end, the place),
// item.json (the film's page), poster.jpg, filter.json (the house's answer for the film, the track route's own keys) and
// film.mkv. Nothing of it is logged but counts and times (Debug HWOFFLINE lines).
//
// Borrowed (BORROW.md in the order's proof): the shape of the URLSession delegate (progress by taskDescription, the
// finished file moved inside the callback, a cancelled task kept for later) and of MediaPlayerItem.buildDownloaded
// (the downloaded file's URL handed to the player with the item's own media source) from upstream PR #2012 "Download
// Manager" (jellyfin/Swiftfin, head e04e754f0324e3fa7410c4b95722e6b3c89f5b89, MPL-2.0), files
// Shared/Services/DownloadManager/DownloadManager+URLSession.swift and DownloadManager+Playback.swift, rewritten here for
// this fork's MediaPlayerItem and the house's door.
//

import BackgroundTasks
import Combine
import FactoryKit
import Foundation
import Get
import JellyfinAPI
import SwiftUI
import UIKit

// MARK: - Debug switches (Release carries none; archive.sh counts the strings)

enum HearthOfflineDebug {
    #if DEBUG
    /// The walk's full device (step 167): the device reads as having less room than the film needs.
    static let full = ProcessInfo.processInfo.arguments.contains("-hwOfflineFull")
    /// The walk's floor check: every film on the device reads as past its end (a minute ago) from this open.
    static let endPast = ProcessInfo.processInfo.arguments.contains("-hwOfflineEndPast")
    /// The walk's slow copy (steps 168 to 170): "Getting it ready" holds this many seconds from the ask, whatever the
    /// house says, so each state can be read. `-hwOfflineSlow <seconds>`.
    static let slow: TimeInterval? = arg("-hwOfflineSlow").flatMap(TimeInterval.init)
    /// The walk's short clock (order DBB, steps 175 to 179 and 181). `-hwOfflineShortClock minute`: a day of the timer
    /// is a minute, and the words read what is left as if each minute were a day. `-hwOfflineShortClock at=<epoch>`:
    /// the walk sets the second the timer of the film downloaded last ends, once (a renew after it is the timer's own).
    /// Nothing else of the timer is changed.
    static let shortMinute = arg("-hwOfflineShortClock") == "minute"
    static let shortAt: Double? = arg("-hwOfflineShortClock").flatMap { $0.hasPrefix("at=") ? Double($0.dropFirst(3)) : nil }
    /// The walk's clock set back (order DBB, step 181): the device's clock reads this many seconds behind, for the timer
    /// only (the simulator's own clock is never changed). `-hwOfflineClockBack <seconds>`.
    static let clockBack: Double = arg("-hwOfflineClockBack").flatMap(Double.init) ?? 0
    /// The walk's way into the list until its row in Media (order DBD): the list opens at the first shelf.
    static let openList = ProcessInfo.processInfo.arguments.contains("-hwOfflineList")
    /// The walk's ask as the pinned stand-in's device (order DBD, step 189): a film's page asks the house for a
    /// download of it, past the screen that offers none, so the house's refusal can be read.
    static let askPinned = ProcessInfo.processInfo.arguments.contains("-hwOfflineAskPinned")
    /// The walk's copy that could not be brought up to date (order DKB): after a move no film is asked again.
    static let staleFilter = ProcessInfo.processInfo.arguments.contains("-hwOfflineStaleFilter")

    private static func arg(_ name: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }

        return a[i + 1]
    }
    #else
    static let full = false
    static let staleFilter = false
    static let endPast = false
    static let slow: TimeInterval? = nil
    static let shortMinute = false
    static let shortAt: Double? = nil
    static let clockBack: Double = 0
    static let openList = false
    static let askPinned = false
    #endif

    /// A day of the timer (a minute on the short clock).
    static var dayLength: Double {
        HearthOfflineTimer.dayLength(short: shortMinute)
    }

    static func log(_ s: @autoclosure () -> String) {
        #if DEBUG
        NSLog("%@", "HWOFFLINE " + s())
        #endif
    }
}

// MARK: - The record

struct HearthOfflineRecord: Codable, Equatable {
    var item: String
    var title: String
    var days: Int
    var askedAt: Date
    /// The mode key the pill read when it was asked for (HearthShelfRule.modeKey).
    var mode: String?
    var pass: String?
    var houseEnd: Double?
    var houseNow: Double?
    /// The copy's size, once the house says it.
    var bytes: Int64?
    /// asking, making, downloading, downloaded
    var state: String
    var downloadedAt: Date?
    var end: Date?
    var place: Double?
    var placeTold = true
    var counted = false
    var shown = 0
    /// Order DBB: the walk's short clock end set on this record (its second), so a relaunch sets it once.
    var fixedAt: Double?
    /// Order DBB: the house answered that the film is gone from its shelf (no Renew; it plays until its time is up).
    var gone: Bool?
    var renews: Int?
    /// Order DBD: the level the house last allowed the film under (HearthOfflineList.houseLevel), kept for when
    /// nothing is connected.
    var houseLevel: String?
}

/// What the house still has to be told once it answers: a film taken off (release) or a download's megabytes.
struct HearthOfflinePending: Codable, Equatable {
    var item: String
    var why: String
    var megabytes: Double
}

// MARK: - The store and the download

@MainActor
final class HearthOffline: ObservableObject {

    static let shared = HearthOffline()

    @Published
    private(set) var records: [String: HearthOfflineRecord] = [:]
    /// Bytes on the device per film while it comes down (finished pieces plus the pieces in flight).
    @Published
    private(set) var done: [String: Int64] = [:]
    @Published
    private(set) var stopped: Set<String> = []
    /// The house could not make the copy: the line under "Download" until the page is left.
    @Published
    var couldNot: Set<String> = []
    /// Line 39's sentence, per film, until the page is left.
    @Published
    var noRoom: [String: String] = [:]
    /// The three-second line of line 42 ("Removed. 2.8 GB freed.").
    @Published
    private(set) var toast: String?

    /// A place told to the house: the home asks for its rows again (Continue watching, step 173).
    let placeTold = PassthroughSubject<Void, Never>()

    private var lastByte: [String: Date] = [:]
    /// The walk's slow copy only: when the last piece ended (one piece at a time, 6 s apart).
    private var lastPiece: [String: Date] = [:]
    private var inFlight: [String: [Int: Int64]] = [:]
    private var started = false
    private var ticker: Task<Void, Never>?
    private var pending: [HearthOfflinePending] = []
    /// Order DBB: the latest time the app has seen (the timer's floor), kept in clock.json.
    private var clock: HearthOfflineClock? = HearthOffline.loadClock()
    /// Order DBB: the titles of films whose time ran out, for line 37's line in the list (ranout.json), until it closes.
    @Published
    private(set) var ranOut: [String] = []
    @Published
    private(set) var renewing: Set<String> = []
    private var shelfAsked: Date?

    nonisolated static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "HearthOffline", directoryHint: .isDirectory)
    }

    nonisolated static func folder(_ id: String) -> URL {
        root.appending(path: id, directoryHint: .isDirectory)
    }

    nonisolated static func film(_ id: String) -> URL {
        folder(id).appending(path: "film.mkv")
    }

    nonisolated static func piece(_ id: String, _ i: Int) -> URL {
        folder(id).appending(path: "pieces/\(i)")
    }

    private init() {}

    // MARK: opening

    /// On every open (the gate): the records read, a film past its end removed (the floor), the downloads picked up.
    func start() {
        guard !started else {
            sweep()
            return
        }

        started = true
        makeRoot()
        load()
        raiseClock()
        sweep()
        HearthOfflineLoader.shared.attach()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(HearthOfflineRule.pollSeconds))
            }
        }
        HearthOfflineDebug.log(
            "open films=\(records.count) downloaded=\(records.values.count(where: { $0.state == "downloaded" })) clock=\(Int(timerNow().timeIntervalSince1970)) device=\(Int(Self.deviceNow)) ranout=\(ranOut.count)"
        )
        if HearthOfflineDebug.openList {
            Task {
                try? await Task.sleep(for: .seconds(2))
                Container.shared.userSessionManager().routePublisher.send(NavigationRoute(id: "hearth-downloads") {
                    HearthDownloadsPage()
                })
            }
        }
    }

    /// iOS's background time, asked for at a film's end (HearthOfflineWake): the films read and the run-out ones removed,
    /// with no screen; the house is told at its next answer.
    func backgroundSweep() {
        if !started {
            makeRoot()
            load()
        }
        raiseClock()
        HearthOfflineDebug.log("background sweep films=\(records.count)")
        sweep()
    }

    // MARK: the timer's clock (order DBB)

    /// The device's clock (behind by the walk's clock set back, Debug only).
    nonisolated static var deviceNow: Double {
        Date().timeIntervalSince1970 - HearthOfflineDebug.clockBack
    }

    /// The device's running time: monotonic, counting through sleep, never moved by a clock change.
    nonisolated static func running() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
    }

    /// This boot of the device (its running time starts again at a restart).
    nonisolated static let boot: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return "" }

        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buf, &size, nil, 0) == 0 else { return "" }

        return String(cString: buf)
    }()

    nonisolated static func loadClock() -> HearthOfflineClock? {
        guard let data = try? Data(contentsOf: root.appending(path: "clock.json")) else { return nil }

        return try? JSONDecoder().decode(HearthOfflineClock.self, from: data)
    }

    /// The time the timer counts from: the latest of the device's clock, the latest time ever seen and the house's time.
    func timerNow() -> Date {
        Date(timeIntervalSince1970: HearthOfflineTimer.now(device: Self.deviceNow, kept: clock, running: Self.running(), boot: Self.boot))
    }

    /// Raised at every open, while the app runs, and to the house's own time whenever the house answers.
    func raiseClock(house: Double? = nil) {
        let before = timerNow().timeIntervalSince1970
        let c = HearthOfflineTimer.raise(clock, device: Self.deviceNow, running: Self.running(), boot: Self.boot, house: house)
        if house != nil, c.high > before + 1 {
            HearthOfflineDebug.log("clock raised by-house=true ahead_s=\(Int(c.high - Self.deviceNow))")
        }
        clock = c
        try? FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(c) {
            try? data.write(to: Self.root.appending(path: "clock.json"), options: .atomic)
        }
    }

    /// The end of a film downloaded or renewed now, on the timer's clock.
    private func endFromNow(days: Int) -> Date {
        Date(timeIntervalSince1970: HearthOfflineTimer.end(
            from: timerNow().timeIntervalSince1970,
            days: days,
            dayLength: HearthOfflineDebug.dayLength
        ))
    }

    /// iOS is asked for background time at the next end (HearthOfflineWake).
    private func scheduleWake() {
        let ends = records.values.filter { $0.state == "downloaded" }.compactMap { $0.end?.timeIntervalSince1970 }
        let at = HearthOfflineTimer.wake(ends: ends, now: timerNow().timeIntervalSince1970, device: Self.deviceNow)?.rounded(.up)
        if at.map({ w in wakeAt.map { abs($0 - w) > 2 } ?? true }) ?? (wakeAt != nil) {
            wakeAt = at
            HearthOfflineWake.schedule(atDevice: at)
        }
    }

    private var wakeAt: Double?

    /// Line 37's line is read: it goes when the list is closed.
    func ranOutSeen() {
        guard !ranOut.isEmpty else { return }

        HearthOfflineDebug.log("ranout seen=\(ranOut.count)")
        ranOut = []
        saveRanOut()
    }

    private func saveRanOut() {
        if let data = try? JSONEncoder().encode(ranOut) {
            try? data.write(to: Self.root.appending(path: "ranout.json"), options: .atomic)
        }
    }

    private func makeRoot() {
        var url = Self.root
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? url.setResourceValues(v)
    }

    private func load() {
        let fm = FileManager.default
        let ids = (try? fm.contentsOfDirectory(atPath: Self.root.path)) ?? []
        for id in ids where id.count == 32 {
            guard let data = try? Data(contentsOf: Self.folder(id).appending(path: "record.json")),
                  var r = try? JSONDecoder().decode(HearthOfflineRecord.self, from: data)
            else {
                try? fm.removeItem(at: Self.folder(id))
                continue
            }

            if HearthOfflineDebug.endPast, r.state == "downloaded" {
                r.end = Date().addingTimeInterval(-60)
            }
            records[id] = r
        }
        // the walk's short clock, at=: the film downloaded last ends at that second, set once
        if let at = HearthOfflineDebug.shortAt,
           var r = records.values
            .filter({ $0.state == "downloaded" })
            .max(by: { ($0.downloadedAt ?? .distantPast) < ($1.downloadedAt ?? .distantPast) }),
           r.fixedAt != at
        {
            r.end = Date(timeIntervalSince1970: at)
            r.fixedAt = at
            save(r)
            HearthOfflineDebug.log("short-clock end_in_s=\(Int(at - Date().timeIntervalSince1970))")
        }
        if let data = try? Data(contentsOf: Self.root.appending(path: "ranout.json")),
           let t = try? JSONDecoder().decode([String].self, from: data)
        {
            ranOut = t
        }
        if let data = try? Data(contentsOf: Self.root.appending(path: "pending.json")),
           let p = try? JSONDecoder().decode([HearthOfflinePending].self, from: data)
        {
            pending = p
        }
    }

    private func save(_ r: HearthOfflineRecord) {
        records[r.item] = r
        try? FileManager.default.createDirectory(at: Self.folder(r.item), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(r) {
            try? data.write(to: Self.folder(r.item).appending(path: "record.json"), options: .atomic)
        }
    }

    private func savePending() {
        if let data = try? JSONEncoder().encode(pending) {
            try? data.write(to: Self.root.appending(path: "pending.json"), options: .atomic)
        }
    }

    /// The timer (order DBB; the floor of order DAZ): every film past its end leaves the device, at every open and
    /// return, every 5 s while the app is open, before any Play and in iOS's background time; a film playing at its end
    /// plays to its end and leaves when the player closes (HearthPlay calls this again then).
    func sweep() {
        let now = timerNow().timeIntervalSince1970
        for r in records.values where r.state == "downloaded" {
            switch HearthOfflineTimer.leave(end: r.end?.timeIntervalSince1970, now: now, playing: r.item == HearthOfflinePlaying.id) {
            case .stays, .afterPlay:
                continue
            case .now:
                HearthOfflineDebug.log(
                    "ended removed=true late_s=\(Int(now - (r.end?.timeIntervalSince1970 ?? now))) mb=\((r.bytes ?? 0) / 1_000_000)"
                )
                drop(r.item, why: "ended")
            }
        }
        scheduleWake()
    }

    // MARK: reading

    func phase(_ id: String?) -> HearthOfflineRule.Phase {
        guard let id, let r = records[id] else { return .none }

        switch r.state {
        case "downloaded": return .downloaded

        case "downloading":
            let p = HearthOfflineRule.percent(done: done[id] ?? 0, total: r.bytes ?? 0, shown: r.shown, complete: false)
            let paused = stopped.contains(id) || HearthOfflineRule.isPaused(
                lastByte: lastByte[id], started: r.askedAt, now: Date(), stopped: false
            ) && lastByte[id] != nil
            return paused ? .paused(p) : .downloading(p)

        default: return .gettingReady
        }
    }

    /// On the device and before its end.
    func playable(_ id: String?) -> Bool {
        guard let id, let r = records[id], r.state == "downloaded",
              !HearthOfflineRule.expired(end: r.end, now: timerNow()),
              FileManager.default.fileExists(atPath: Self.film(id).path)
        else { return false }

        return true
    }

    func timeLeft(_ id: String?) -> String? {
        guard let id, let r = records[id], r.state == "downloaded", let end = r.end else { return nil }

        let w = HearthOfflineTimer.wordsClock(
            end: end.timeIntervalSince1970,
            now: timerNow().timeIntervalSince1970,
            days: r.days,
            dayLength: HearthOfflineDebug.dayLength
        )
        return HearthOfflineRule.timeLeft(end: Date(timeIntervalSince1970: w.end), now: Date(timeIntervalSince1970: w.now))
    }

    /// Line 38: "Renew" on the page and the row, while the house answers and the film is on its shelf.
    func renewShown(_ id: String?) -> Bool {
        guard let id, let r = records[id] else { return false }

        return HearthOfflineTimer.renewShown(reachable: !HearthReach.shared.unreachable, onDevice: playable(id), gone: r.gone ?? false)
    }

    func gone(_ id: String?) -> Bool {
        guard let id, playable(id) else { return false }

        return records[id]?.gone ?? false
    }

    /// The films the second line and the list count: on the device and allowed by the pill (line 40).
    func shown(pill: String?) -> [HearthOfflineRecord] {
        records.values
            .filter {
                $0.state == "downloaded" && playable($0.item)
                    && HearthOfflineList.listed(kept: $0.mode, houseLevel: $0.houseLevel, pill: pill) // order DBD
            }
            .sorted { $0.title < $1.title }
    }

    /// Order DBD: a film on the device the pill does not allow now (line 41): not in the list, no Play from the device,
    /// no kept page. It stays on the device until its time is up.
    func hiddenOnDevice(_ id: String?) -> Bool {
        guard let id, let r = records[id], r.state == "downloaded" else { return false }

        return !HearthOfflineList.listed(kept: r.mode, houseLevel: r.houseLevel, pill: HearthReach.shared.mode)
    }

    /// Order DBD: the film's size as its file on the device reads it (line 41: the sizes are the files' own).
    nonisolated static func fileBytes(_ id: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: film(id).path)[.size] as? NSNumber)?.int64Value
    }

    func keptItem(_ id: String?) -> BaseItemDto? {
        guard let id, records[id] != nil,
              let data = try? Data(contentsOf: Self.folder(id).appending(path: "item.json"))
        else { return nil }

        return try? JSONDecoder().decode(BaseItemDto.self, from: data)
    }

    func poster(_ id: String) -> UIImage? {
        UIImage(contentsOfFile: Self.folder(id).appending(path: "poster.jpg").path)
    }

    /// The house's answer for the film as the device last had it (the track route's keys).
    func keptFilter(_ id: String) -> [String: Any]? {
        guard records[id] != nil, let data = try? Data(contentsOf: Self.folder(id).appending(path: "filter.json")) else { return nil }

        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// A fresh answer of the track route for a film on the device replaces the kept one.
    func keepFilter(_ id: String, _ data: Data) {
        guard records[id] != nil else { return }

        try? data.write(to: Self.folder(id).appending(path: "filter.json"), options: .atomic)
    }

    /// Order DKB (step 172): when the film's kept filter last came from the house (the file's own date).
    func cleanedAt(_ id: String?) -> Date? {
        guard let id, records[id] != nil else { return nil }

        let path = Self.folder(id).appending(path: "filter.json").path
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    /// Order DKB: the second the person's rows or words last moved on this device, kept across opens.
    nonisolated static let rowsMovedKey = "hw.offline.rowsMovedAt"

    /// Order DKB: the line on the film's page and its row when the copy on the device is older than the rows.
    func cleanedLine(_ id: String?) -> String? {
        let moved = UserDefaults.standard.double(forKey: Self.rowsMovedKey)
        guard let at = cleanedAt(id), HearthOfflineRule.olderThanRows(cleaned: at.timeIntervalSince1970, moved: moved)
        else { return nil }

        return HearthOfflineWords.cleanedOn(at)
    }

    /// Order DKB: a row or a word moved (the house's answer came): every film on the device is cleaned again first.
    func rowsMoved() async {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.rowsMovedKey)
        await refreshFilters(why: "move")
    }

    /// Order DKB (step 172): each film on the device asks the house for its filter again, as its page would, so the
    /// copy carries the rows as they are now; no page of any film is opened. After a move, and with each shelf ask.
    func refreshFilters(why: String) async {
        let ids = records.keys.filter { records[$0]?.state == "downloaded" }.sorted()
        guard !ids.isEmpty, !HearthReach.shared.unreachable else { return }

        if HearthOfflineDebug.staleFilter, why == "move" {
            HearthOfflineDebug.log("filters refresh skipped why=move films=\(ids.count)")
            return
        }
        let t0 = Date()
        let bg = UIApplication.shared.beginBackgroundTask(withName: "hw.offline.filters")
        var fresh = 0
        for id in ids {
            let before = cleanedAt(id)
            _ = await HearthFilter.shared.ask(id)
            if let after = cleanedAt(id), after != before {
                fresh += 1
            }
        }
        UIApplication.shared.endBackgroundTask(bg)
        HearthOfflineDebug
            .log("filters refresh why=\(why) films=\(ids.count) fresh=\(fresh) ms=\(Int(Date().timeIntervalSince(t0) * 1000))")
    }

    // MARK: asking (lines 35 and 39)

    nonisolated static func freeBytes() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    /// Line 39 at the button: nil when there is room, else the sentence.
    func roomLine(need: Int64) -> String? {
        let free = HearthOfflineDebug.full ? HearthOfflineRule.fullDeviceFree(need: need) : Self.freeBytes()
        guard !HearthOfflineRule.fits(need: need, free: free) else { return nil }

        return HearthOfflineWords.noRoom(need: HearthOfflineRule.gb(need), free: HearthOfflineRule.gb(free))
    }

    /// The button "Download" of the three lengths: the room, then the house, then the maker.
    func download(_ item: BaseItemDto, days: Int) {
        guard let id = item.id else { return }

        couldNot.remove(id)
        noRoom[id] = nil
        let need = HearthOfflineRule.estimateBytes(runTimeTicks: item.runTimeTicks)
        if let line = roomLine(need: need) {
            noRoom[id] = line
            HearthOfflineDebug.log("no-room need_mb=\(need / 1_000_000)")
            return
        }
        makeRoot()
        let r = HearthOfflineRecord(
            item: id, title: item.displayTitle, days: HearthOfflineRule.days(days), askedAt: Date(),
            mode: HearthReach.shared.freshMode ?? HearthReach.shared.mode, state: "asking"
        )
        save(r)
        if let data = try? JSONEncoder().encode(item) {
            try? data.write(to: Self.folder(id).appending(path: "item.json"), options: .atomic)
        }
        HearthOfflineDebug.log("ask days=\(r.days)")
        Task {
            await keepPoster(item)
            await askHouse(id)
        }
    }

    private func keepPoster(_ item: BaseItemDto) async {
        guard let id = item.id else { return }

        for source in item.imageSources(for: .portrait, size: .medium) {
            guard let url = source.url,
                  let (data, resp) = try? await URLSession.shared.data(for: HearthPictureAuth.signed(URLRequest(url: url))), // order IBK
                  (resp as? HTTPURLResponse)?.statusCode == 200, let img = UIImage(data: data)
            else { continue }

            let small = img.preparingThumbnail(of: CGSize(width: 320, height: 320 * img.size.height / max(img.size.width, 1))) ?? img
            try? small.jpegData(compressionQuality: 0.8)?.write(to: Self.folder(id).appending(path: "poster.jpg"), options: .atomic)
            return
        }
    }

    private func askHouse(_ id: String) async {
        guard var r = records[id], let m = HearthHousehold.shared.current() else { return }

        let body = try? JSONSerialization.data(withJSONObject: ["item": id, "days": r.days])
        let (status, data) = await HearthFilter.call("POST", "media/offline/ask", query: nil, token: m.token, body: body)
        HearthOfflineDebug.log("house-ask status=\(status)")
        guard records[id] != nil else { return }

        // stopped meanwhile
        guard status == 200, let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let a = HearthOfflineRule.ask(o)
        else {
            if status == 0 {
                return // the house did not answer: asked again by the ticker
            }
            fail(id)
            return
        }

        if let f = o["filter"], let fd = try? JSONSerialization.data(withJSONObject: f) {
            try? fd.write(to: Self.folder(id).appending(path: "filter.json"), options: .atomic)
        }
        r.pass = a.pass
        r.houseEnd = a.end
        r.houseNow = a.now
        raiseClock(house: a.now) // order DBB: the house's own time raises the timer's floor
        r.state = "making"
        save(r)
        await askDoor(id, make: true)
    }

    // MARK: the door (order DAV)

    private func session() -> (base: URL, auth: String)? {
        guard let s = Container.shared.userSessionManager().currentSession, let token = s.client.accessToken else { return nil }

        return (HearthDebug.mediaURL(s.client.configuration.url), "MediaBrowser Token=\"\(token)\"")
    }

    nonisolated static func doorURL(base: URL, _ kind: String, _ id: String, pass: String) -> URL? {
        var c = URLComponents(url: base.appending(path: "hearth-offline/\(kind)/\(id)"), resolvingAgainstBaseURL: false)
        c?.percentEncodedQuery = pass
        return c?.url
    }

    private func askDoor(_ id: String, make: Bool) async {
        guard let r = records[id], let pass = r.pass, let s = session(),
              let url = Self.doorURL(base: s.base, "ask", id, pass: pass)
        else { return }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.httpMethod = make ? "POST" : "GET"
        req.setValue(s.auth, forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return }

        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let door = HearthOfflineRule.door(status: status, o)
        HearthOfflineDebug.log("door \(make ? "make" : "state") status=\(status) state=\((o?["state"] as? String) ?? "-")")
        guard var now = records[id], now.state == "making" else { return }

        switch door {
        case .making: return

        case .none:
            if !make {
                await askDoor(id, make: true)
            }

        case .failed: fail(id)

        case let .ready(bytes):
            if let slow = HearthOfflineDebug.slow, Date().timeIntervalSince(now.askedAt) < slow {
                return
            }
            if let line = roomLine(need: bytes) {
                noRoom[id] = line
                drop(id, why: "off")
                return
            }
            now.bytes = bytes
            now.state = "downloading"
            save(now)
            lastByte[id] = Date()
            HearthOfflineDebug.log("ready mb=\(bytes / 1_000_000) pieces=\(HearthOfflineRule.pieces(bytes).count)")
            queuePieces(id)
        }
    }

    private func fail(_ id: String) {
        HearthOfflineDebug.log("could-not")
        drop(id, why: "off", tell: records[id]?.pass != nil)
        couldNot.insert(id)
    }

    // MARK: the pieces

    private func have(_ id: String) -> Set<Int> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder(id).appending(path: "pieces").path)) ?? []
        return Set(names.compactMap(Int.init))
    }

    private func queuePieces(_ id: String) {
        guard let r = records[id], r.state == "downloading", let bytes = r.bytes, let pass = r.pass, let s = session(),
              let url = Self.doorURL(base: s.base, "copy", id, pass: pass)
        else { return }

        try? FileManager.default.createDirectory(at: Self.folder(id).appending(path: "pieces"), withIntermediateDirectories: true)
        let ranges = HearthOfflineRule.pieces(bytes)
        let got = have(id)
        if got.count == ranges.count {
            assemble(id)
            return
        }
        HearthOfflineLoader.shared.running { running in
            Task { @MainActor in
                let mine = running[id] ?? []
                var n = 0
                for (i, range) in ranges.enumerated() where !got.contains(i) && !mine.contains(i) {
                    // the walk's slow copy (Debug -hwOfflineSlow): one piece at a time, 6 s after the last, so each
                    // state can be read; the timing of a real download is the system's
                    if HearthOfflineDebug.slow != nil {
                        guard mine.isEmpty, Date().timeIntervalSince(self.lastPiece[id] ?? .distantPast) >= 6 else { break }
                    }
                    HearthOfflineLoader.shared.fetch(url: url, auth: s.auth, id: id, piece: i, range: range)
                    n += 1
                    if HearthOfflineDebug.slow != nil {
                        break
                    }
                }
                self.recount(id)
                if n > 0 {
                    HearthOfflineDebug.log("queued pieces=\(n) have=\(got.count) of=\(ranges.count)")
                }
            }
        }
    }

    private func recount(_ id: String) {
        guard let r = records[id], let bytes = r.bytes else { return }

        let ranges = HearthOfflineRule.pieces(bytes)
        let whole = have(id).reduce(Int64(0)) { $0 + (($1 < ranges.count) ? Int64(ranges[$1].count) : 0) }
        let partial = (inFlight[id] ?? [:]).values.reduce(0, +)
        done[id] = whole + partial
        let p = HearthOfflineRule.percent(done: whole + partial, total: bytes, shown: r.shown, complete: false)
        if p != r.shown {
            var w = r
            w.shown = p
            save(w)
        }
    }

    /// From the loader: bytes of a piece in flight.
    func progress(_ id: String, piece: Int, bytes: Int64) {
        guard records[id]?.state == "downloading" else { return }

        inFlight[id, default: [:]][piece] = bytes
        lastByte[id] = Date()
        if stopped.contains(id) {
            stopped.remove(id)
            HearthOfflineDebug.log("going-on percent=\(records[id]?.shown ?? 0)")
        }
        recount(id)
    }

    /// From the loader: a piece finished (its file in place) or failed.
    func pieceEnded(_ id: String, piece: Int, ok: Bool) {
        inFlight[id]?[piece] = nil
        guard let r = records[id], r.state == "downloading" else {
            try? FileManager.default.removeItem(at: Self.piece(id, piece))
            return
        }

        if !ok {
            if !stopped.contains(id) {
                stopped.insert(id)
                HearthOfflineDebug.log("paused percent=\(r.shown)")
            }
            recount(id)
            return
        }
        lastByte[id] = Date()
        lastPiece[id] = Date()
        recount(id)
        if let bytes = r.bytes, have(id).count == HearthOfflineRule.pieces(bytes).count {
            assemble(id)
        }
    }

    private func assemble(_ id: String) {
        guard var r = records[id], r.state == "downloading", let bytes = r.bytes else { return }

        let fm = FileManager.default
        let out = Self.film(id)
        let part = out.appendingPathExtension("part")
        try? fm.removeItem(at: part)
        fm.createFile(atPath: part.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: part) else { return }

        for i in 0 ..< HearthOfflineRule.pieces(bytes).count {
            guard let d = try? Data(contentsOf: Self.piece(id, i), options: .mappedIfSafe) else {
                try? h.close()
                try? fm.removeItem(at: part)
                return
            }

            h.write(d)
        }
        try? h.close()
        let size = (try? fm.attributesOfItem(atPath: part.path)[.size] as? Int64) ?? 0
        guard size == bytes else {
            try? fm.removeItem(at: part)
            try? fm.removeItem(at: Self.folder(id).appending(path: "pieces"))
            HearthOfflineDebug.log("assemble size-wrong")
            queuePieces(id)
            return
        }

        try? fm.removeItem(at: out)
        try? fm.moveItem(at: part, to: out)
        try? fm.removeItem(at: Self.folder(id).appending(path: "pieces"))
        let now = Date()
        r.state = "downloaded"
        r.downloadedAt = now
        r.end = endFromNow(days: r.days) // order DBB: on the timer's clock (a minute a day on the walk's short clock)
        r.shown = 100
        save(r)
        done[id] = bytes
        stopped.remove(id)
        HearthOfflineDebug.log(
            "downloaded mb=\(bytes / 1_000_000) days=\(r.days) end_in_s=\(Int((r.end?.timeIntervalSince1970 ?? 0) - timerNow().timeIntervalSince1970))"
        )
        scheduleWake()
        Task { await countAway(id) }
    }

    // MARK: the house told (the month's away figure, the place, a release)

    /// The megabytes that came down, in the month's away figure (POST /media/away, the play's own count; line 35).
    private func countAway(_ id: String) async {
        guard var r = records[id], !r.counted, let bytes = r.bytes, let m = HearthHousehold.shared.current() else { return }

        let mb = (Double(bytes) / 100_000).rounded() / 10
        let body = try? JSONSerialization.data(withJSONObject: ["item_id": id, "minutes": 0, "megabytes": mb], options: [.sortedKeys])
        let (status, _) = await HearthFilter.call("POST", "media/away", query: nil, token: m.token, body: body)
        HearthOfflineDebug.log("away-post status=\(status) mb=\(mb)")
        guard status == 200 || status == 204 else { return }

        r = records[id] ?? r
        r.counted = true
        save(r)
    }

    /// The place kept on the device (the player's own last second), told to the house when it answers.
    func keepPlace(_ id: String, seconds: Double) {
        guard var r = records[id], seconds > 0 else { return }

        r.place = seconds
        r.placeTold = false
        save(r)
        HearthOfflineDebug.log("place kept at=\(Int(seconds))")
        if !HearthReach.shared.unreachable {
            Task { await tellPlace(id) }
        }
    }

    private func tellPlace(_ id: String) async {
        guard var r = records[id], !r.placeTold, let place = r.place,
              let s = Container.shared.userSessionManager().currentSession
        else { return }

        let ticks = Int(place * 10_000_000)
        // order DKB (step 173): a place told from the device is a film stopped part way: not played, so Continue
        // watching holds it even when an earlier streamed play of a film under the house's 5 minutes marked it played
        let body = UpdateUserItemDataDto(isPlayed: false, lastPlayedDate: Date(), playbackPositionTicks: ticks)
        let ok = await (try? s.client.send(Paths.updateItemUserData(itemID: id, userID: s.user.id, body))) != nil
        HearthOfflineDebug.log("place told ok=\(ok) at=\(Int(place))")
        guard ok else { return }

        r = records[id] ?? r
        r.placeTold = true
        save(r)
        placeTold.send()
    }

    private func release(_ p: HearthOfflinePending) async -> Bool {
        guard let m = HearthHousehold.shared.current() else { return false }

        let body = try? JSONSerialization.data(withJSONObject: ["item": p.item, "megabytes": p.megabytes, "why": p.why])
        let (status, _) = await HearthFilter.call("POST", "media/offline/release", query: nil, token: m.token, body: body)
        HearthOfflineDebug.log("release why=\(p.why) status=\(status)")
        return status != 0
    }

    /// The house answered (the gate, every answer): what it has not been told yet, and a stopped download goes on.
    func houseAnswered() {
        if !started {
            start() // the house's first answer can come before the gate opens the shelf: the films read first
        }

        Task {
            for id in records.keys {
                if records[id]?.placeTold == false {
                    await tellPlace(id)
                }
                if records[id]?.state == "downloaded", records[id]?.counted == false {
                    await countAway(id)
                }
            }
            var left: [HearthOfflinePending] = []
            for p in pending where await !release(p) {
                left.append(p)
            }
            pending = left
            savePending()
            await askShelf(force: false)
        }
    }

    // MARK: the house's time and shelf, renew (order DBB)

    /// At most once a minute while the house answers (and at once when the list opens): the house's own time from
    /// GET /media/offline, and each film on the device asked of the house as the person (gone from the shelf or not).
    func askShelf(force: Bool) async {
        guard !HearthReach.shared.unreachable, force || Date().timeIntervalSince(shelfAsked ?? .distantPast) >= 60,
              let m = HearthHousehold.shared.current()
        else { return }

        shelfAsked = Date()
        let (status, data) = await HearthFilter.call("GET", "media/offline", query: nil, token: m.token, body: nil)
        let o = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if status == 200, let t = HearthOfflineTimer.houseTime(o) {
            raiseClock(house: t)
        }
        guard let s = Container.shared.userSessionManager().currentSession else { return }

        for id in records.keys where records[id]?.state == "downloaded" {
            var code = 0
            do {
                _ = try await s.client.send(Paths.getItem(itemID: id, userID: s.user.id))
                code = 200
            } catch let APIError.unacceptableStatusCode(c) {
                code = c
            } catch {
                code = 0
            }
            guard var r = records[id] else { continue }

            let shows = HearthOfflineRule.shows(downloadedUnder: r.mode, pill: HearthReach.shared.mode)
            let g = HearthOfflineTimer.gone(status: code, shows: shows, was: r.gone ?? false)
            let level = HearthOfflineList.houseLevel(was: r.houseLevel, kept: r.mode, status: code, pill: HearthReach.shared.mode)
            HearthOfflineDebug.log("shelf status=\(code) gone=\(g) level=\(level ?? "-")")
            if g != (r.gone ?? false) || level != r.houseLevel {
                r.gone = g
                r.houseLevel = level // order DBD
                save(r)
            }
        }
        await refreshFilters(why: "shelf") // order DKB: rows moved on another phone reach the copy too
        sweep()
    }

    /// "Renew", one tap, nothing asked: the house judges the film again (POST /media/offline/renew, order DAX), the end
    /// moves the same length from now, and the kept filter is replaced by the fresh one. Out of reach nothing changes.
    func renew(_ id: String) {
        guard let r = records[id], r.state == "downloaded", playable(id), !renewing.contains(id),
              !HearthReach.shared.unreachable, let m = HearthHousehold.shared.current()
        else { return }

        renewing.insert(id)
        HearthOfflineDebug.log("renew ask days=\(r.days)")
        Task {
            defer { renewing.remove(id) }
            let body = try? JSONSerialization.data(withJSONObject: ["item": id])
            let (status, data) = await HearthFilter.call("POST", "media/offline/renew", query: nil, token: m.token, body: body)
            let o = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            guard var now = records[id] else { return }
            guard status == 200, let o, let a = HearthOfflineTimer.renewAnswer(o) else {
                HearthOfflineDebug.log("renew status=\(status) changed=false")
                let shows = HearthOfflineRule.shows(downloadedUnder: now.mode, pill: HearthReach.shared.mode)
                let g = HearthOfflineTimer.gone(status: status, shows: shows, was: now.gone ?? false)
                if g != (now.gone ?? false) {
                    now.gone = g
                    save(now)
                }
                return
            }

            raiseClock(house: a.now)
            now.end = endFromNow(days: now.days)
            now.pass = a.pass
            now.houseEnd = a.end
            now.houseNow = a.now
            now.renews = (now.renews ?? 0) + 1
            now.gone = false
            save(now)
            var fresh = false
            if let f = o["filter"], !(f is NSNull), let fd = try? JSONSerialization.data(withJSONObject: f) {
                keepFilter(id, fd)
                fresh = true
            }
            HearthOfflineDebug.log(
                "renew status=200 days=\(now.days) end_in_s=\(Int((now.end?.timeIntervalSince1970 ?? 0) - timerNow().timeIntervalSince1970)) filter=\(fresh)"
            )
            show(HearthOfflineTimerWords.renewed(now.days))
            scheduleWake()
        }
    }

    // MARK: the ticker (while the app is open)

    private func tick() async {
        raiseClock() // order DBB: the latest time seen, while the app runs
        sweep() // order DBB: a film past its end leaves within one tick, with the app open
        for (id, r) in records {
            switch r.state {
            case "asking":
                await askHouse(id)

            case "making":
                await askDoor(id, make: false)

            case "downloading":
                if stopped.contains(id) || HearthOfflineRule.isPaused(
                    lastByte: lastByte[id],
                    started: r.askedAt,
                    now: Date(),
                    stopped: false
                ) {
                    if !stopped.contains(id), lastByte[id] != nil {
                        stopped.insert(id)
                        HearthOfflineDebug.log("paused percent=\(r.shown)")
                    }
                    queuePieces(id)
                } else if HearthOfflineDebug.slow != nil {
                    queuePieces(id)
                }

            default:
                break
            }
        }
        objectWillChange.send() // the time left and the paused read move with the clock
    }

    // MARK: stop, remove (lines 34 and 42)

    /// "Stop the download": nothing of the film is kept; the house is told what came down.
    func stop(_ id: String) {
        HearthOfflineDebug.log("stop")
        drop(id, why: "off")
    }

    /// "Remove download": off the device, its room back, three seconds of line 42.
    func remove(_ id: String) {
        let bytes = Self.fileBytes(id) ?? records[id]?.bytes ?? 0 // order DBD: the file's own size
        drop(id, why: "off")
        HearthOfflineDebug.log("removed bytes=\(bytes) on_device=\(FileManager.default.fileExists(atPath: Self.folder(id).path))")
        show(HearthOfflineList.removed(bytes))
    }

    private func show(_ s: String) {
        toast = s
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toast == s {
                toast = nil
            }
        }
    }

    /// Off the device, whatever its state; the house's record closed (now, or when it next answers).
    private func drop(_ id: String, why: String, tell: Bool = true) {
        let r = records[id]
        let came = done[id] ?? 0
        if why == "ended", let r, r.state == "downloaded" {
            ranOut = HearthOfflineTimer.ranOut(ranOut, adding: r.title) // order DBB: line 37's line, once
            saveRanOut()
        }
        HearthOfflineLoader.shared.cancel(id)
        try? FileManager.default.removeItem(at: Self.folder(id))
        records[id] = nil
        done[id] = nil
        inFlight[id] = nil
        lastByte[id] = nil
        stopped.remove(id)
        guard tell, let r, r.pass != nil else { return }

        // what came down and was not counted yet is counted once, by the release
        let mb = r.counted ? 0 : (Double((r.state == "downloaded" ? r.bytes : nil) ?? came) / 100_000).rounded() / 10
        let p = HearthOfflinePending(item: id, why: why, megabytes: mb)
        Task {
            if await !release(p) {
                pending.append(p)
                savePending()
            }
        }
    }

    // MARK: play from the device (line 40)

    /// Play on the page plays the device's copy: with nothing connected, or away from home with the house answering.
    func playsFromDevice(_ id: String?) -> Bool {
        HearthOfflineRule.playsFromDevice(
            onDevice: playable(id) && !hiddenOnDevice(id), unreachable: HearthReach.shared.unreachable, home: HearthHome.shared.home
        )
    }

    /// A page with no intent of its own (the house out of reach): the film's kept page as the intent.
    func intent(_ id: String?) -> PlaybackIntent? {
        guard playable(id), let item = keptItem(id) else { return nil }

        return PlaybackIntent(item: item)
    }

    /// The resolver's hook: the device's copy as a player item, or nil to let upstream ask the house. A film past its
    /// end never starts: it is removed and the play refused.
    func playerItem(
        _ intent: PlaybackIntent,
        profile: PlaybackProfile,
        userSession: UserSession
    ) throws -> MediaPlayerItem? {
        guard let id = intent.item.id, records[id]?.state == "downloaded" else { return nil }

        if HearthOfflineRule.expired(end: records[id]?.end, now: timerNow()) {
            drop(id, why: "ended")
            HearthOfflineDebug.log("play refused ended=true")
            throw ErrorMessage(HearthOfflineWords.download)
        }
        guard playsFromDevice(id), var item = keptItem(id), let source = item.mediaSources?.first else { return nil }

        let copy = Self.copySource(source)
        // a film watched to its end starts again from the beginning (upstream PR #2012's buildDownloaded: 90 per cent)
        let runtime = Double(item.runTimeTicks ?? 0) / 10_000_000
        if let place = records[id]?.place, place > 0, runtime <= 0 || place / runtime < 0.9 {
            var data = item.userData ?? UserItemDataDto(key: id)
            data.playbackPositionTicks = Int(place * 10_000_000)
            item.userData = data
        }
        var configuration = intent.configuration
        if let place = records[id]?.place, runtime > 0, place / runtime >= 0.9 {
            configuration.startSeconds = .zero
        }
        configuration.prepare(for: item, source: copy, profile: profile)
        configuration.finish(source: copy, initialSource: copy)
        let deviceProfile = profile.deviceProfile(configuration: configuration, maxBitrate: 120_000_000, mediaSource: copy)
        HearthOfflinePlaying.id = id
        HearthOfflineDebug.log("play from-device=true streams=\(copy.mediaStreams?.count ?? 0)")
        return MediaPlayerItem(
            baseItem: item,
            mediaSource: copy,
            playSessionID: "",
            url: Self.film(id),
            configuration: configuration,
            deviceProfile: deviceProfile,
            chapters: [],
            temporaryFiles: PlaybackTemporaryFiles(accessToken: userSession.client.accessToken),
            previewImageProvider: nil,
            thumbnailProvider: { [poster = poster(id)] in poster }
        )
    }

    /// The copy as the maker writes it (order DAT): the first picture, the default sound, every caption track inside
    /// the film, in that order, one container.
    nonisolated static func copySource(_ source: MediaSourceInfo) -> MediaSourceInfo {
        var s = source
        let streams = source.mediaStreams ?? []
        let video = streams.first { $0.type == .video }
        let audios = streams.filter { $0.type == .audio && $0.isExternal != true }
        let audio = audios.first { $0.index == source.defaultAudioStreamIndex } ?? audios.first { $0.isDefault == true } ?? audios.first
        let subs = streams.filter { $0.type == .subtitle && $0.isExternal != true }
        var out: [MediaStream] = []
        var subtitleIndex: Int?
        for st in [video, audio].compactMap(\.self) + subs {
            var c = st
            if st.type == .subtitle, st.index == source.defaultSubtitleStreamIndex {
                subtitleIndex = out.count
            }
            c.index = out.count
            c.isExternal = false
            if st.type == .subtitle {
                c.deliveryMethod = .embed
                c.deliveryURL = nil
            }
            out.append(c)
        }
        s.mediaStreams = out
        s.container = "mkv"
        s.transcodingURL = nil
        s.isSupportsDirectPlay = true
        s.defaultAudioStreamIndex = video == nil ? 0 : 1
        s.defaultSubtitleStreamIndex = subtitleIndex ?? -1
        return s
    }
}

/// The film playing from the device (a film playing when its time runs out plays to its end).
@MainActor
enum HearthOfflinePlaying {
    static var id: String?
}

// MARK: - iOS's background time at a film's end (order DBB)

/// A refresh task asked for at the next film's end, so a film leaves the device by itself with the app closed when iOS
/// gives the time; otherwise at the next open. Registered at launch (SwiftfinApp.init); its id is in Info.plist.
enum HearthOfflineWake {
    nonisolated static let identifier = HearthConfig.bundleID + ".offline.end"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            task.expirationHandler = {
                task.setTaskCompleted(success: false)
            }
            MainActor.assumeIsolated {
                HearthOffline.shared.backgroundSweep()
            }
            task.setTaskCompleted(success: true)
        }
    }

    /// At that second of the device's clock, or nothing to ask for.
    static func schedule(atDevice: Double?) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard let atDevice else { return }

        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSince1970: atDevice + HearthOfflineDebug.clockBack)
        do {
            try BGTaskScheduler.shared.submit(request)
            HearthOfflineDebug.log("wake asked in_s=\(Int(atDevice - HearthOffline.deviceNow))")
        } catch {
            HearthOfflineDebug.log("wake refused")
        }
    }
}

// MARK: - The loader: one background URLSession, a download task a piece

final class HearthOfflineLoader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

    static let shared = HearthOfflineLoader()
    nonisolated static let identifier = HearthConfig.bundleID + ".offline"

    private let lock = NSLock()
    private var _session: URLSession?

    private var session: URLSession {
        lock.lock()
        defer { lock.unlock() }
        if let s = _session {
            return s
        }
        let c = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        c.isDiscretionary = false
        c.sessionSendsLaunchEvents = true
        c.timeoutIntervalForRequest = 30
        c.httpMaximumConnectionsPerHost = 2
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        let s = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        _session = s
        return s
    }

    /// At the open: the session made again under its name, so a piece finished while the app was closed is delivered.
    func attach() {
        _ = session
    }

    /// The pieces in flight, per film.
    func running(_ done: @escaping @Sendable ([String: Set<Int>]) -> Void) {
        session.getAllTasks { tasks in
            var out: [String: Set<Int>] = [:]
            for t in tasks where t.state == .running || t.state == .suspended {
                if let (id, i) = Self.parse(t.taskDescription) {
                    out[id, default: []].insert(i)
                }
            }
            done(out)
        }
    }

    func fetch(url: URL, auth: String, id: String, piece: Int, range: ClosedRange<Int64>) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        let t = session.downloadTask(with: req)
        t.taskDescription = "\(id)|\(piece)|\(range.count)"
        t.resume()
    }

    func cancel(_ id: String) {
        session.getAllTasks { tasks in
            for t in tasks where Self.parse(t.taskDescription)?.0 == id {
                t.cancel()
            }
        }
    }

    nonisolated static func parse(_ d: String?) -> (String, Int)? {
        let p = (d ?? "").split(separator: "|")
        guard p.count >= 2, let i = Int(p[1]) else { return nil }

        return (String(p[0]), i)
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let (id, i) = Self.parse(downloadTask.taskDescription) else { return }

        Task { @MainActor in
            HearthOffline.shared.progress(id, piece: i, bytes: totalBytesWritten)
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let (id, i) = Self.parse(downloadTask.taskDescription) else { return }

        let want = Int64(downloadTask.taskDescription?.split(separator: "|").last.flatMap { Int64($0) } ?? -1)
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let size = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? -1
        // the file must be moved before this returns (the system removes it after)
        guard status == 206 || status == 200, size == want, FileManager.default.fileExists(atPath: HearthOffline.folder(id).path)
        else { return }

        let to = HearthOffline.piece(id, i)
        try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: to)
        try? FileManager.default.moveItem(at: location, to: to)
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let (id, i) = Self.parse(task.taskDescription) else { return }

        let ok = error == nil && FileManager.default.fileExists(atPath: HearthOffline.piece(id, i).path)
        let cancelled = (error as NSError?)?.code == NSURLErrorCancelled
        Task { @MainActor in
            if cancelled {
                return
            }
            HearthOffline.shared.pieceEnded(id, piece: i, ok: ok)
        }
    }
}
