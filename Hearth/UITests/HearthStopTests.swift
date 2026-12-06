//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthStopTests.swift: walk steps 225 to 232 of USER-SCRIPT.md section 5g, group W, a stop time set from
// the pill and moved earlier (order 2026-11-22-1240-DQC) [via Alfred seat]. Ours, MPL-2.0. Driven by tools/walk_dqc.sh as
// the trial person `walk` in Family mode at Up to PG on the trial PIN slot, and for steps 231 and 232 as the pinned
// stand-in `walkpinned`, on admin-marked trial simulators. Lines the walk reads: HWSTEP <n> PASS|FAIL (...),
// HWTIME <n> <what>=<epoch>. Every time is read on the simulator's clock, which is the Mac's.
//

import ObjectiveC
import XCTest

final class HearthStopTests: XCTestCase {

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
    private static let levels = ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]
    private static let five = ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"]
    private static let rule = "Earlier asks nothing. Later, or no stop time, asks the house PIN."
    private static let takeOff = "To take one off again, ask Mom or Dad."
    private static let more = "For more time, ask Mom or Dad."

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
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

    private func clock(_ t: TimeInterval) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t))
        let h = c.hour ?? 0
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, c.minute ?? 0, h < 12 ? "AM" : "PM")
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func pillValue(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return (pill(a).value as? String) ?? ""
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

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments += args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    private func head(_ a: XCUIApplication) -> XCUIElement {
        a.staticTexts["hw.stop.head"].firstMatch
    }

    private func under(_ a: XCUIApplication) -> String? {
        let u = a.staticTexts["hw.stop.under"].firstMatch
        return u.exists ? u.label : nil
    }

    /// The stop part's lines, top to bottom: (words, the time beside it).
    private func stopLines(_ a: XCUIApplication) -> [(String, String)] {
        let q = a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick'"))
        return q.allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { ($0.label, ($0.value as? String) ?? "") }
    }

    private func levelRows(_ a: XCUIApplication) -> [String] {
        a.buttons
            .matching(identifier: "hw.picker.row")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func stopRow(_ a: XCUIApplication, _ words: String) -> XCUIElement {
        a.buttons
            .matching(NSPredicate(format: "(identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick') AND label == %@", words))
            .firstMatch
    }

    private func padUp(_ a: XCUIApplication) -> Bool {
        a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
    }

    private func openSheet(_ a: XCUIApplication, head words: ((String) -> Bool)? = nil) -> Bool {
        pill(a).tap()
        guard head(a).waitForExistence(timeout: 10) else { return false }

        // the part is under the levels: bring it on screen
        if !stopRow(a, "Pick a time").isHittable {
            a.swipeUp()
        }
        sleep(1)
        return words.map { $0(head(a).label) } ?? true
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

    // MARK: the measure: does the 30 s read run while the player is up

    func testW0ReadWhilePlaying() {
        let a = launch()
        let poster = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", film)).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 30), "no poster of \(film)")
        poster.tap()
        let play = a.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 30), "the film's page did not open")
        sleep(2)
        play.tap()
        print("HWTIME w0 play-tapped=\(now)")
        sleep(80)
        shot("measure-player-up")
        print("HWTIME w0 play-end=\(now)")
    }

    // MARK: step 227's second device: opened first and left alone

    func testW227Second() {
        let a = launch()
        let before = pillValue(a)
        print("HWTIME 227 ready=\(now) value='\(before)'")
        let seen = waitValue(a, { $0.hasPrefix("Stops at ") }, 420)
        print("HWTIME 227 seen=\(now) (\(seen)) value='\(pillValue(a))'")
        shot("step-227")
    }

    // MARK: steps 225, 226, 228, 229, 230 on the first device

    func testW225to230() {
        let a = launch()
        XCTAssertTrue(pill(a).label == Self.family && pillValue(a).isEmpty, "the pill is not Family: up to PG with nothing beside it")

        // 225
        let opened = openSheet(a) { $0 == "Stop time" }
        let t0 = Date().timeIntervalSince1970
        let lines = stopLines(a)
        let t1 = Date().timeIntervalSince1970
        let words = lines.map(\.0)
        let hour = lines.first { $0.0 == "1 hour" }?.1 ?? ""
        let hourOK = hour == clock(t0 + 3600) || hour == clock(t1 + 3600)
        let lv = levelRows(a)
        let besides = lines.prefix(4).allSatisfy { !$0.1.isEmpty } && (lines.last?.1 ?? "x").isEmpty
        shot("step-225")
        step(
            225,
            opened && words == Self.five && lv == Self.levels && hourOK && besides,
            "head 'Stop time': \(opened); lines \(words); levels above \(lv == Self.levels); beside 1 hour '\(hour)', one hour on \(clock(t0 + 3600)): \(hourOK); a time beside each length and none beside Pick a time: \(besides)"
        )

        // 226
        stopRow(a, "1 hour").tap()
        let tapped = Date().timeIntervalSince1970
        let closed = waitClosed(a)
        let pad = padUp(a)
        let reads = waitValue(a, { $0 == "Stops at \(hour)" }, 10)
        print("HWTIME 226 set-at=\(String(format: "%.1f", tapped)) value='\(pillValue(a))'")
        shot("step-226")
        // step 227 reads step 226's time on the second device: hold it longer than one 30 s read before moving it
        sleep(UInt32(env["HW_HOLD"] ?? "35") ?? 35)
        step(
            226,
            closed && !pad && reads && pill(a).label == Self.family,
            "one tap; the sheet closed \(closed); a PIN pad \(pad); the pill '\(pill(a).label)' with '\(pillValue(a))', the time beside 1 hour was '\(hour)'"
        )

        // 228
        let opened2 = openSheet(a) { $0 == "Stops at \(hour)" }
        let six = a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row' AND label == 'No stop time'")).firstMatch.exists
        let all2 = stopLines(a).map(\.0)
        let u2 = under(a)
        shot("step-228")
        step(
            228,
            opened2 && all2 == Self.five + ["No stop time"] && six && u2 == Self.rule,
            "head '\(head(a).label)'; lines \(all2); under '\(u2 ?? "none")'"
        )

        // 229
        let half = stopLines(a).first { $0.0 == "30 minutes" }?.1 ?? ""
        stopRow(a, "30 minutes").tap()
        let closed3 = waitClosed(a)
        let pad3 = padUp(a)
        let reads3 = waitValue(a, { $0 == "Stops at \(half)" }, 10)
        let earlier = half != hour
        shot("step-229")
        step(
            229,
            closed3 && !pad3 && reads3 && earlier,
            "nothing asked; closed \(closed3); a PIN pad \(pad3); the pill '\(pillValue(a))', beside 30 minutes '\(half)', before '\(hour)'"
        )

        // 230
        _ = openSheet(a)
        stopRow(a, "Pick a time").tap()
        let wheels = a.pickerWheels
        let shown = wheels.firstMatch.waitForExistence(timeout: 5)
        if !a.buttons["hw.stop.set"].firstMatch.isHittable {
            a.swipeUp()
        }
        let n0 = Date().timeIntervalSince1970
        // the clock offers no time before now: ask a minute five back and read where the wheel stands
        let back = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: n0 - 300))
        if wheels.count >= 2 {
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", back.minute ?? 0))
            if Calendar.current.component(.hour, from: Date(timeIntervalSince1970: n0)) != back.hour {
                let h = back.hour ?? 0
                wheels.element(boundBy: 0).adjust(toPickerWheelValue: "\(h % 12 == 0 ? 12 : h % 12)")
            }
        }
        sleep(2)
        let held = wheels.allElementsBoundByIndex.map { ($0.value as? String) ?? "" }
        shot("step-230-back")
        let target = n0 + 600
        let tc = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: target))
        let th = tc.hour ?? 0
        for _ in 0 ..< 2 where wheels.count >= 2 {
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(format: "%02d", tc.minute ?? 0))
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: "\(th % 12 == 0 ? 12 : th % 12)")
            if wheels.count >= 3 {
                wheels.element(boundBy: 2).adjust(toPickerWheelValue: th < 12 ? "AM" : "PM")
            }
        }
        sleep(1)
        let setTo = wheels.allElementsBoundByIndex.map { ($0.value as? String) ?? "" }
        shot("step-230-clock")
        a.buttons["hw.stop.set"].firstMatch.tap()
        let closed4 = waitClosed(a)
        let pad4 = padUp(a)
        let want = clock(target)
        let reads4 = waitValue(a, { $0 == "Stops at \(want)" }, 10)
        // no time before now: after the ask for five minutes back the wheels stood at or after this minute
        let backMinute = String(format: "%02d", back.minute ?? 0)
        let noBefore = !held.contains { $0.hasPrefix(backMinute + " ") || $0 == backMinute }
        shot("step-230")
        step(
            230,
            shown && closed4 && !pad4 && reads4 && noBefore,
            "the clock shown \(shown); asked five minutes back, the wheels stood at \(held) (no time before now: \(noBefore)); set to \(setTo); closed \(closed4); a PIN pad \(pad4); the pill '\(pillValue(a))', ten minutes on '\(want)'"
        )
        print("HWTIME 230 set=\(String(format: "%.0f", target)) value='\(pillValue(a))'")
    }

    // MARK: the device's clock ten minutes wrong (the walk reads the app's HWSTOP lines against the house)

    func testWClockSkew() {
        let a = launch(["-hwClockSkew", env["HW_SKEW"] ?? "600"])
        sleep(3)
        print("HWTIME skew value='\(pillValue(a))' at=\(now)")
        shot("clock-skew")
        sleep(35)
        print("HWTIME skew2 value='\(pillValue(a))' at=\(now)")
    }

    // MARK: steps 231 and 232, the pinned stand-in

    func testW231to232Pinned() {
        let a = launch()
        XCTAssertTrue(pillValue(a).isEmpty, "a stop time stands on the stand-in at the start")

        // 231
        pill(a).tap()
        let note = a.staticTexts["hw.pill.note"].firstMatch
        let saw = note.waitForExistence(timeout: 15)
        let sentence = saw ? note.label : ""
        _ = head(a).waitForExistence(timeout: 5)
        if !stopRow(a, "Pick a time").isHittable {
            a.swipeUp()
        }
        let headWords = head(a).exists ? head(a).label : ""
        let lines = stopLines(a)
        let levels = a.buttons.matching(identifier: "hw.picker.row").count
        let unfiltered = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Unfiltered'")).count
            + a.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Unfiltered'")).count
        let pad = padUp(a)
        let u = under(a)
        shot("step-231-sheet")
        let hour = lines.first { $0.0 == "1 hour" }?.1 ?? ""
        let pre = saw && sentence == (env["HW_PINNED_SENTENCE"] ?? "Family mode stays on.") && headWords == "Stop time"
            && lines.map(\.0) == Self.five && u == Self.takeOff && levels == 0 && unfiltered == 0 && !pad
        stopRow(a, "1 hour").tap()
        let closed = waitClosed(a)
        let reads = waitValue(a, { $0 == "Stops at \(hour)" }, 10)
        print("HWTIME 231 set-at=\(now) value='\(pillValue(a))'")
        shot("step-231")
        step(
            231,
            pre && closed && reads && !padUp(a),
            "before the second tap: the sentence '\(sentence)', head '\(headWords)', lines \(lines.map(\.0)), under '\(u ?? "none")', levels \(levels), Unfiltered \(unfiltered), PIN pad \(pad); after: closed \(closed), the pill '\(pillValue(a))', beside 1 hour '\(hour)'"
        )

        // 232
        pill(a).tap()
        _ = a.staticTexts["hw.pill.note"].firstMatch.waitForExistence(timeout: 15)
        _ = head(a).waitForExistence(timeout: 5)
        if stopRow(a, "Pick a time").exists, !stopRow(a, "Pick a time").isHittable {
            a.swipeUp()
        }
        let head2 = head(a).exists ? head(a).label : ""
        let lines2 = stopLines(a)
        let noneRow = a.buttons.matching(NSPredicate(format: "label == 'No stop time'")).count
        let u2 = under(a)
        let pad2 = padUp(a)
        // every listed length ends before the one standing: an hour on is the standing one, so only 30 minutes is left
        let lengths2 = lines2.filter { $0.0 != "Pick a time" }.map(\.0)
        shot("step-232")
        step(
            232,
            head2 == "Stops at \(hour)" && lengths2 == ["30 minutes"] && noneRow == 0 && u2 == Self.more && !pad2,
            "head '\(head2)'; lines \(lines2.map { "\($0.0) \($0.1)" }); No stop time \(noneRow); under '\(u2 ?? "none")'; PIN pad \(pad2)"
        )
    }
}
