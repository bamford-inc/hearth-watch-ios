//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthStopTVTests.swift: walk steps TV-1 to TV-9 of USER-SCRIPT.md section 5a, the living room TV's row
// on an adult's sheet (order 2026-11-22-1345-DRF) [via Engineer]. Ours, MPL-2.0. Driven by tools/walk_drf.sh as the trial
// person `walk` in Family mode at Up to PG on the trial PIN slot, whose one screen row is the trial screen (the house's
// name for it rides HW_SCREEN, "Walk TV"), and as the pinned stand-in `walkpinned` for TV-6. The trial PIN and a wrong one
// ride the environment (HW_PIN, HW_WRONG) from the walk's stdin and are never printed; a shot shows the dots only. Lines
// the walk reads: HWSTEP TV-<n> PASS|FAIL (...), HWTIME TV-<n> <what>=<epoch> (...).
//

import ObjectiveC
import XCTest

final class HearthStopTVTests: XCTestCase {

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
    private static let notArmed = "Set the house PIN first: the gear in Hearth Watch, then House."
    private static let rule = "Earlier asks nothing. Later, or no stop time, asks the house PIN."
    private static let takeOff = "To take one off again, ask Mom or Dad."

    /// The house's name for the trial screen, as the walk read it from the house.
    private var screen: String {
        env["HW_SCREEN"] ?? "Walk TV"
    }

