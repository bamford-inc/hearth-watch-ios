//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import MetricKit
import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// AppHealth (order GE, Alfred/ios/APP-RULES.md rule a; HR-50 and OD-23, the owner 2026-10-02 "do this for both apps and all
// future apps"): how long each screen takes to appear, and every crash, reported to Alfred once a day. The SAME FILE ships
// in every app the stack builds (HomeHub/App/AppHealth.swift, AlfredCompanion/AlfredCompanion/App/AppHealth.swift); change
// one, copy it to the other. Each app hands `start` its own sender (the house service, the office server).
//
// Timing. `.screenTiming("name")` on a screen's outermost view. On appear, two main-queue turns later (after the frame
// that shows it is committed), it records the milliseconds since the last finger lifted, if that was under 5 s ago and
// after the previous screen appeared; a screen that comes up on its own (no tap) is not timed. The first screen of a
// launch is timed from the moment the process started (the kernel's start time) as "launch-to-<name>", so Today on a
// cold start is "launch-to-today". The last 500 samples stay on the phone (Application Support/AppHealth/ring.json).
// Order HD (2026-10-04): a process iOS started in the background (a silent push, a background task, a region event)
// is timed from the moment it came to the front, a prewarmed one from when the app's own code began, so the launch
// number is the wait he sees, not the hours the process sat in the background (9.2 s and 5.4 s samples on 10-02/03 were
// that). A screen opened from a notification calls `untimed()` first, so it is not timed against an older in-app tap.
//
// Crashes. A signal handler (SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE) and the uncaught-exception handler
// write the signal, build, screen and the top frames to a file opened at launch, then hand the crash on to iOS as
// before (the TestFlight report still happens). MetricKit's crash diagnostics (watchdog kills and the like, a day late)
// are added when iOS delivers them. The next launch reads the file and sends it at once.
//
// Sending. Once a day (the first launch or foreground of a new day) the finished days' per-screen counts and p50/p90,
// and any crash not yet sent, go in one POST. No personal content: screen names, numbers, the build, the iOS version,
// the model and the device's own name. Never a push; Alfred reads the store each morning (tools/app_health.py).
// [via Engineer 2026-10-02, order GE]
//
// Extras (order HU, Hearth and Home build 42): an app may add its own once-a-day block to the same POST through `extras`
// (the wall hub's presence day). `collect(today)` answers the block for finished days not yet sent, or nil; a report goes
// when there is timing, a crash or any extra; `sent(today)` runs once the server took it. No app sets one unless it says so,
// so the other apps send exactly what they sent before. [via Engineer 2026-10-04, order HU]
//
// Behaviour (order AZU 2026-11-03, App Watch step 8): each finished day may also carry `flows` (screen-to-screen moves,
// counted, at most 200 pairs a day, the oldest-first-seen dropped) and `stuck` (at most 100 rows a day, oldest dropped:
// reopen, bounce, fail, abandon, help, search-empty), kept in behaviour.json beside ring.json and sent with the screens'
// finished-day rule. The app calls `failed`, `begin`/`finish`, `helpOpened` and `searchEmpty`; reopen, bounce, help on a
// guide or help screen and abandon at the background come from `screen` and the background notification. Names are
// lower-cased to [a-z0-9>_.-], 48 at most; a detail is the sender's own words, 80 at most, never typed content, search
// text, photos or places. A second onAppear of the screen already on top (a SwiftUI repeat) is not a move or an open.
// [via Engineer 2026-11-03, order AZU]

enum AppHealth {
    struct Sample: Codable { let s: String
        let ms: Int
        let at: Double
    }

    struct Crash: Codable { var at: Double
        var signal: String
        var reason: String
        var frames: [String]
        var build: String
        var screen: String
        var source: String
    }

    private struct Outbox: Codable { var crashes: [Crash] = []
        var sentThrough: String = ""
        var lastTry: Double = 0
    }

    typealias Sender = @MainActor (Data) async -> Bool

