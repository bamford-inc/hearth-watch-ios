//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthHouseTests.swift: walk steps 29 to 36 of USER-SCRIPT.md section 5c, group D, the house PIN
// (order 2026-11-15-1914-CGL, W9) [via Engineer]. Ours, MPL-2.0. Driven by tools/walk_cgl.sh as the trial person `walk`
// on trial simulators, on the trial PIN slot (a device whose person is `walk` writes `walk_pin` only, never the house
// PIN). The trial PIN and a different one arrive as HW_PIN and HW_WRONG from the walk (made at random on the Mac, held in
// memory); they are typed on the pad and never printed: a shot shows dots.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWVALUE <what>='<words>'.
//

import ObjectiveC
import XCTest

final class HearthHouseTests: XCTestCase {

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
    private static let mismatch = "Those two didn't match. Nothing changed."
    private static let arming = "From now on Family mode is on for \(HearthTestConfig.adultsLine), and Unfiltered asks for this PIN."
    private static let plainSet = "The house PIN is set on \(HearthTestConfig.owner)'s phone."
    private static let plainBefore = "The house PIN is set from \(HearthTestConfig.owner)'s phone."

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func step(_ n: Int, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func el(_ a: XCUIApplication, _ id: String) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func label(_ a: XCUIApplication, _ id: String) -> String {
        let e = el(a, id)
        return e.exists ? e.label : "-"
    }

    private func waitLabel(_ a: XCUIApplication, _ id: String, _ words: String, _ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if label(a, id) == words {
                return true
            }
            usleep(250_000)
        }
        return false
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    /// The gear in Hearth Watch (upstream's Settings button at the top right of the home), then House.
    private func openHouse(_ a: XCUIApplication, settingsShot: String? = nil) -> Bool {
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 20) else { return false }

        gear.tap()
        let house = a.buttons["hw.settings.house"].firstMatch
        guard house.waitForExistence(timeout: 15) else { return false }

        // order CIT: House is on screen in Settings without scrolling
        houseOnScreen = house.isHittable && a.windows.firstMatch.frame.contains(house.frame)
        if let settingsShot {
            sleep(1)
            shot(settingsShot)
        }
        house.tap()
        return el(a, "hw.house.level").waitForExistence(timeout: 20)
    }

    private func type(_ a: XCUIApplication, _ digits: String) {
        for d in digits {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
            usleep(150_000)
        }
    }

    private func dots(_ a: XCUIApplication) -> String {
        let d = el(a, "hw.pad.dots")
        return d.exists ? (d.value as? String ?? "-") : "-"
    }

