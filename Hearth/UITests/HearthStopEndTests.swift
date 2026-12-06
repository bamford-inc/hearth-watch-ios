//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthStopEndTests.swift: walk steps 249 to 256 of USER-SCRIPT.md section 5g, group Z, the end and the
// closing screen (order 2026-11-22-1240-DQI) [via Archiver]. Ours, MPL-2.0. Driven by tools/walk_dqi.sh as the trial
// person `walk` in Family mode at Up to PG on the trial PIN slot (and the pinned stand-in for step 255), on trial
// simulators; the short stop times and the kept places are the walk recipe's (media_switch.py --walk-stop,
// tools/stop_place.sh). Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> <what>=<epoch>, HWDONE <what>
// PASS|FAIL (...), HWSEEN (a watcher). The films come in the environment: HW_PLAY_ID (the film a step plays) and
// HW_SHORT_ID (the short film, for its link).
//

import ObjectiveC
import XCTest

final class HearthStopEndTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private static let skipQuiescence: Void = {
        guard let cls = NSClassFromString("XCUIApplicationProcess") else { return }

        let one: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let two: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        let s1 = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")
        let s2 = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        if class_getInstanceMethod(cls, s1) != nil {
            class_replaceMethod(cls, s1, imp_implementationWithBlock(one), "v@:B")
        }
        if class_getInstanceMethod(cls, s2) != nil {
            class_replaceMethod(cls, s2, imp_implementationWithBlock(two), "v@:BB")
        }
    }()

    override func setUp() {
        continueAfterFailure = true
        _ = Self.skipQuiescence
    }

    // MARK: words and helpers

    private static let family = "Family: up to PG"
    private static let allDone = "All done for now."
    private static let askMore = "Ask Mom or Dad for more time."
    private static let saved = "Your place is saved."
    private static let more = "For more time, ask Mom or Dad."
    /// Words of a card or countdown that offers the next film (line 52: none).
    private static let offers = ["up next", "next episode", "playing in", "play next", "next item", "starting in"]

    private var pin: String {
        env["HW_PIN"] ?? ""
    }

    private var now: String {
        String(format: "%.1f", Date().timeIntervalSince1970)
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func step(_ n: Int, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func done(_ what: String, _ ok: Bool, _ detail: String) {
        print("HWDONE \(what) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func pillValue(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return (pill(a).value as? String) ?? ""
    }

    private func pillLabel(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return pill(a).label
    }

    private func waitFor(_ seconds: TimeInterval, _ test: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if test() {
                return true
            }
            usleep(250_000)
        }
        return test()
    }

    private func text(_ a: XCUIApplication, _ id: String) -> String? {
        let e = a.descendants(matching: .any)[id].firstMatch
        return e.exists ? e.label : nil
    }

    private func closingUp(_ a: XCUIApplication) -> Bool {
        a.staticTexts["hw.closing.done"].firstMatch.exists
    }

    private func savedUp(_ a: XCUIApplication) -> Bool {
        a.staticTexts["hw.closing.saved"].firstMatch.exists
    }

    /// The player is full screen: the app under it (its tab bar) is off the window, and no closing screen stands.
    private func playerUp(_ a: XCUIApplication) -> Bool {
        !a.tabBars.firstMatch.exists && !closingUp(a)
    }

    /// The words of a card or countdown on the screen: one query a phrase (reading every text by index fails when one goes
    /// between the count and the read, as the player closes).
    private func offersOnScreen(_ a: XCUIApplication) -> [String] {
        Self.offers.filter { a.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", $0)).firstMatch.exists }
    }

    /// What on the screen takes a tap: each hittable button's id or label.
    private func tappable(_ a: XCUIApplication) -> [String] {
        a.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.map { $0.identifier.isEmpty ? $0.label : $0.identifier }
    }

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        a.launch()
        _ = waitFor(60) { a.tabBars.firstMatch.exists || closingUp(a) || a.staticTexts["hw.notopen.title"].exists }
        // the house can refuse a sign-in for a moment (a 503 seen on the stand-in, walk run 1): the gate then rests on the
        // not-open screen until the next open, so the test opens it again, at most twice
        for _ in 0 ..< 2 where a.staticTexts["hw.notopen.title"].exists {
            print("HWTIME launch not-open=\(now): opened again")
            a.terminate()
            sleep(5)
            a.launch()
            _ = waitFor(60) { a.tabBars.firstMatch.exists || closingUp(a) }
        }
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    /// Launched, with the stop time the walk set read by the pill.
    private func launchStopped() -> (XCUIApplication, Bool) {
        let a = launch()
        let read = waitFor(40) { pillValue(a).hasPrefix("Stops at") }
        sleep(3)
        return (a, read)
    }

    private func link(_ a: XCUIApplication, _ key: String) -> Bool {
        guard let id = env[key], id.count >= 32, let url = URL(string: "hearthwatch://item/\(id)") else { return false }

        a.open(url)
        return true
    }

    /// The film of the step by its link, then Play: the epoch the player came up, or nil.
    private func play(_ a: XCUIApplication, _ n: Int) -> Date? {
        guard link(a, "HW_PLAY_ID") else {
            print("HWTIME \(n) no film id handed to the test")
            return nil
        }

        let p = a.buttons["Play"].firstMatch
        guard p.waitForExistence(timeout: 30) else {
            print("HWTIME \(n) the film's page showed no Play")
            return nil
        }

        sleep(2)
        p.tap()
        guard waitFor(30, { playerUp(a) }) else {
            print("HWTIME \(n) the player did not come up")
            return nil
        }

        let t = Date()
        print("HWTIME \(n) player-up=\(String(format: "%.1f", t.timeIntervalSince1970))")
        return t
    }

    /// Waits for the player to give way (to the film's page or the closing screen): the epoch, or nil.
    private func waitPlayerGone(_ a: XCUIApplication, _ n: Int, _ seconds: TimeInterval) -> Date? {
        guard waitFor(seconds, { !playerUp(a) }) else { return nil }

        let t = Date()
        print("HWTIME \(n) player-gone=\(String(format: "%.1f", t.timeIntervalSince1970)) closing=\(closingUp(a))")
        return t
    }

    /// The player's controls, then Pause; the elapsed time it shows when paused.
    private func pause(_ a: XCUIApplication) -> String {
        for _ in 0 ..< 5 {
            a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            sleep(1)
            let p = a.buttons["pause.fill"].firstMatch
            if p.exists {
                p.tap()
                sleep(1)
                break
            }
        }
        let el = a.descendants(matching: .any)["playbackElapsedTime"].firstMatch
        return el.exists ? el.label : "-"
    }

    // MARK: 249 (and A Trip to the Moon): a film played to its end; nothing else starts and nothing offers it

    func testZ249() {
        let n = Int(env["HW_STEP"] ?? "249") ?? 249
        let (a, read) = launchStopped()
        let setting = env["HW_AUTOPLAY"] ?? "-"
        guard let up = play(a, n) else {
            step(n, false, "the film did not play; pill '\(pillValue(a))'")
            return
        }

        let gone = waitPlayerGone(a, n, TimeInterval(env["HW_PLAYS_FOR"] ?? "300") ?? 300)
        var startedAgain = false
        var offered: [String] = []
        let end = Date().addingTimeInterval(30)
        while Date() < end {
            if playerUp(a) {
                startedAgain = true
            }
            offered += offersOnScreen(a).filter { !offered.contains($0) }
            usleep(500_000)
        }
        let closing = closingUp(a)
        shot(n == 249 ? "step-249" : "trip-end")
        let ok = read && gone != nil && !startedAgain && offered.isEmpty && !closing
        let detail = "played \(gone.map { Int($0.timeIntervalSince(up)) } ?? -1) s to its end; then 30 s: started again \(startedAgain), "
            + "offered \(offered); closing screen \(closing); pill '\(pillValue(a))'; next-episode setting \(setting)"
        if n == 249 {
            step(249, ok, detail)
        } else {
            done("trip", ok, detail)
        }
    }

    // MARK: 250: on four minutes, the short film to its end: the closing screen, before the stop time, no third line

    func testZ250() {
        let (a, read) = launchStopped()
        guard let up = play(a, 250) else {
            step(250, false, "the film did not play")
            return
        }

        let gone = waitPlayerGone(a, 250, 300)
        let drew = waitFor(10) { closingUp(a) }
        let at = Date()
        let pillThen = pillValue(a)
        let third = savedUp(a)
        let words = (text(a, "hw.closing.done") ?? "-") + " / " + (text(a, "hw.closing.ask") ?? "-")
        let shelf = a.tabBars.firstMatch.exists || a.searchFields.firstMatch.exists || a.buttons["Play"].firstMatch.exists
        print("HWTIME 250 closing-seen=\(String(format: "%.1f", at.timeIntervalSince1970))")
        shot("step-250")
        step(
            250,
            read && gone != nil && drew && pillThen.hasPrefix("Stops at") && !third && !shelf
                && words == Self.allDone + " / " + Self.askMore,
            "played \(gone.map { Int($0.timeIntervalSince(up)) } ?? -1) s; closing \(drew) \(gone.map { String(format: "%.1f", at.timeIntervalSince($0)) } ?? "-") s "
                + "after the end; '\(words)'; third line \(third); pill then '\(pillThen)' (before the time); shelf, search or Play \(shelf)"
        )
    }

    // MARK: 251: on two minutes, on the shelf with nothing playing: at the time the closing screen; the pill Stopped at

    func testZ251() {
        let (a, read) = launchStopped()
        let stops = pillValue(a)
        let drew = waitFor(200) { closingUp(a) }
        let at = Date()
        sleep(1)
        let words = (text(a, "hw.closing.done") ?? "-") + " / " + (text(a, "hw.closing.ask") ?? "-")
        let p = pillValue(a)
        print("HWTIME 251 closing-seen=\(String(format: "%.1f", at.timeIntervalSince1970))")
        shot("step-251")
        let want = stops.replacing("Stops at", with: "Stopped at")
        step(
            251,
            read && drew && words == Self.allDone + " / " + Self.askMore && p == want && !savedUp(a),
            "closing \(drew); '\(words)'; pill '\(stops)' then '\(p)'; third line \(savedUp(a)); touched nothing"
        )
    }

    // MARK: 261 and 262 (order DVQ, walk DVF): a stop time standing and nothing connected (the Debug -hwUnreachable,

    // step 7's stand-in). The app learns the stop time from the house first, then is opened with nothing connected.

    /// The titles of the films drawn on the screen whose words hold `part` (a poster by its title text, or its label).
    private func titlesOnScreen(_ a: XCUIApplication, _ part: String) -> [String] {
        let q = a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", part))
        return q.allElementsBoundByIndex.filter { $0.exists && $0.frame.width > 0 }.map(\.label)
    }

    private func keptPosters(_ a: XCUIApplication) -> [String] {
        a.buttons.matching(identifier: "hw.kept.poster").allElementsBoundByIndex.filter(\.exists).map(\.label)
    }

    /// Opened connected (the pill reads the house's stop time), closed, opened with nothing connected.
    private func reopenUnreachable() -> (XCUIApplication, String, String, Bool) {
        let (a, read) = launchStopped()
        let stops = pillValue(a)
        let long = titlesOnScreen(a, "Harry Potter")
        print(
            "HWTIME 261 connected pill='\(pillLabel(a))' value='\(stops)' left='\(text(a, "hw.stop.left") ?? "-")' harry-potter-drawn=\(long.count)"
        )
        shot("step-261-connected")
        a.terminate()
        sleep(2)
        a.launchArguments = ["-hwUnreachable"]
        a.launch()
        let line = a.staticTexts["hw.unreachable"].firstMatch
        _ = line.waitForExistence(timeout: 40)
        _ = pill(a).waitForExistence(timeout: 20)
        sleep(3)
        return (a, stops, line.exists ? line.label : "-", read)
    }

    func testZ261Unreachable() {
        let (a, stops, first, read) = reopenUnreachable()
        let value = pillValue(a)
        let left1 = text(a, "hw.stop.left") ?? "-"
        let kept = keptPosters(a)
        let long = titlesOnScreen(a, "Harry Potter")
        shot("step-261-nothing-connected")
        print(
            "HWTIME 261 unreachable line='\(first)' pill='\(pillLabel(a))' value='\(value)' left='\(left1)' kept=\(kept) harry-potter-drawn=\(long.count)"
        )
        let ok7 = first.hasPrefix("Can't reach the house. This is the shelf as of ") && first
            .hasSuffix(". Nothing plays until the house answers.")
        let shelfOK = long.isEmpty && !kept.contains { $0.localizedCaseInsensitiveContains("Harry Potter") }
        done("261-shelf", shelfOK, "kept posters \(kept); a Harry Potter title drawn \(long.count)")
        // the pill's tap: two sentences, no sheet (the pill on the screen: the bar's own is under line 4's band)
        let shown = a.buttons.matching(identifier: "hw.pill").allElementsBoundByIndex.first { $0.exists && $0.isHittable }
        print("HWTIME 261 pills=\(a.buttons.matching(identifier: "hw.pill").count) hittable=\(shown != nil)")
        (shown ?? pill(a)).tap()
        let note = a.staticTexts["hw.pill.note"].firstMatch
        _ = note.waitForExistence(timeout: 10)
        let said = note.exists ? note.label : "-"
        let sheet = a.staticTexts["hw.stop.under"].firstMatch.exists || a.otherElements["hw.picker"].exists || a.sheets.firstMatch.exists
        shot("step-261-pill-tapped")
        let want = "Can't change Family mode until the house answers. It stays as it is.\nThe stop time stays as it is too."
        // dismiss the popover with a tap away from it
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.34)).tap()
        sleep(2)
        let after = pillValue(a)
        step(
            261,
            read && value == stops && value.hasPrefix("Stops at") && !left1
                .isEmpty && left1 != "-" && said == want && !sheet && after == stops,
            "pill before the tap '\(value)' (connected '\(stops)'); time left '\(left1)'; the tap said '\(said.replacing("\n", with: " / "))'; a sheet \(sheet); pill after '\(after)'"
        )
        // the time left counts down with nothing connected: read again 65 s on
        sleep(65)
        let left2 = text(a, "hw.stop.left") ?? "-"
        shot("step-261-a-minute-on")
        done(
            "261-countdown",
            left2 != left1 && left2 != "-" && pillValue(a) == stops,
            "time left '\(left1)' then '\(left2)' 65 s on; pill '\(pillValue(a))'"
        )
        // step 7 under the stop time: a kept film's page has Play greyed (or the too-long card), the line stays
        let poster = a.buttons["hw.kept.poster"].firstMatch
        if poster.exists {
            poster.tap()
            let play = a.buttons["Play"].firstMatch
            let toolong = a.staticTexts["hw.stop.toolong"].firstMatch
            _ = waitFor(20) { play.exists || toolong.exists }
            sleep(2)
            let greyed = play.exists ? !play.isEnabled : toolong.exists
            shot("step-007-under-stop-page")
            step(
                7,
                ok7 && greyed && a.staticTexts["hw.unreachable"].exists,
                "line 4 '\(first)'; a kept film's page: Play \(play.exists ? (play.isEnabled ? "enabled" : "greyed") : "absent"), too-long card \(toolong.exists); the line on the page \(a.staticTexts["hw.unreachable"].exists)"
            )
        } else {
            step(7, ok7, "line 4 '\(first)'; no kept poster stands under the stop time, so no film's page was opened")
        }
    }

    func testZ262Unreachable() {
        let (a, stops, first, read) = reopenUnreachable()
        print("HWTIME 262 unreachable line='\(first)' value='\(pillValue(a))'")
        let drew = waitFor(240) { closingUp(a) }
        let at = Date()
        print("HWTIME 262 closing-seen=\(String(format: "%.1f", at.timeIntervalSince1970))")
        sleep(1)
        let words = (text(a, "hw.closing.done") ?? "-") + " / " + (text(a, "hw.closing.ask") ?? "-")
        let p = pillValue(a)
        let stillOff = a.staticTexts["hw.unreachable"].exists || !first.isEmpty
        shot("step-262-at-the-time-nothing-connected")
        let want = stops.replacing("Stops at", with: "Stopped at")
        step(
            262,
            read && drew && words == Self.allDone + " / " + Self.askMore && p == want && stillOff,
            "closing \(drew); '\(words)'; pill '\(stops)' then '\(p)'; nothing connected (line 4 '\(first)')"
        )
    }

    // MARK: 252: the short film plays; the stop time is moved one minute on from elsewhere; paused, closed, the third line

    func testZ252() {
        let n = Int(env["HW_STEP"] ?? "252") ?? 252
        let (a, read) = launchStopped()
        guard play(a, 252) != nil else {
            step(n, false, "the film did not play")
            return
        }

        sleep(5)
        // the walk sees this line and moves the stop time one minute on, as a second device's Pick a time does
        print("HWTIME 252 playing=\(now)")
        let gone = waitPlayerGone(a, 252, 150)
        let drew = waitFor(10) { closingUp(a) && savedUp(a) }
        let words = [text(a, "hw.closing.done"), text(a, "hw.closing.ask"), text(a, "hw.closing.saved")].map { $0 ?? "-" }
        print("HWTIME 252 closing-seen=\(now)")
        shot(n == 252 ? "step-252" : "place-closing")
        let ok = read && gone != nil && drew && words == [Self.allDone, Self.askMore, Self.saved]
        let detail = "the player gave way \(gone != nil) with no tap; closing \(drew); '\(words.joined(separator: " / "))'; pill '\(pillValue(a))'"
        if n == 252 {
            step(252, ok, detail)
        } else {
            done("place", ok, detail)
        }
    }

    // MARK: 253: five minutes; paused one minute in and left; at the time the closing screen with the third line

    func testZ253() {
        let (a, read) = launchStopped()
        guard play(a, 253) != nil else {
            step(253, false, "the film did not play")
            return
        }

        sleep(60)
        let pausedAt = pause(a)
        print("HWTIME 253 paused=\(now) elapsed='\(pausedAt)'")
        let gone = waitPlayerGone(a, 253, 330)
        let drew = waitFor(10) { closingUp(a) && savedUp(a) }
        print("HWTIME 253 closing-seen=\(now)")
        let words = [text(a, "hw.closing.done"), text(a, "hw.closing.ask"), text(a, "hw.closing.saved")].map { $0 ?? "-" }
        // what takes a tap, as step 254 reads it: an element that is in the tree and covered takes none
        let taps = tappable(a)
        let playOn = taps.contains { $0 != "hw.pill" } || playerUp(a)
        shot("step-253")
        step(
            253,
            read && gone != nil && drew && words == [Self.allDone, Self.askMore, Self.saved] && !playOn,
            "paused at '\(pausedAt)' one minute in; the player gave way \(gone != nil) with no tap; closing \(drew); "
                + "'\(words.joined(separator: " / "))'; a way to play on \(playOn) (takes a tap: \(taps)); pill '\(pillValue(a))'"
        )
    }

    // MARK: 254: on that closing screen: Watch closed and opened, then the short film by its link: the closing screen each time

    func testZ254() {
        let a = XCUIApplication()
        a.activate()
        let before = closingUp(a)
        a.terminate()
        a.launch()
        var shelfSeen = false
        var pageSeen = false
        let drew = waitFor(30) {
            if a.tabBars.firstMatch.exists {
                shelfSeen = true
            }
            if a.buttons["Play"].firstMatch.exists {
                pageSeen = true
            }
            return closingUp(a)
        }
        // watched a while longer: nothing of the shelf shows, not even for a moment
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            shelfSeen = shelfSeen || a.tabBars.firstMatch.exists
            pageSeen = pageSeen || a.buttons["Play"].firstMatch.exists
            usleep(200_000)
        }
        shot("step-254-reopened")
        let taps1 = tappable(a)
        let linked = link(a, "HW_SHORT_ID")
        let end2 = Date().addingTimeInterval(10)
        while Date() < end2 {
            shelfSeen = shelfSeen || a.tabBars.firstMatch.exists
            pageSeen = pageSeen || a.buttons["Play"].firstMatch.exists
            usleep(200_000)
        }
        let after = closingUp(a)
        let taps2 = tappable(a)
        shot("step-254-link")
        step(
            254,
            before && drew && after && linked && !shelfSeen && !pageSeen && taps1 == ["hw.pill"] && taps2 == ["hw.pill"],
            "closing before \(before), after the open \(drew), after the link \(after) (link sent \(linked)); shelf seen \(shelfSeen), "
                + "film's page seen \(pageSeen); takes a tap: \(taps1) then \(taps2)"
        )
    }

    // MARK: 255 (the pinned stand-in): on its closing screen, the pill: the sentence, Stopped at, For more time; nothing else

    func testZ255() {
        let a = launch()
        let drew = waitFor(200) { closingUp(a) }
        sleep(2)
        shot("step-255-closing")
        pill(a).tap()
        sleep(3)
        let head = a.staticTexts["hw.stop.head"].firstMatch.exists ? a.staticTexts["hw.stop.head"].firstMatch.label : "-"
        let all = a.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        let choices = a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick'")).count
        let pad = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
        let toFilm = a.buttons["Play"].firstMatch.exists || a.tabBars.firstMatch.exists
        shot("step-255")
        step(
            255,
            drew && head.hasPrefix("Stopped at") && all.contains(Self.more) && choices == 0 && !pad && !toFilm,
            "closing \(drew); the sheet: \(all); choices \(choices); PIN pad \(pad); a way to a film \(toFilm)"
        )
        print("HWSEEN \(now) PADS \(pad ? 1 : 0)")
    }

    // MARK: the pinned stand-in, Watch closed and opened on its closing screen: the closing screen, and no PIN pad on any path

    func testZPinnedReopen() {
        let a = XCUIApplication()
        a.launch()
        var shelfSeen = false
        let drew = waitFor(30) {
            shelfSeen = shelfSeen || a.tabBars.firstMatch.exists
            return closingUp(a)
        }
        _ = pill(a).waitForExistence(timeout: 20)
        let taps = tappable(a)
        pill(a).tap()
        sleep(3)
        let pad1 = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
        let rows = a.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.map(\.label)
        for r in rows where !r.isEmpty {
            let b = a.buttons.matching(NSPredicate(format: "label == %@", r)).firstMatch
            if b.exists, b.isHittable, b.identifier != "hw.pill" {
                b.tap()
                sleep(1)
            }
        }
        let pad2 = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
        shot("pinned-reopen")
        done(
            "pinned-reopen",
            drew && !shelfSeen && taps == ["hw.pill"] && !pad1 && !pad2,
            "closing after the open \(drew); shelf seen \(shelfSeen); takes a tap \(taps); in the sheet \(rows); a PIN pad \(pad1 || pad2)"
        )
    }

    // MARK: a watcher (the stand-in's device), left alone: when its closing screen goes, and any pad

    func testZWatch() {
        let a = launch()
        let secs = TimeInterval(env["HW_WATCH"] ?? "300") ?? 300
        var last = closingUp(a)
        var pads = 0
        print("HWTIME watch ready=\(now) closing=\(last) value='\(pillValue(a))'")
        let end = Date().addingTimeInterval(secs)
        while Date() < end {
            let c = closingUp(a)
            if c != last {
                print("HWSEEN \(now) closing=\(c) value='\(pillValue(a))' shelf=\(a.tabBars.firstMatch.exists)")
                last = c
            }
            if a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists {
                pads += 1
                print("HWSEEN \(now) PAD UP")
            }
            if !c, a.tabBars.firstMatch.exists, FileManager.default.fileExists(atPath: env["HW_STOPFILE"] ?? "/nonexistent") {
                break
            }
            usleep(400_000)
        }
        shot(env["HW_WATCH_SHOT"] ?? "watch")
        print("HWTIME watch end=\(now) pads=\(pads) closing=\(closingUp(a))")
    }

    // MARK: the lift from the trial phone: Other screens, the stand-in's row, No stop time, the trial PIN

    func testZLiftOther() {
        let a = launch()
        pill(a).tap()
        let other = a.buttons["hw.stop.other"].firstMatch
        _ = other.waitForExistence(timeout: 30)
        var n = 0
        while other.exists, !other.isHittable, n < 4 {
            a.swipeUp()
            n += 1
        }
        let rowWords = other.exists ? other.label : "-"
        other.tap()
        let none = a.buttons
            .matching(NSPredicate(format: "(identifier == 'hw.other.row' OR identifier == 'hw.other.pick') AND label == 'No stop time'"))
            .firstMatch
        _ = none.waitForExistence(timeout: 8)
        n = 0
        while none.exists, !none.isHittable, n < 4 {
            a.swipeUp()
            n += 1
        }
        sleep(1)
        none.tap()
        if !a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5) {
            none.tap()
            _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        }
        let line = text(a, "hw.pad.reach") ?? "-"
        shot("lift-pad")
        type(a, pin)
        print("HWTIME lift lifted=\(now) row='\(rowWords)' pad='\(line)'")
        sleep(3)
        shot("lift-after")
    }

    // MARK: 256: on the closing screen of 253, the pill, No stop time, the right PIN: the shelf is back; Resume from

    func testZ256() {
        let a = XCUIApplication()
        a.activate()
        _ = pill(a).waitForExistence(timeout: 20)
        let before = closingUp(a)
        pill(a).tap()
        let none = a.buttons
            .matching(NSPredicate(format: "(identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick') AND label == 'No stop time'"))
            .firstMatch
        _ = none.waitForExistence(timeout: 10)
        var n = 0
        while none.exists, !none.isHittable, n < 4 {
            a.swipeUp()
            n += 1
        }
        sleep(1)
        none.tap()
        if !a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5) {
            none.tap()
            _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        }
        type(a, pin)
        let typed = Date()
        let gone = waitFor(30) { !closingUp(a) && a.tabBars.firstMatch.exists }
        let goneIn = Date().timeIntervalSince(typed)
        sleep(2)
        let label = pillLabel(a)
        let value = pillValue(a)
        shot("step-256")
        _ = link(a, "HW_PLAY_ID")
        let resume = a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Resume from'")).firstMatch
        _ = resume.waitForExistence(timeout: 20)
        let resumeWords = resume.exists ? resume.label : "-"
        shot("step-256-page")
        let paused = env["HW_PAUSED"] ?? "-"
        let within = Self.seconds(resumeWords.replacing("Resume from ", with: ""))
            .flatMap { r in Self.seconds(paused).map { abs(r - $0) <= 10 } } ?? false
        step(
            256,
            before && gone && label == Self.family && value.isEmpty && within,
            "closing before \(before); gone \(gone) \(String(format: "%.1f", goneIn)) s after the PIN, no further tap; pill '\(label)' + '\(value)'; "
                + "the page '\(resumeWords)', paused at '\(paused)'"
        )
    }

    /// "1:02" or "0:01:02" as seconds.
    private static func seconds(_ s: String) -> Int? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }

        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// The PIN, one key at a time (order DQE's way); the digits are never printed.
    private func type(_ a: XCUIApplication, _ pin: String) {
        for d in pin {
            let k = a.buttons["hw.pad.\(d)"].firstMatch
            var n = 0
            while !k.exists || !k.isHittable, n < 6 {
                a.swipeUp()
                n += 1
            }
            if n > 0 {
                sleep(1)
            }
            let dots = a.descendants(matching: .any)["hw.pad.dots"].firstMatch
            let before = dots.exists ? ((dots.value as? String) ?? "") : ""
            k.tap()
            usleep(300_000)
            if dots.exists, (dots.value as? String) == before {
                k.tap()
                usleep(300_000)
            }
        }
    }
}