    @MainActor
    private static var app = ""
    @MainActor
    private static var home = "today"
    @MainActor
    private static var sender: Sender?
    @MainActor
    private static var ring: [Sample] = []
    @MainActor
    private static var outbox = Outbox()
    @MainActor
    private static var firstPainted = false
    @MainActor
    private static var lastScreenAt: CFTimeInterval = 0
    @MainActor
    private static var started = false
    @MainActor
    private static var sending = false
    @MainActor
    private static var initAt: CFTimeInterval = 0 // order HD: when start() ran
    @MainActor
    private static var prewarmed = false
    @MainActor
    private static var launchedInBackground = false
    @MainActor
    private static var foregroundAt: CFTimeInterval = 0
    /// Order HU: an app's own block in the daily report (see the header).
    struct Extra {
        let key: String
        let collect: @MainActor (_ today: String) -> Any?
        let sent: @MainActor (_ today: String) -> Void
    }

    @MainActor
    static var extras: [Extra] = []
    nonisolated(unsafe) static var lastTouchUp: CFTimeInterval = 0

    // Order AZU: the two behaviour lists by day, and what reopen, bounce and abandon need to see.
    struct Flow: Codable { let from: String
        let to: String
        var n: Int
    }

    struct Stuck: Codable { let at: Double
        let screen: String
        let kind: String
        let detail: String
        let action: String?
    }

    private struct Behaviour: Codable { var flows: [String: [Flow]] = [:]
        var stuck: [String: [Stuck]] = [:]
    }

    static let maxFlows = 200, maxStuck = 100, keepDays = 31
    @MainActor
    private static var behaviour = Behaviour()
    @MainActor
    private static var current = "launch" // the screen on top, as a cleaned name
    @MainActor
    private static var opens: [String: [Double]] = [:]
    @MainActor
    private static var burstLast: [String: Double] = [:]
    @MainActor
    private static var begun: [String: Double] = [:]
    @MainActor
    private static var shownAt: CFTimeInterval = 0 // when the screen on top painted
    @MainActor
    private static var loadMs = 0 // its timing sample

    private static let ringMax = 500
    private static let io = DispatchQueue(label: "apphealth.io", qos: .utility)