    /// Back from House and Settings to the home.
    private func backHome(_ a: XCUIApplication) {
        let back = a.navigationBars.buttons.element(boundBy: 0)
        if back.exists {
            back.tap()
            sleep(1)
        }
        let close = a.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "close", "Done"])).firstMatch
        if close.exists {
            close.tap()
        } else {
            a.swipeDown(velocity: .fast)
        }
        _ = pill(a).waitForExistence(timeout: 15)
    }

    // MARK: steps 29 to 33 (the admin-marked trial device; walk_pin empty before)

    private var houseOnScreen = false

    func testD29to33() {
        let a = launch()
        // order CIT: the shelf's top right control draws a gear and no person's picture (HearthGearTests)
        let gear = HearthGearRead.read(a)
        print("HWVALUE gear='\(gear.summary)'")
        shot("step-29-shelf")
        guard openHouse(a, settingsShot: "step-29-settings") else {
            step(29, false, "the gear, then House, did not open the page")
            return
        }

        // 29: four rows, House PIN "not set"
        _ = el(a, "hw.house.away").waitForExistence(timeout: 10)
        let ids = ["hw.house.pin", "hw.house.level", "hw.house.unrated", "hw.house.away"]
        let present = ids.map { el(a, $0).exists }
        let ys = ids.map { el(a, $0).frame.minY }
        let pin0 = label(a, "hw.house.pin")
        print("HWVALUE rows='\(ids.map { label(a, $0) }.joined(separator: " | "))'")
        shot("step-29")
        step(
            29,
            present.allSatisfy(\.self) && ys == ys.sorted() && pin0 == "House PIN: not set" && !el(a, "hw.house.plain").exists
                && gear.isGear && houseOnScreen,
            "rows top to bottom: \(ids.map { label(a, $0) }); House PIN reads '\(pin0)'; gear \(gear.isGear); House on screen in Settings \(houseOnScreen)"
        )

        guard let pin = env["HW_PIN"], let other = env["HW_WRONG"], pin.count == 4, other.count == 4, pin != other else {
            step(30, false, "no trial PIN handed to the test")
            return
        }

        // 30: four digits, then four different digits
        el(a, "hw.house.pin").tap()
        guard a.buttons["hw.pad.1"].waitForExistence(timeout: 10) else {
            step(30, false, "no pad")
            return
        }

        let prompt1 = label(a, "hw.house.prompt")
        type(a, pin)
        let prompt2 = label(a, "hw.house.prompt")
        type(a, other)
        let said = waitLabel(a, "hw.house.line", Self.mismatch, 10)
        shot("step-30")
        a.buttons["hw.house.close"].firstMatch.tap()
        let still = waitLabel(a, "hw.house.pin", "House PIN: not set", 10)
        step(
            30,
            said && still,
            "'\(label(a, "hw.house.line"))' (prompts '\(prompt1)', '\(prompt2)'); the row reads '\(label(a, "hw.house.pin"))'"
        )

        // 31: four digits, then the first three again: the sentence and Cancel are on screen before the last digit
        el(a, "hw.house.pin").tap()
        _ = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
        type(a, pin)
        type(a, String(pin.prefix(3)))
        let arm = el(a, "hw.house.arming")
        let cancel = a.buttons["hw.house.cancel"].firstMatch
        let armWords = arm.exists ? arm.label : "-"
        let beside = arm.exists && cancel.exists && abs(arm.frame.midY - cancel.frame.midY) < 40 && cancel.frame.minX > arm.frame.minX
        let three = dots(a)
        shot("step-31")
        step(31, armWords == Self.arming && beside && three == "3 of 4", "'\(armWords)', Cancel beside it: \(beside), dots \(three)")

        // 32: the last digit
        type(a, String(pin.suffix(1)))
        let set = waitLabel(a, "hw.house.pin", "House PIN: set", 20)
        shot("step-32")
        step(32, set, "the row reads '\(label(a, "hw.house.pin"))'")

        // 33: back on the home, the pill
        backHome(a)
        let pillOK = pill(a).waitForExistence(timeout: 10) && pill(a).label == Self.family
        shot("step-33")
        step(33, pillOK, "the pill reads '\(pill(a).exists ? pill(a).label : "-")'")
    }

    // MARK: step 34 (HW_FIXTURE=1: the Debug fixture of three films with no rating)

    func testD34NoRating() {
        let fixture = env["HW_FIXTURE"] == "1"
        let a = launch(fixture ? ["-hwFixtureNoRating"] : [])
        guard openHouse(a) else {
            step(34, false, "the page did not open")
            return
        }

        _ = el(a, "hw.house.unrated").waitForExistence(timeout: 10)
        let rowWords = label(a, "hw.house.unrated")
        print("HWVALUE unrated-row\(fixture ? "-fixture" : "-live")='\(rowWords)'")
        guard rowWords != "Every film has a rating." else {
            shot("step-34-live")
            print("HWVALUE step-34-live='\(rowWords)' (no film without a rating on the live shelf)")
            return
        }

        let n = Int(rowWords.split(separator: " ").first ?? "") ?? -1
        el(a, "hw.house.unrated").tap()
        _ = el(a, "hw.unrated.title").waitForExistence(timeout: 15)
        sleep(1)
        let titles = a.staticTexts.matching(identifier: "hw.unrated.title").allElementsBoundByIndex.map(\.label)
        print("HWVALUE titles=\(titles.count)")
        shot("step-34")

        // none of them on the Family shelf: each title searched in Family mode finds nothing
        let back = a.navigationBars.buttons.element(boundBy: 0)
        if back.exists {
            back.tap()
        }
        sleep(1)
        backHome(a)
        var found: [String] = []
        let tab = a.tabBars.buttons["Search"].firstMatch.exists ? a.tabBars.buttons["Search"].firstMatch : a.buttons["Search"].firstMatch
        tab.tap()
        sleep(1)
        tab.tap()
        var field = a.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) {
            // the field sits under the bar until the page is pulled down (as order CGK's step 24 found)
            a.windows
                .firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            field = a.searchFields.firstMatch
            _ = field.waitForExistence(timeout: 5)
        }
        for t in titles {
            field.tap()
            // empty the field with its own clear button (deletes from a mid-word cursor left text behind)
            let clear = field.buttons.firstMatch
            if clear.exists {
                clear.tap()
            }
            field.tap()
            field.typeText(t)
            usleep(500_000)
            let none = waitLabel(a, "hw.search.nothing", "Nothing on the shelf for '\(t)'.", 15)
            print("HWVALUE search='\(label(a, "hw.search.nothing"))'")
            if !none {
                found.append(t)
            }
        }
        shot("step-34-search")
        step(
            34,
            n == titles.count && n > 0 && found.isEmpty,
            "\(fixture ? "fixture: " : "")the row says '\(rowWords)'; the list has \(titles.count) titles; found on the Family shelf by search: \(found.count)"
        )
    }

    // MARK: step 35 (read the away row; the walk plays away between two reads)

    func testD35Read() {
        let a = launch()
        guard openHouse(a) else {
            print("HWVALUE away='-'")
            return
        }

        _ = el(a, "hw.house.away").waitForExistence(timeout: 10)
        let words = label(a, "hw.house.away")
        print("HWVALUE away='\(words)'")
        shot(env["HW_SHOT"] ?? "step-35")
    }

    /// Step 35's away play: the trial film from its start for HW_MINUTES, whatever its page's play button says (a film
    /// played to its end no longer offers the plain "Play" order CGJ's step 15 looks for); the player closed so the
    /// house counts the play.
    func testD35AwayPlay() {
        let a = launch()
        let film = env["HW_FILM"] ?? "A Trip to the Moon"
        let poster = a.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", film))
            .firstMatch
        guard poster.waitForExistence(timeout: 30) else {
            print("HWTIME step=35 no-poster")
            return
        }

        poster.tap()
        let play = a.buttons
            .matching(NSPredicate(
                format: "identifier == 'Play' OR label BEGINSWITH 'Play' OR label BEGINSWITH 'Resume' OR label BEGINSWITH 'Replay'"
            ))
            .firstMatch
        guard play.waitForExistence(timeout: 30) else {
            shot("step-35-film-page")
            print("HWTIME step=35 no-play-button")
            return
        }

        sleep(2)
        print("HWVALUE play-button='\(play.label)'")
        play.press(forDuration: 1.5)
        let fromStart = a.buttons["Play From beginning"]
        if fromStart.waitForExistence(timeout: 4) {
            fromStart.tap()
        } else if play.exists {
            play.tap()
        }
        let start = Date()
        let minutes = Double(env["HW_MINUTES"].flatMap(Double.init) ?? 10)
        while Date().timeIntervalSince(start) < minutes * 60 + 5 {
            sleep(5)
        }
        shot("step-35-playing")
        for _ in 0 ..< 5 {
            let pause = a.buttons["pause.fill"]
            guard pause.exists else { break }

            pause.tap()
            sleep(1)
        }
        for _ in 0 ..< 6 {
            let close = a.buttons["closePlayerButton"]
            guard close.exists else { break }

            close.tap()
            sleep(2)
        }
        print("HWTIME step=35 seconds=\(Int(Date().timeIntervalSince(start))) player-closed=\(!a.buttons["closePlayerButton"].exists)")
        sleep(5)
    }

    // MARK: step 36 (a trial device with no admin mark, opened by the Debug argument -hwOpenHere)

    func testD36Plain() {
        let a = launch(["-hwOpenHere"])
        guard openHouse(a) else {
            step(36, false, "the page did not open")
            return
        }

        _ = el(a, "hw.house.plain").waitForExistence(timeout: 10)
        let level = label(a, "hw.house.level")
        let plain = label(a, "hw.house.plain")
        let others = ["hw.house.pin", "hw.house.unrated", "hw.house.away"].filter { el(a, $0).exists }
        // nothing in House opens a PIN pad: tap everything on the page
        el(a, "hw.house.level").tap()
        sleep(2)
        el(a, "hw.house.plain").tap()
        sleep(2)
        let pad = a.buttons["hw.pad.1"].exists || el(a, "hw.pad.dots").exists || a.buttons["hw.picker.row"].exists
        shot("step-36")
        step(
            36,
            level == "Family level: Up to PG" && plain == Self.plainSet && others.isEmpty && !pad,
            "'\(level)', '\(plain)'; other rows: \(others); a pad or picker after tapping each: \(pad)"
        )
    }
}
