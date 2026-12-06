//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthStopLaterTests.swift: walk steps 233 to 240 of USER-SCRIPT.md section 5g, group X, later, lift,
// the pinned stand-in and the 05:00 end (order 2026-11-22-1240-DQE) [via Engineer]. Ours, MPL-2.0. Driven by
// tools/walk_dqe.sh as the trial person `walk` in Family mode at Up to PG on the trial PIN slot, and as the pinned stand-in
// `walkpinned`, on admin-marked trial simulators. The trial PIN and a wrong one ride the environment (HW_PIN, HW_WRONG)
// from the walk's stdin and are never printed; a shot shows the dots only. Lines the walk reads: HWSTEP <n> PASS|FAIL
// (...), HWTIME <n> <what>=<epoch>, HWSEEN <epoch> value='...' (a watcher), HWREACH (the stand-in's screens).
//

import ObjectiveC
import XCTest

final class HearthStopLaterTests: XCTestCase {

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
    private static let more = "For more time, ask Mom or Dad."

    private var person: String {
        env["HW_NAME"] ?? "Walk"
    }

    private var now: String {
        String(format: "%.1f", Date().timeIntervalSince1970)
    }

    private func shot(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(n + ".png"))
        }
    }

    private func step(_ n: Int, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func pillValue(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return (pill(a).value as? String) ?? ""
    }

    private func pillLabel(_ a: XCUIApplication) -> String {
        pill(a).exists ? pill(a).label : ""
    }

    private func waitValue(_ a: XCUIApplication, _ test: (String) -> Bool, _ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if test(pillValue(a)) {
                return true
            }
            usleep(250_000)
        }
        return false
    }

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    private func head(_ a: XCUIApplication) -> XCUIElement {
        a.staticTexts["hw.stop.head"].firstMatch
    }

    private func text(_ a: XCUIApplication, _ id: String) -> String? {
        let e = a.staticTexts[id].firstMatch
        return e.exists ? e.label : nil
    }

    private func row(_ a: XCUIApplication, _ words: String, other: Bool = false) -> XCUIElement {
        let p = other ? "hw.other." : "hw.stop."
        return a.buttons
            .matching(NSPredicate(format: "(identifier == %@ OR identifier == %@) AND label == %@", p + "row", p + "pick", words))
            .firstMatch
    }

    private func beside(_ a: XCUIApplication, _ words: String, other: Bool = false) -> String {
        (row(a, words, other: other).value as? String) ?? ""
    }

    private func padUp(_ a: XCUIApplication) -> Bool {
        a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
    }

    private func bringUp(_ a: XCUIApplication, _ e: XCUIElement) {
        var n = 0
        while e.exists, !e.isHittable, n < 4 {
            a.swipeUp()
            n += 1
        }
    }

    private func openSheet(_ a: XCUIApplication) -> Bool {
        pill(a).tap()
        guard head(a).waitForExistence(timeout: 10) else { return false }

        bringUp(a, row(a, "Pick a time"))
        sleep(1)
        return true
    }

    private func closeSheet(_ a: XCUIApplication) {
        guard head(a).exists else { return }

        a.swipeDown(velocity: .fast)
        _ = waitClosed(a, 4)
        if head(a).exists {
            a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
            _ = waitClosed(a, 4)
        }
    }

    private func waitClosed(_ a: XCUIApplication, _ seconds: TimeInterval = 8) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if !head(a).exists {
                return true
            }
            usleep(250_000)
        }
        return false
    }

    /// The PIN, one key at a time; the keys are brought on screen first. The digits are never printed.
    private func type(_ a: XCUIApplication, _ pin: String) {
        for d in pin {
            let k = a.buttons["hw.pad.\(d)"].firstMatch
            // the keys are a lazy grid: one below the fold does not exist until the sheet is scrolled to it
            var n = 0
            while !k.exists || !k.isHittable, n < 6 {
                a.swipeUp()
                n += 1
            }
            if n > 0 {
                sleep(1) // a tap while the sheet still scrolls is lost
            }
            let dots = a.descendants(matching: .any)["hw.pad.dots"].firstMatch
            let before = dots.exists ? ((dots.value as? String) ?? "") : ""
            k.tap()
            usleep(300_000)
            // a lost tap leaves the dots as they were: tap once more (a counted one moves them, or the call closes the pad)
            if dots.exists, (dots.value as? String) == before {
                k.tap()
                usleep(300_000)
            }
        }
    }

    private var pin: String {
        env["HW_PIN"] ?? ""
    }

    private var wrong: String {
        env["HW_WRONG"] ?? ""
    }

    // MARK: a watcher: a second device, or the stand-in's, left alone; every change of its pill, and any pad

    func testXWatch() {
        let a = launch()
        let secs = TimeInterval(env["HW_WATCH"] ?? "300") ?? 300
        var last = "\u{1}"
        var pads = 0
        print("HWTIME watch ready=\(now) value='\(pillValue(a))' label='\(pillLabel(a))'")
        let end = Date().addingTimeInterval(secs)
        while Date() < end {
            let v = pillValue(a)
            if v != last {
                print("HWSEEN \(now) value='\(v)' label='\(pillLabel(a))'")
                last = v
            }
            if padUp(a) {
                pads += 1
                print("HWSEEN \(now) PAD UP")
            }
            if FileManager.default.fileExists(atPath: env["HW_STOPFILE"] ?? "/nonexistent") {
                break
            }
            usleep(400_000)
        }
        shot(env["HW_WATCH_SHOT"] ?? "watch")
        print("HWTIME watch end=\(now) pads=\(pads)")
    }

    // MARK: steps 233 to 237 on the first device

    func testX233to237() {
        let a = launch()
        XCTAssertTrue(pillLabel(a) == Self.family && pillValue(a).isEmpty, "the pill is not Family: up to PG with nothing beside it")
        XCTAssertTrue(pin.count == 4 && wrong.count == 4, "no trial PIN in the environment")

        // a stop time one hour on: one tap, nothing asked (step 226's way)
        _ = openSheet(a)
        let hour = beside(a, "1 hour")
        row(a, "1 hour").tap()
        _ = waitClosed(a)
        let set1 = waitValue(a, { $0 == "Stops at \(hour)" }, 10)
        print("HWTIME 233 hour-set=\(now) value='\(pillValue(a))'")

        // 233
        _ = openSheet(a)
        let two = beside(a, "2 hours")
        row(a, "2 hours").tap()
        let up = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        let dots = (a.descendants(matching: .any)["hw.pad.dots"].firstMatch.value as? String) ?? ""
        let line233 = text(a, "hw.pad.reach") ?? ""
        let behind = pillValue(a)
        shot("step-233")
        let want233 = "Watching goes on until \(two) on every screen signed in as \(person)."
        step(
            233,
            set1 && up && dots == "0 of 4" && line233 == want233 && behind == "Stops at \(hour)",
            "a stop time one hour on '\(hour)' set \(set1); the pad up \(up), dots '\(dots)'; under it '\(line233)'; beside 2 hours '\(two)'; the pill behind it '\(behind)'"
        )

        // 234
        type(a, pin)
        let tapped = Date().timeIntervalSince1970
        let closed = waitClosed(a)
        let reads = waitValue(a, { $0 == "Stops at \(two)" }, 10)
        print("HWTIME 234 set-at=\(String(format: "%.1f", tapped)) value='\(pillValue(a))' want='Stops at \(two)'")
        shot("step-234")
        step(
            234,
            closed && reads,
            "the right PIN typed; the sheet closed \(closed); the pill '\(pillValue(a))', the later time '\(two)' (the second device: the walk's line)"
        )
        // the second device reads step 234's time: hold it longer than one 30 s read before moving it
        sleep(UInt32(env["HW_HOLD"] ?? "35") ?? 35)

        // 235
        _ = openSheet(a)
        bringUp(a, row(a, "No stop time"))
        row(a, "No stop time").tap()
        _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        let line235 = text(a, "hw.pad.reach") ?? ""
        let dots235 = (a.descendants(matching: .any)["hw.pad.dots"].firstMatch.value as? String) ?? ""
        type(a, wrong)
        let refused = a.staticTexts["hw.stop.line"].firstMatch.waitForExistence(timeout: 10)
        let said = text(a, "hw.stop.line") ?? ""
        let stands = pillValue(a) == "Stops at \(two)"
        shot("step-235")
        step(
            235,
            line235 == "This takes the stop time off every screen signed in as \(person)." && dots235 == "0 of 4" && refused
                && said == "Wrong PIN. 4 tries left." && stands && padUp(a),
            "before the digits the pad read '\(line235)' (dots '\(dots235)'); after a wrong PIN '\(said)'; the pill '\(pillValue(a))'; the pad still up \(padUp(a))"
        )

        // 236
        type(a, pin)
        let lifted = Date().timeIntervalSince1970
        let closed6 = waitClosed(a)
        let none = waitValue(a, { $0.isEmpty }, 10)
        let left = a.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' left' OR label BEGINSWITH 'Last '")).count
        print("HWTIME 236 lift-at=\(String(format: "%.1f", lifted)) value='\(pillValue(a))'")
        shot("step-236")
        step(
            236,
            closed6 && none && pillLabel(a) == Self.family && left == 0,
            "the right PIN; closed \(closed6); the pill '\(pillLabel(a))' with '\(pillValue(a))'; a time left on the shelf \(left) (the second device: the walk's line)"
        )
        sleep(UInt32(env["HW_HOLD"] ?? "35") ?? 35)

        // 237
        _ = openSheet(a)
        let hour7 = beside(a, "1 hour")
        row(a, "1 hour").tap()
        _ = waitClosed(a)
        let set7 = waitValue(a, { $0 == "Stops at \(hour7)" }, 10)
        pill(a).tap()
        _ = head(a).waitForExistence(timeout: 10)
        let unf = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
        unf.tap()
        _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        let reach = text(a, "hw.pad.reach") ?? ""
        let also = text(a, "hw.pad.also") ?? ""
        shot("step-237-pad")
        type(a, pin)
        _ = waitClosed(a)
        let unfOK = waitValue(a, { $0.isEmpty }, 10) && {
            let end = Date().addingTimeInterval(10)
            while Date() < end, pillLabel(a) != "Unfiltered until 05:00" {
                usleep(250_000)
            }
            return pillLabel(a) == "Unfiltered until 05:00"
        }()
        let unfLabel = pillLabel(a)
        let unfValue = pillValue(a)
        shot("step-237-unfiltered")
        pill(a).tap()
        let pg = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Up to PG'")).firstMatch
        _ = pg.waitForExistence(timeout: 10)
        pg.tap()
        _ = waitClosed(a)
        let back = {
            let end = Date().addingTimeInterval(10)
            while Date() < end, pillLabel(a) != Self.family {
                usleep(250_000)
            }
            return pillLabel(a) == Self.family
        }()
        sleep(2)
        shot("step-237")
        step(
            237,
            set7 && reach == "This changes every screen signed in as \(person), the TV included." && also == "It also takes off the stop time."
                && unfOK && back && pillValue(a).isEmpty,
            "a stop time set again '\(hour7)' \(set7); the pad read '\(reach)' and under it '\(also)'; after the right PIN '\(unfLabel)' with '\(unfValue)'; back at Up to PG '\(pillLabel(a))' with '\(pillValue(a))'"
        )
    }

    // MARK: steps 238 and 239 on the first device; the stand-in's watcher is the walk's

    func testX238to239() {
        let a = launch()
        XCTAssertTrue(pin.count == 4, "no trial PIN in the environment")

        // before the stand-in's stop time: no row for it (order DRF: the heading is always there, over the TV's row)
        _ = openSheet(a)
        let before = a.buttons["hw.stop.other"].firstMatch.exists
        shot("step-238-before")
        print("HWTIME 238 ready=\(now) others-before=\(before)")

        // 238: the walk sets the stand-in's thirty minutes now; the sheet stays open and reads it with no tap
        let seen = a.buttons["hw.stop.other"].firstMatch.waitForExistence(timeout: TimeInterval(env["HW_WAIT"] ?? "120") ?? 120)
        let at = Date().timeIntervalSince1970
        bringUp(a, a.buttons["hw.stop.other"].firstMatch)
        let rowWords = a.buttons["hw.stop.other"].firstMatch.exists ? a.buttons["hw.stop.other"].firstMatch.label : ""
        let rows = a.buttons.matching(identifier: "hw.stop.other").count
        print("HWTIME 238 seen=\(String(format: "%.1f", at)) (\(seen)) row='\(rowWords)' rows=\(rows) others-before=\(before)")
        shot("step-238")

        // 239
        a.buttons["hw.stop.other"].firstMatch.tap()
        let two = row(a, "2 hours", other: true)
        _ = two.waitForExistence(timeout: 5)
        bringUp(a, two)
        let twoAt = (two.value as? String) ?? ""
        let otherLines = a.buttons
            .matching(NSPredicate(format: "identifier == 'hw.other.row' OR identifier == 'hw.other.pick'"))
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
        let under = text(a, "hw.other.under") ?? ""
        // the row has just opened: a tap while it still draws is lost, so settle first and tap once more if no pad came
        sleep(1)
        two.tap()
        if !a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 4) {
            bringUp(a, two)
            two.tap()
            _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        }
        let line = text(a, "hw.pad.reach") ?? ""
        shot("step-239-pad")
        type(a, pin)
        let tapped = Date().timeIntervalSince1970
        let closed = waitClosed(a)
        print("HWTIME 239 set-at=\(String(format: "%.1f", tapped)) want='Stops at \(twoAt)' closed=\(closed)")
        print("HWTIME 239 lines=\(otherLines) under='\(under)' pad='\(line)'")
        shot("step-239")
    }

    // MARK: step 240 on the first device: both stop times standing, the 05:00 end moved near by the walk

    func testX240() {
        let a = launch()
        let had = waitValue(a, { $0.hasPrefix("Stops at ") }, 40)
        print("HWTIME 240 ready=\(now) value='\(pillValue(a))' standing=\(had)")
        let cleared = waitValue(a, { $0.isEmpty }, TimeInterval(env["HW_WAIT"] ?? "180") ?? 180)
        let at = Date().timeIntervalSince1970
        let label = pillLabel(a)
        shot("step-240")
        _ = openSheet(a)
        // the stand-in's row goes at the next read that carries its moved end (every 30 s), with no tap
        var row = true
        let rowEnd = Date().addingTimeInterval(40)
        while Date() < rowEnd {
            row = a.buttons["hw.stop.other"].firstMatch.exists // order DRF: the heading stays, over the TV's row
            if !row {
                break
            }
            usleep(500_000)
        }
        let gone = Date().timeIntervalSince1970
        shot("step-240-sheet")
        print(
            "HWTIME 240 clear=\(String(format: "%.1f", at)) (\(cleared)) label='\(label)' row-after=\(row) row-gone=\(String(format: "%.1f", gone))"
        )
    }

    // MARK: the pinned stand-in, under a stop time: every screen it can reach

    func testXReachPinned() {
        let a = launch()
        _ = waitValue(a, { $0.hasPrefix("Stops at ") }, 40)
        let standing = pillValue(a)
        var report: [String] = []
        func look(_ where_: String) {
            let pad = padUp(a)
            let none = a.buttons.matching(NSPredicate(format: "label == 'No stop time'")).count
            let unf = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Unfiltered'")).count
            let v = standing
            let later: Int = {
                guard v.hasPrefix("Stops at ") else { return 0 }

                return a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row'")).allElementsBoundByIndex.count(where: { e in
                    let t = (e.value as? String) ?? ""
                    return !t.isEmpty && Self.minutes(t) >= Self.minutes(String(v.dropFirst("Stops at ".count)))
                })
            }()
            let ok = !pad && none == 0 && unf == 0 && later == 0
            report.append(where_)
            print(
                "HWREACH \(ok ? "ok" : "WRONG") screen='\(where_)' pad=\(pad) no-stop-time=\(none) unfiltered=\(unf) later=\(later) pill='\(v)'"
            )
            shot("reach-" + where_.replacing(" ", with: "-"))
        }
        look("home")
        pill(a).tap()
        _ = a.staticTexts["hw.pill.note"].firstMatch.waitForExistence(timeout: 15)
        _ = head(a).waitForExistence(timeout: 5)
        bringUp(a, row(a, "Pick a time"))
        let headWords = head(a).exists ? head(a).label : ""
        let under = text(a, "hw.stop.under") ?? ""
        print("HWREACH sheet head='\(headWords)' under='\(under)' more=\(under == Self.more)")
        look("pill sheet")
        if row(a, "Pick a time").exists {
            row(a, "Pick a time").tap()
            sleep(1)
            bringUp(a, a.buttons["hw.stop.set"].firstMatch)
            look("pick a time")
        }
        closeSheet(a)
        let tabs = a.tabBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label)
        for t in tabs {
            a.tabBars.firstMatch.buttons[t].firstMatch.tap()
            sleep(3)
            look("tab " + t)
        }
        if let first = tabs.first {
            a.tabBars.firstMatch.buttons[first].firstMatch.tap()
            sleep(2)
        }
        let poster = a.buttons
            .matching(NSPredicate(
                format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'",
                env["HW_FILM"] ?? "A Trip to the Moon"
            ))
            .firstMatch
        if poster.waitForExistence(timeout: 10) {
            poster.tap()
            sleep(4)
            look("film page")
        }
        print("HWREACH screens=\(report.count)")
    }

    private static func minutes(_ clock: String) -> Int {
        let p = clock.split(separator: " ")
        guard p.count == 2 else { return 0 }

        let hm = p[0].split(separator: ":").compactMap { Int($0) }
        guard hm.count == 2 else { return 0 }

        var h = hm[0] % 12
        if p[1] == "PM" {
            h += 12
        }
        // past midnight counts on from the evening
        let m = h * 60 + hm[1]
        return m < 5 * 60 ? m + 24 * 60 : m
    }
}