    private static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AppHealth")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static var ringURL: URL {
        dir.appendingPathComponent("ring.json")
    }

    private static var outboxURL: URL {
        dir.appendingPathComponent("outbox.json")
    }

    private static var behaviourURL: URL {
        dir.appendingPathComponent("behaviour.json")
    }

    static var crashURL: URL {
        dir.appendingPathComponent("crash-pending.txt")
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    // MARK: start

    /// Once, as the app launches. `app` names the store's rows (hearth, desk); `home` is the screen "launch-to-" counts.
    @MainActor
    static func start(app name: String, home homeScreen: String, send: @escaping Sender) {
        guard !started else { return }

        started = true
        app = name
        home = homeScreen
        sender = send
        initAt = CACurrentMediaTime()
        prewarmed = ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"
        DispatchQueue.main.async { MainActor.assumeIsolated { // after didFinishLaunching: how iOS started us
            if UIApplication.shared.applicationState == .background {
                launchedInBackground = true
            }
        } }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if foregroundAt == 0 {
                    foregroundAt = CACurrentMediaTime()
                }
            }
        }
        if let d = try? Data(contentsOf: ringURL), let r = try? JSONDecoder().decode([Sample].self, from: d) {
            ring = r
        }
        if let d = try? Data(contentsOf: outboxURL), let o = try? JSONDecoder().decode(Outbox.self, from: d) {
            outbox = o
        }
        if let c = CrashFile.readAndClear() {
            outbox.crashes.append(c)
            saveOutbox()
        } // the last run ended in a crash
        if let d = try? Data(contentsOf: behaviourURL), let b = try? JSONDecoder().decode(Behaviour.self, from: d) {
            behaviour = b // order AZU
        }
        trimBehaviour(through: outbox.sentThrough)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { backgrounded() } // order AZU: begun flows become abandon rows
        }
        CrashFile.install(build: build)
        MXMetricManager.shared.add(HealthMetrics.shared)
        #if DEBUG
        debugSwitches()
        #endif
        Task { await sendIfDue() }
    }

    /// A screen about to open without a tap in the app (a notification, a deep link): do not time it (order HD).
    static func untimed() {
        lastTouchUp = 0
    }

    /// The app came to the front: a new day sends yesterday's.
    @MainActor
    static func foreground() {
        Task { await sendIfDue() }
    }

    // MARK: timing

    @MainActor
    static func screen(_ name: String) {
        TouchClock.install()
        CrashFile.setScreen(name)
        moved(to: name) // order AZU
        let tap = lastTouchUp
        let since = lastScreenAt
        DispatchQueue.main.async { DispatchQueue.main.async {
            let now = CACurrentMediaTime()
            if !firstPainted {
                firstPainted = true
                let ms = launchMs(now: now)
                if ms > 0 && ms < 120_000 {
                    add(Sample(s: "launch-to-" + name, ms: ms, at: Date().timeIntervalSince1970))
                    painted(name, ms: ms, at: now)
                }
            } else if tap > since && tap > 0 && now - tap < 5 {
                let ms = Int((now - tap) * 1000)
                add(Sample(s: name, ms: ms, at: Date().timeIntervalSince1970))
                painted(name, ms: ms, at: now)
            }
            lastScreenAt = now
        } }
    }

    @MainActor
    private static func add(_ s: Sample) {
        ring.append(s)
        if ring.count > ringMax {
            ring.removeFirst(ring.count - ringMax)
        }
        let snapshot = ring
        io.async {
            if let d = try? JSONEncoder().encode(snapshot) {
                try? d.write(to: ringURL, options: .atomic)
            }
        }
    }

    /// The launch wait (order HD): from the process start on a plain cold launch; from coming to the front when iOS
    /// started the process in the background (none if it painted before that); from start() when iOS prewarmed it.
    @MainActor
    static func launchMs(now: CFTimeInterval) -> Int {
        if launchedInBackground {
            return foregroundAt > 0 ? Int((now - foregroundAt) * 1000) : -1
        }
        if prewarmed {
            return Int((now - initAt) * 1000)
        }
        return sinceProcessStart()
    }

    /// Milliseconds since the kernel started this process (counts the launch itself).
    static func sinceProcessStart() -> Int {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }

        let t = info.kp_proc.p_starttime
        return Int((Date().timeIntervalSince1970 - (Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)) * 1000)
    }

    // MARK: summary and sending

    static func dayString(_ t: Double) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: t))
    }

    static func percentile(_ sorted: [Int], _ p: Double) -> Int {
        guard !sorted.isEmpty else { return 0 }

        let rank = Int((p * Double(sorted.count)).rounded(.up)) // nearest rank: p50 of [a, b] is a
        return sorted[min(sorted.count - 1, max(0, rank - 1))]
    }

    /// Per finished day after `after`: screen -> {n, p50, p90, max}; order AZU adds the day's `flows` and `stuck` when
    /// there are any, and a day with only those still goes.
    static func summary(
        _ samples: [Sample],
        after: String,
        today: String,
        flows: [String: [Flow]] = [:],
        stuck: [String: [Stuck]] = [:]
    ) -> [[String: Any]] {
        var byDay: [String: [String: [Int]]] = [:]
        for s in samples {
            let d = dayString(s.at)
            guard d > after && d < today else { continue }

            byDay[d, default: [:]][s.s, default: []].append(s.ms)
        }
        for d in Set(flows.keys).union(stuck.keys) where d > after && d < today
            && (!(flows[d] ?? []).isEmpty || !(stuck[d] ?? []).isEmpty) && byDay[d] == nil
        {
            byDay[d] = [:]
        }
        return byDay.keys.sorted().map { d in
            var screens: [String: Any] = [:]
            for (name, ms) in byDay[d]! {
                let v = ms.sorted()
                screens[name] = ["n": v.count, "p50": percentile(v, 0.5), "p90": percentile(v, 0.9), "max": v.last ?? 0]
            }
            var day: [String: Any] = ["day": d, "screens": screens]
            if let f = flows[d], !f.isEmpty {
                day["flows"] = f.map { ["from": $0.from, "to": $0.to, "n": $0.n] as [String: Any] }
            }
            if let s = stuck[d], !s.isEmpty {
                day["stuck"] = s.map { r -> [String: Any] in
                    var m: [String: Any] = ["at": r.at, "screen": r.screen, "kind": r.kind, "detail": r.detail]
                    if let a = r.action {
                        m["action"] = a
                    }
                    return m
                }
            }
            return day
        }
    }

    @MainActor
    static func sendIfDue(force: Bool = false) async {
        guard let sender, !sending else { return }

        // one send at a time, so a crash never goes twice
        sending = true
        defer { sending = false }
        let now = Date().timeIntervalSince1970
        let today = dayString(now)
        let days = summary(
            ring,
            after: outbox.sentThrough,
            today: force ? "9999" : today,
            flows: behaviour.flows,
            stuck: behaviour.stuck
        )
        let more = extras.compactMap { e in e.collect(force ? "9999" : today).map { (e, $0) } } // order HU
        guard !days.isEmpty || !outbox.crashes.isEmpty || !more.isEmpty,
              force || !outbox.crashes.isEmpty || now - outbox.lastTry > 3600 else { return }

        outbox.lastTry = now
        saveOutbox()
        var sys = utsname()
        uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        var body: [String: Any] = [
            "app": app, "build": build, "os": UIDevice.current.systemVersion, "model": model,
            "device": UIDevice.current.name, "days": days,
            "crashes": outbox.crashes.map { c in
                [
                    "at": c.at,
                    "signal": c.signal,
                    "reason": c.reason,
                    "frames": c.frames,
                    "build": c.build,
                    "screen": c.screen,
                    "source": c.source
                ] as [String: Any]
            },
        ]
        for (e, v) in more {
            body[e.key] = v
        }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }

        let sentCrashes = outbox.crashes.count
        if await sender(data) {
            if let last = days.last?["day"] as? String, !force {
                outbox.sentThrough = last
                trimBehaviour(through: last) // order AZU: the sent days' rows go
            }
            if !force {
                for (e, _) in more {
                    e.sent(today)
                }
            }
            outbox.crashes.removeFirst(min(sentCrashes, outbox.crashes.count))
            saveOutbox()
        }
    }

    @MainActor
    static func addCrash(_ c: Crash) {
        outbox.crashes.append(c)
        if outbox.crashes.count > 20 {
            outbox.crashes.removeFirst(outbox.crashes.count - 20)
        }
        saveOutbox()
        Task { await sendIfDue() }
    }

    @MainActor
    private static func saveOutbox() {
        let o = outbox
        io.async {
            if let d = try? JSONEncoder().encode(o) {
                try? d.write(to: outboxURL, options: .atomic)
            }
        }
    }

    // MARK: behaviour (order AZU)

    /// An action the app refused or that errored, on the screen on top. `action` names it ("save-feature"); `detail` is
    /// a status or an error type ("409", "offline"), never what the person typed, searched, photographed or where they
    /// stood. Cut to 80.
    @MainActor
    static func failed(_ action: String, detail: String = "") {
        addStuck("fail", screen: current, detail: detail, action: action)
    }

    /// A task the person started ("new-entry", "sign-in"); `finish` it when done. One still begun when the app goes to
    /// the background becomes an abandon row.
    @MainActor
    static func begin(_ flow: String) {
        let k = healthName(flow)
        if begun[k] == nil {
            begun[k] = Date().timeIntervalSince1970
        }
    }

    @MainActor
    static func finish(_ flow: String) {
        begun[healthName(flow)] = nil
    }

    /// Help opened that is not a screen of its own (a sheet, a tip): one help row on `from` or the screen on top.
    @MainActor
    static func helpOpened(from: String? = nil) {
        addStuck("help", screen: from ?? current, detail: "help")
    }

    /// A search came back empty on the screen on top. The count only, never the words.
    @MainActor
    static func searchEmpty() {
        addStuck("search-empty", screen: current, detail: "0 results")
    }

    /// The app went to the background: every begun flow is one abandon row, then the begun set is cleared.
    @MainActor
    static func backgrounded() {
        guard !begun.isEmpty else { return }

        let now = Date().timeIntervalSince1970
        for (k, t) in begun.sorted(by: { $0.value < $1.value }) {
            addStuck("abandon", screen: current, detail: "started \(Int(now - t)) s before background", action: k, at: now)
        }
        begun.removeAll()
    }

    private static let nameScalars = Set("abcdefghijklmnopqrstuvwxyz0123456789>_.-".unicodeScalars)

    /// A screen or action name as the house keeps it: lower case, [a-z0-9>_.-] (anything else becomes "-"), 48 at most,
    /// never empty.
    static func healthName(_ v: String) -> String {
        var out = String.UnicodeScalarView()
        for u in v.lowercased().unicodeScalars.prefix(48) {
            out.append(nameScalars.contains(u) ? u : "-")
        }
        return out.isEmpty ? "unknown" : String(out)
    }

    /// guide, help, whats-new, or a name starting guide- or help-.
    static func isHelpScreen(_ n: String) -> Bool {
        n == "guide" || n == "help" || n == "whats-new" || n.hasPrefix("guide-") || n.hasPrefix("help-")
    }

    /// A screen came up: a bounce check on the one left, the flow, help from the one left, the reopen count.
    @MainActor
    private static func moved(to name: String) {
        let to = healthName(name), from = current
        guard to != from else { return }

        // SwiftUI's repeat onAppear
        let now = Date().timeIntervalSince1970
        leaving()
        flow(from, to, at: now)
        if isHelpScreen(to) {
            addStuck("help", screen: from, detail: to, at: now)
        }
        reopen(to, at: now)
        current = to
        shownAt = 0
        loadMs = 0
    }

    /// The screen on top painted with this timing (launch-to or tap-to-painted): kept for a bounce.
    @MainActor
    private static func painted(_ name: String, ms: Int, at: CFTimeInterval) {
        guard healthName(name) == current else { return }

        loadMs = ms
        shownAt = at
    }

    /// Left under 3 s after it painted, when it took over 2 s to paint.
    @MainActor
    private static func leaving() {
        guard shownAt > 0, loadMs > 2000 else { return }

        let stayed = CACurrentMediaTime() - shownAt
        guard stayed >= 0, stayed < 3 else { return }

        addStuck("bounce", screen: current, detail: "load \(loadMs) ms, left after \(String(format: "%.1f", stayed)) s")
    }

    @MainActor
    private static func flow(_ from: String, _ to: String, at: Double) {
        let d = dayString(at)
        var rows = behaviour.flows[d] ?? []
        if let i = rows.firstIndex(where: { $0.from == from && $0.to == to }) {
            rows[i].n += 1
        } else {
            rows.append(Flow(from: from, to: to, n: 1))
            if rows.count > maxFlows {
                rows.removeFirst(rows.count - maxFlows)
            }
        }
        behaviour.flows[d] = rows
        saveBehaviour()
    }

    /// Three or more opens of one screen inside five minutes: one row per burst; the next only after five quiet minutes.
    @MainActor
    private static func reopen(_ screen: String, at: Double) {
        var t = (opens[screen] ?? []).filter { at - $0 < 300 }
        t.append(at)
        opens[screen] = t
        guard t.count >= 3 else { return }

        let last = burstLast[screen]
        burstLast[screen] = at
        if let last, at - last < 300 {
            return
        }
        addStuck("reopen", screen: screen, detail: "\(t.count) opens in 5 min", at: at)
    }

    @MainActor
    private static func addStuck(
        _ kind: String,
        screen: String,
        detail: String,
        action: String? = nil,
        at: Double = Date().timeIntervalSince1970
    ) {
        let d = dayString(at)
        var rows = behaviour.stuck[d] ?? []
        let words = String(detail.unicodeScalars.map { $0.value < 32 ? Character(" ") : Character($0) }).prefix(80)
        rows.append(Stuck(at: at, screen: healthName(screen), kind: kind, detail: String(words), action: action.map(healthName)))
        if rows.count > maxStuck {
            rows.removeFirst(rows.count - maxStuck)
        }
        behaviour.stuck[d] = rows
        saveBehaviour()
    }

    /// Days already sent (at or before `last`) go; at most `keepDays` days are kept.
    @MainActor
    private static func trimBehaviour(through last: String) {
        if !last.isEmpty {
            behaviour.flows = behaviour.flows.filter { $0.key > last }
            behaviour.stuck = behaviour.stuck.filter { $0.key > last }
        }
        for k in behaviour.flows.keys.sorted().dropLast(keepDays) {
            behaviour.flows[k] = nil
        }
        for k in behaviour.stuck.keys.sorted().dropLast(keepDays) {
            behaviour.stuck[k] = nil
        }
        saveBehaviour()
    }

    @MainActor
    private static func saveBehaviour() {
        let b = behaviour
        io.async {
            if let d = try? JSONEncoder().encode(b) {
                try? d.write(to: behaviourURL, options: .atomic)
            }
        }
    }

    #if DEBUG
    /// Debug proofs (tools/shots.sh and the crash proof): -healthCrash signal|exception crashes 3 s after launch;
    /// -healthSendNow YES sends today's samples too, 4 s after launch.
    @MainActor
    private static func debugSwitches() {
        let d = UserDefaults.standard
        if let kind = d.string(forKey: "healthCrash") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if kind == "exception" {
                    NSException(name: .internalInconsistencyException, reason: "health proof", userInfo: nil).raise()
                }
                let p: UnsafeMutablePointer<Int>? = nil
                p!.pointee = 1
            }
        }
        if d.bool(forKey: "healthSendNow") {
            Task { try? await Task.sleep(for: .seconds(4))
                await sendIfDue(force: true)
            }
        }
    }
    #endif
}