    /// The name inside line 57's sentences: the first letter lowered, after "the".
    private var said: String {
        guard let f = screen.first else { return screen }

        return "the " + f.lowercased() + screen.dropFirst()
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
        print("HWSTEP TV-\(n) \(ok ? "PASS" : "FAIL") (\(detail))")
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

    /// The TV's row under "Other screens".
    private func tvRow(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.stop.screen"].firstMatch
    }

    private func tvWords(_ a: XCUIApplication) -> String {
        tvRow(a).exists ? tvRow(a).label : ""
    }

    /// A line of the row's own part (the five choices, Pick a time, No stop time).
    private func choice(_ a: XCUIApplication, _ words: String) -> XCUIElement {
        a.buttons
            .matching(NSPredicate(format: "(identifier == 'hw.other.row' OR identifier == 'hw.other.pick') AND label == %@", words))
            .firstMatch
    }

    private func beside(_ a: XCUIApplication, _ words: String) -> String {
        (choice(a, words).value as? String) ?? ""
    }

    private func choices(_ a: XCUIApplication) -> [String] {
        a.buttons
            .matching(NSPredicate(format: "identifier == 'hw.other.row' OR identifier == 'hw.other.pick'"))
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func padUp(_ a: XCUIApplication) -> Bool {
        a.descendants(matching: .any)["hw.pad.dots"].firstMatch.exists
    }

    private func bringUp(_ a: XCUIApplication, _ e: XCUIElement) {
        var n = 0
        while e.exists, !e.isHittable, n < 5 {
            a.swipeUp()
            n += 1
        }
        if n > 0 {
            sleep(1) // a tap while the sheet still scrolls is lost
        }
    }

    private func openSheet(_ a: XCUIApplication) -> Bool {
        pill(a).tap()
        guard head(a).waitForExistence(timeout: 10) else { return false }

        _ = tvRow(a).waitForExistence(timeout: 5)
        bringUp(a, tvRow(a))
        return true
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

    /// Opens the row's part: the row tapped once, settled, and once more if no choice came.
    private func openRow(_ a: XCUIApplication) -> Bool {
        bringUp(a, tvRow(a))
        tvRow(a).tap()
        if !choice(a, "1 hour").waitForExistence(timeout: 4) {
            bringUp(a, tvRow(a))
            tvRow(a).tap()
            _ = choice(a, "1 hour").waitForExistence(timeout: 5)
        }
        sleep(1)
        return choice(a, "1 hour").exists
    }

    /// Taps a choice of the row's part; a lost tap (nothing closed, no pad, no line) is tapped once more.
    private func pick(_ a: XCUIApplication, _ words: String, expectPad: Bool) {
        let c = choice(a, words)
        bringUp(a, c)
        c.tap()
        let moved: () -> Bool = { !self.head(a).exists || self.padUp(a) || a.staticTexts["hw.other.line"].firstMatch.exists }
        let end = Date().addingTimeInterval(3)
        while Date() < end, !moved() {
            usleep(250_000)
        }
        if !moved(), c.exists {
            bringUp(a, c)
            c.tap()
        }
        if expectPad {
            _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 5)
        }
    }

    /// The PIN, one key at a time; the keys are brought on screen first. The digits are never printed.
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

    private var pin: String {
        env["HW_PIN"] ?? ""
    }

    private var wrong: String {
        env["HW_WRONG"] ?? ""
    }

    /// Waits for the TV's row to read the words given, the sheet left open, with no tap.
    private func waitRow(_ a: XCUIApplication, _ test: (String) -> Bool, _ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if test(tvWords(a)) {
                return true
            }
            usleep(250_000)
        }
        return false
    }

    /// Everything a sheet shows for the TV: "Other screens", the row, any text naming the screen.
    private func anyTV(_ a: XCUIApplication) -> Int {
        a.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", screen)).count
            + a.buttons.matching(identifier: "hw.stop.screen").count
            + a.staticTexts.matching(identifier: "hw.stop.others").count
    }

    // MARK: TV-7, before the trial PIN is set

    func testTV7NoPin() {
        let a = launch()
        _ = openSheet(a)
        // order DVQ, walk DVF step 260: before the trial PIN, my own stop part offers nothing and reads line 44
        let under260 = text(a, "hw.stop.under") ?? ""
        let rows260 = ["30 minutes", "Pick a time", "No stop time"].filter { a.buttons[$0].firstMatch.exists }
        shot("step-260")
        let ok260 = under260 == "Pick a level first. A stop time is for Family mode." && rows260.isEmpty
        print("HWSTEP 260 \(ok260 ? "PASS" : "FAIL") (under the levels: '\(under260)'; choices listed: \(rows260))")
        let had = tvWords(a)
        _ = openRow(a)
        pick(a, "1 hour", expectPad: false)
        let came = a.staticTexts["hw.other.line"].firstMatch.waitForExistence(timeout: 10)
        let said7 = text(a, "hw.other.line") ?? ""
        let pad = padUp(a)
        sleep(2)
        let after = tvWords(a)
        shot("step-TV-7")
        step(
            7,
            came && said7 == Self.notArmed && !pad && had == screen && after == screen,
            "the row before '\(had)'; after a tap on 1 hour: '\(said7)'; a PIN pad \(pad); the row after '\(after)'"
        )
    }

    // MARK: TV-1 to TV-5 on the trial phone, the trial PIN set

    func testTV1to5() {
        let a = launch()
        XCTAssertTrue(pin.count == 4 && wrong.count == 4, "no trial PIN in the environment")
        let pillBefore = pillLabel(a)
        let pillPart = pillValue(a)

        // TV-1
        _ = openSheet(a)
        let others = a.staticTexts["hw.stop.others"].firstMatch.exists
        let screens = a.buttons.matching(identifier: "hw.stop.screen").count
        let people = a.buttons.matching(identifier: "hw.stop.other").count
        let words1 = tvWords(a)
        let stopWords = a.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Stops at' OR label BEGINSWITH 'Stopped at'")).count
        shot("step-TV-1")
        step(
            1,
            others && screens == 1 && people == 0 && words1 == screen && stopWords == 0 && pillBefore == Self.family
                && pillPart.isEmpty,
            "Other screens \(others); screen rows \(screens), people rows \(people); the row '\(words1)'; a stop time anywhere \(stopWords); the pill '\(pillBefore)' with '\(pillPart)'"
        )

        // TV-2
        _ = openRow(a)
        let lines2 = choices(a)
        let hour = beside(a, "1 hour")
        pick(a, "1 hour", expectPad: false)
        let pad2 = padUp(a)
        let closed2 = waitClosed(a)
        sleep(1)
        let pill2 = pillLabel(a)
        let pillPart2 = pillValue(a)
        _ = openSheet(a)
        let words2 = tvWords(a)
        print("HWTIME TV-2 set=\(now) row='\(words2)' want='\(screen): stops at \(hour)'")
        shot("step-TV-2")
        step(
            2,
            lines2 == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"] && !pad2 && closed2
                && words2 == "\(screen): stops at \(hour)" && pill2 == Self.family && pillPart2.isEmpty,
            "the row's lines \(lines2); one tap on 1 hour '\(hour)': a pad \(pad2), the sheet closed \(closed2); the row '\(words2)'; the pill '\(pill2)' with '\(pillPart2)'"
        )

        // TV-3
        _ = openRow(a)
        let under3 = text(a, "hw.other.under") ?? ""
        let half = beside(a, "30 minutes")
        pick(a, "30 minutes", expectPad: false)
        let pad3 = padUp(a)
        let closed3 = waitClosed(a)
        sleep(1)
        _ = openSheet(a)
        let words3 = tvWords(a)
        shot("step-TV-3")
        step(
            3,
            !pad3 && closed3 && words3 == "\(screen): stops at \(half)" && Self.minutes(half) < Self.minutes(hour)
                && under3 == Self.rule,
            "under the lines '\(under3)'; one tap on 30 minutes '\(half)': a pad \(pad3), closed \(closed3); the row '\(words3)', earlier than '\(hour)'"
        )

        // TV-4
        _ = openRow(a)
        let two = beside(a, "2 hours")
        pick(a, "2 hours", expectPad: true)
        let up4 = padUp(a)
        let dots4 = (a.descendants(matching: .any)["hw.pad.dots"].firstMatch.value as? String) ?? ""
        let line4 = text(a, "hw.pad.reach") ?? ""
        shot("step-TV-4-pad")
        type(a, wrong)
        let refused = a.staticTexts["hw.stop.line"].firstMatch.waitForExistence(timeout: 10)
        let said4 = text(a, "hw.stop.line") ?? ""
        let kept4 = tvWords(a)
        shot("step-TV-4-wrong")
        type(a, pin)
        let closed4 = waitClosed(a)
        sleep(1)
        _ = openSheet(a)
        let words4 = tvWords(a)
        print("HWTIME TV-4 later=\(now) row='\(words4)' want='\(screen): stops at \(two)'")
        shot("step-TV-4")
        step(
            4,
            up4 && dots4 == "0 of 4" && line4 == "Watching goes on until \(two) on \(said)." && refused
                && said4 == "Wrong PIN. 4 tries left." && kept4 == "\(screen): stops at \(half)" && closed4
                && words4 == "\(screen): stops at \(two)",
            "the pad up \(up4), dots '\(dots4)', under it '\(line4)'; a wrong PIN: '\(said4)', the row kept '\(kept4)'; the right PIN: closed \(closed4), the row '\(words4)', beside 2 hours '\(two)'"
        )

        // TV-5
        _ = openRow(a)
        pick(a, "No stop time", expectPad: true)
        let line5 = text(a, "hw.pad.reach") ?? ""
        shot("step-TV-5-pad")
        type(a, pin)
        let closed5 = waitClosed(a)
        sleep(1)
        _ = openSheet(a)
        let words5 = tvWords(a)
        let others5 = a.staticTexts["hw.stop.others"].firstMatch.exists
        print("HWTIME TV-5 lift=\(now) row='\(words5)'")
        shot("step-TV-5")
        step(
            5,
            line5 == "This takes the stop time off \(said)." && closed5 && words5 == screen && others5,
            "before the digits the pad read '\(line5)'; the right PIN: closed \(closed5); the row '\(words5)'; still under Other screens \(others5)"
        )
    }

    // MARK: TV-6, the pinned stand-in, with the trial screen's thirty minutes standing

    func testTV6Pinned() {
        let a = launch()
        sleep(3)
        pill(a).tap()
        let note = a.staticTexts["hw.pill.note"].firstMatch.waitForExistence(timeout: 15)
        let sentence = text(a, "hw.pill.note") ?? ""
        _ = head(a).waitForExistence(timeout: 5)
        var seen = anyTV(a)
        var pad = padUp(a)
        // every part of the sheet, scrolled to its end
        for _ in 0 ..< 3 {
            a.swipeUp()
            usleep(600_000)
            seen += anyTV(a)
            pad = pad || padUp(a)
        }
        let under = text(a, "hw.stop.under") ?? ""
        let none = a.buttons.matching(NSPredicate(format: "label == 'No stop time'")).count
        shot("step-TV-6")
        print("HWTIME TV-6 pinned=\(now) sentence='\(sentence)' under='\(under)' tv=\(seen) pad=\(pad) no-stop-time=\(none)")
        step(
            6,
            note && seen == 0 && !pad && none == 0 && under == Self.takeOff,
            "the pinned sheet's sentence '\(sentence)'; under the stop part '\(under)'; Other screens or a TV row seen \(seen) times; a PIN pad \(pad); No stop time \(none) (the trial phone's row: the walk's line)"
        )
    }

    /// The trial phone's row as it reads now (TV-6's second half): the walk compares it with the house's.
    func testTVRow() {
        let a = launch()
        _ = openSheet(a)
        _ = waitRow(a, { $0.hasPrefix(self.screen + ": ") }, 40)
        print("HWTIME TV-row read=\(now) row='\(tvWords(a))'")
        shot(env["HW_ROW_SHOT"] ?? "step-TV-6-row")
    }

    // MARK: TV-8 and TV-9: the sheet open, no tap; the walk sets the trial screen's time and moves its 05:00 end

    func testTV8to9() {
        let a = launch()
        _ = openSheet(a)
        print("HWTIME TV-8 open=\(now) row='\(tvWords(a))'")
        let standing = waitRow(a, { $0.hasPrefix(self.screen + ": stops at ") }, 60)
        print("HWTIME TV-8 ready=\(now) row='\(tvWords(a))' standing=\(standing)")
        shot("step-TV-8-before")
        let stopped = waitRow(a, { $0.hasPrefix(self.screen + ": stopped at ") }, TimeInterval(env["HW_WAIT"] ?? "200") ?? 200)
        print("HWTIME TV-8 seen=\(now) (\(stopped)) row='\(tvWords(a))'")
        shot("step-TV-8")
        let cleared = waitRow(a, { $0 == self.screen }, TimeInterval(env["HW_WAIT9"] ?? "200") ?? 200)
        print("HWTIME TV-9 seen=\(now) (\(cleared)) row='\(tvWords(a))' open=\(head(a).exists)")
        shot("step-TV-9")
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
        let m = h * 60 + hm[1]
        return m < 5 * 60 ? m + 24 * 60 : m
    }
}