extension View {
    /// Order GE: times this screen's appearance (AppHealth). Put it on the screen's outermost view.
    func screenTiming(_ name: String) -> some View {
        onAppear { AppHealth.screen(name) }
    }
}

/// Notes when a finger lifts anywhere in the window, never claims a touch (AppHealth's tap-to-painted clock).
private final class TouchClock: UIGestureRecognizer, UIGestureRecognizerDelegate {
    @MainActor
    static func install() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in scene.windows where !(w.gestureRecognizers ?? []).contains(where: { $0 is TouchClock }) {
                let g = TouchClock(target: nil, action: nil)
                g.cancelsTouchesInView = false
                g.delaysTouchesBegan = false
                g.delaysTouchesEnded = false
                g.delegate = g
                w.addGestureRecognizer(g)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        AppHealth.lastTouchUp = CACurrentMediaTime()
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// MetricKit's crash diagnostics (iOS hands them over up to a day later, including kills no handler sees).
private final class HealthMetrics: NSObject, MXMetricManagerSubscriber {
    static let shared = HealthMetrics()
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var crashes: [AppHealth.Crash] = []
        for p in payloads {
            for c in p.crashDiagnostics ?? [] {
                var frames: [String] = []
                if let tree = try? JSONSerialization.jsonObject(with: c.callStackTree.jsonRepresentation()) as? [String: Any],
                   let stacks = tree["callStacks"] as? [[String: Any]]
                {
                    let stack = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks.first
                    var frame = (stack?["callStackRootFrames"] as? [[String: Any]])?.first
                    while let f = frame, frames.count < 12 {
                        frames.append("\(f["binaryName"] as? String ?? "?") + \(f["offsetIntoBinaryTextSegment"] as? Int ?? 0)")
                        frame = (f["subFrames"] as? [[String: Any]])?.first
                    }
                }
                let sig = c.signal.map { "signal \($0)" } ?? (c.exceptionType.map { "exception type \($0)" } ?? "terminated")
                crashes.append(AppHealth.Crash(
                    at: p.timeStampEnd.timeIntervalSince1970,
                    signal: sig,
                    reason: String((c.terminationReason ?? "").prefix(200)),
                    frames: frames,
                    build: c.metaData.applicationBuildVersion,
                    screen: "",
                    source: "metrickit"
                ))
            }
        }
        guard !crashes.isEmpty else { return }

        Task { @MainActor in crashes.forEach { AppHealth.addCrash($0) } }
    }
}

// MARK: the crash file (written from a signal handler: only preallocated buffers, write() and backtrace)

private enum CrashFile {
    nonisolated(unsafe) static var fd: Int32 = -1
    nonisolated(unsafe) static let head = UnsafeMutablePointer<CChar>.allocate(capacity: 64)
    nonisolated(unsafe) static let screen = UnsafeMutablePointer<CChar>.allocate(capacity: 64)
    nonisolated(unsafe) static let frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 40)

    static func install(build: String) {
        let path = AppHealth.crashURL.path
        fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else { return }

        _ = strlcpy(head, "build \(build)\n", 64)
        screen.initialize(to: 0)
        _ = backtrace(frames, 40) // warm the unwinder outside a signal handler
        for sig in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] {
            signal(sig, crashSignal)
        }
        NSSetUncaughtExceptionHandler { e in
            let lines = ["exception \(e.name.rawValue): \((e.reason ?? "").prefix(200))"] + e.callStackSymbols.prefix(14)
            let text = lines.joined(separator: "\n") + "\n"
            if CrashFile.fd >= 0 {
                text.withCString { _ = write(CrashFile.fd, $0, strlen($0)) }
            }
        }
    }

    @MainActor
    static func setScreen(_ name: String) {
        _ = strlcpy(screen, name, 64)
    }

    /// The last run's crash, or nil; the file is emptied as the new run opens it.
    static func readAndClear() -> AppHealth.Crash? {
        guard let text = try? String(contentsOf: AppHealth.crashURL, encoding: .utf8), !text.isEmpty else { return nil }

        let at = ((try? FileManager.default.attributesOfItem(atPath: AppHealth.crashURL.path))?[.modificationDate] as? Date
            ?? Date()).timeIntervalSince1970
        var c = AppHealth.Crash(at: at, signal: "", reason: "", frames: [], build: "", screen: "", source: "handler")
        for raw in text.split(separator: "\n") {
            let line = String(raw)
            if line.hasPrefix("signal ") {
                c.signal = String(line.dropFirst(7))
            } else if line.hasPrefix("build ") {
                c.build = String(line.dropFirst(6))
            } else if line.hasPrefix("screen ") {
                c.screen = String(line.dropFirst(7))
            } else if line.hasPrefix("exception ") {
                c.reason = String(line.prefix(200))
            } else if c.frames.count < 12, !line.contains("_sigtramp"), !line.contains("crashSignal") {
                c.frames.append(line.split(separator: " ", omittingEmptySubsequences: true).dropFirst().joined(separator: " "))
            }
        }
        if c.signal.isEmpty && c.reason.isEmpty {
            return nil
        }
        if c.signal.isEmpty {
            c.signal = "exception"
        }
        return c
    }
}

private func crashSignal(_ sig: Int32) {
    let fd = CrashFile.fd
    if fd >= 0 {
        let name: StaticString = switch sig {
        case SIGSEGV: "signal SIGSEGV\n"
        case SIGBUS: "signal SIGBUS\n"
        case SIGILL: "signal SIGILL\n"
        case SIGTRAP: "signal SIGTRAP\n"
        case SIGABRT: "signal SIGABRT\n"
        case SIGFPE: "signal SIGFPE\n"
        default: "signal OTHER\n"
        }
        let screenTag: StaticString = "screen "
        let newline: StaticString = "\n"
        _ = write(fd, name.utf8Start, name.utf8CodeUnitCount)
        _ = write(fd, CrashFile.head, strlen(CrashFile.head))
        _ = write(fd, screenTag.utf8Start, screenTag.utf8CodeUnitCount)
        _ = write(fd, CrashFile.screen, strlen(CrashFile.screen))
        _ = write(fd, newline.utf8Start, newline.utf8CodeUnitCount)
        let n = backtrace(CrashFile.frames, 40)
        backtrace_symbols_fd(CrashFile.frames, n, fd)
        _ = fsync(fd)
    }
    signal(sig, SIG_DFL)
    raise(sig)
}
