//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

// Order GAP (Hearth Watch G10, 2026-12-06) [via Ultra]: script section 5h groups AB (steps 285 to 292) and AF (steps 320
// to 324), walked as `walkout`, the trial person outside the house, by tools/walk_gap.sh. The walk does the house's part
// between the tests (the let-in by the trial mark's own call, the ran-out ask, the other trial people's plays); each test
// prints its HWSTEP and HWTIME lines and leaves its shot in HW_SHOTS.

import XCTest

final class HearthOutsideTests: XCTestCase {

    private let trialName = "walkout"
    private let asked = "The house has been asked."
    private let yours = "If the person who invited you asks, these are your two words."
    private let nothingElse = "Nothing else to do. It opens by itself when you are let in."
    private let full = "The house is sharing with two others right now. Try again in a little while."
    private let ranOut = "Your last ask ran out. Ask again when you are ready."

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
    }

    private var now: String {
        String(format: "%.1f", Date().timeIntervalSince1970)
    }

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: helpers

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let att = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        att.name = name
        att.lifetime = .keepAlways
        add(att)
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func waitFor(_ seconds: TimeInterval, _ test: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if test() {
                return true
            }
            usleep(200_000)
        }
        return test()
    }

    private func text(_ a: XCUIApplication, _ id: String) -> String? {
        let e = a.descendants(matching: .any)[id].firstMatch
        return e.exists ? e.label : nil
    }

    private func words(_ a: XCUIApplication) -> [String] {
        (text(a, "hw.asked.words") ?? "").split(separator: " ").map(String.init)
    }

    /// The calm screen of line 63 as the script draws it: the words, two words, no shelf, title, picture, field or
    /// button but About.
    private func assertAsked(_ a: XCUIApplication, _ step: Int) {
        XCTAssertEqual(text(a, "hw.asked.title"), asked, "\(step): the title")
        XCTAssertEqual(words(a).count, 2, "\(step): not two words: \(words(a))")
        XCTAssertEqual(text(a, "hw.asked.yours"), yours, "\(step): the first line under the words")
        XCTAssertEqual(text(a, "hw.asked.nothing"), nothingElse, "\(step): the second line under the words")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "\(step): a shelf is on screen")
        XCTAssertEqual(a.textFields.count, 0, "\(step): a field is on screen")
        XCTAssertEqual(a.images.count, 0, "\(step): a picture is on screen")
        XCTAssertEqual(a.cells.count, 0, "\(step): a row is on screen")
        let buttons = a.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(buttons, ["About"], "\(step): other buttons on screen: \(buttons)")
        let texts = Set(a.staticTexts.allElementsBoundByIndex.map(\.label))
        XCTAssertTrue(
            texts.isSubset(of: [asked, words(a).joined(separator: " "), yours, nothingElse, "About"]),
            "\(step): other words on screen: \(texts)"
        )
    }

    private func poster(_ a: XCUIApplication, _ title: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", title)).firstMatch
    }

    private func pillText(_ a: XCUIApplication) -> String {
        let p = a.buttons["hw.pill"].firstMatch
        guard p.exists else { return "" }

        return [p.label, (p.value as? String) ?? ""].joined(separator: " ")
    }

    private func shelf(_ a: XCUIApplication, _ seconds: TimeInterval = 60) -> Bool {
        a.tabBars.firstMatch.waitForExistence(timeout: seconds)
    }

    /// The film's page, from its poster on the home.
    private func openFilm(_ a: XCUIApplication) {
        XCTAssertTrue(shelf(a), "no shelf")
        let p = poster(a, film)
        XCTAssertTrue(p.waitForExistence(timeout: 30), "no poster of \(film)")
        p.tap()
        XCTAssertTrue(a.buttons["Play"].waitForExistence(timeout: 30), "the film's page did not open")
        sleep(2)
    }

    private func playerUp(_ a: XCUIApplication) -> Bool {
        !a.tabBars.firstMatch.exists && !a.staticTexts["hw.full.line"].exists && !a.buttons["hw.full.ok"].exists
    }

    // MARK: group AB

    func testAB285Asked() {
        let a = XCUIApplication()
        a.launch()
        let field = a.textFields["hw.name.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "no name card")
        field.tap()
        field.typeText(trialName)
        XCTAssertEqual(field.value as? String, trialName, "the field does not read what was typed")
        a.buttons["hw.name.ask"].tap()
        XCTAssertTrue(a.staticTexts["hw.asked.title"].waitForExistence(timeout: 10), "no asked screen")
        XCTAssertTrue(waitFor(10) { words(a).count == 2 }, "no two words")
        assertAsked(a, 285)
        shot("step-285")
        print("HWSTEP 285 words=\(words(a).joined(separator: " ")) PASS")
    }

    func testAB286Reopen() {
        let a = XCUIApplication()
        a.launch()
        var cardSeen = false
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            if a.textFields["hw.name.field"].exists {
                cardSeen = true
            }
            usleep(100_000)
        }
        XCTAssertFalse(cardSeen, "the name card showed")
        XCTAssertTrue(waitFor(10) { words(a).count == 2 }, "no two words")
        assertAsked(a, 286)
        shot("step-286")
        print("HWSTEP 286 words=\(words(a).joined(separator: " ")) card-seen=\(cardSeen) PASS")
    }

    /// The walk lets the person in by the trial mark's call while this test taps nothing.
    func testAB287LetIn() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitFor(15) { words(a).count == 2 }, "no asked screen")
        assertAsked(a, 287)
        shot("step-287-before")
        print("HWTIME 287 asked-up=\(now)")
        let wait = TimeInterval(env["HW_WAIT"] ?? "") ?? 150
        XCTAssertTrue(shelf(a, wait), "no shelf by itself in \(Int(wait)) s")
        print("HWTIME 287 shelf=\(now)")
        XCTAssertTrue(waitFor(20) { pillText(a).contains("Family: up to PG") }, "the pill reads '\(pillText(a))'")
        let lines = a.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.localizedCaseInsensitiveContains("let in") }
        XCTAssertEqual(lines, [], "a line says what happened")
        shot("step-287")
        print("HWSTEP 287 pill='\(pillText(a))' PASS")
    }

    func testAB288Shelf() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(shelf(a), "no shelf")
        XCTAssertTrue(waitFor(20) { pillText(a).contains("Family: up to PG") }, "the pill reads '\(pillText(a))'")
        let tabs = a.tabBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(Set(tabs), ["Home", "Search", "Media"], "the bar reads \(tabs)")
        XCTAssertTrue(a.buttons["hw.gear"].firstMatch.exists, "no gear")
        XCTAssertTrue(poster(a, film).waitForExistence(timeout: 30), "no poster of \(film)")
        shot("step-288")
        let testTitle = env["HW_TEST_TITLE"] ?? "Hearth Watch test film"
        var seen = poster(a, testTitle).exists
        for _ in 0 ..< 4 where !seen {
            a.swipeUp()
            sleep(1)
            seen = poster(a, testTitle).exists
        }
        XCTAssertFalse(seen, "the test film's poster is in a row")
        XCTAssertEqual(a.textFields.count + a.secureTextFields.count, 0, "a field or sign-in is on screen")
        print("HWSTEP 288 tabs=\(tabs.joined(separator: ",")) test-film-seen=\(seen) PASS")
    }

    func testAB289Play() {
        let a = XCUIApplication()
        a.launch()
        openFilm(a)
        let tapped = Date()
        print("HWTIME 289 play-tapped=\(now)")
        a.buttons["Play"].tap()
        XCTAssertTrue(waitFor(30) { playerUp(a) }, "the player did not come up")
        print("HWTIME 289 player-up=\(now)")
        let getting = a.staticTexts["Getting it ready."].exists
        sleep(15)
        shot("step-289")
        XCTAssertTrue(playerUp(a), "the player went")
        print("HWSTEP 289 player-up-after=\(String(format: "%.1f", Date().timeIntervalSince(tapped))) getting-ready-seen=\(getting) PASS")
        a.terminate()
    }

    func testAB290Reopen() {
        let a = XCUIApplication()
        a.launch()
        let started = Date()
        XCTAssertTrue(poster(a, film).waitForExistence(timeout: 10), "no poster")
        let s = Date().timeIntervalSince(started)
        XCTAssertFalse(a.textFields["hw.name.field"].exists || a.staticTexts["hw.asked.title"].exists, "a card or the calm screen")
        shot("step-290")
        print("HWSTEP 290 poster-after-launch-returned=\(String(format: "%.1f", s)) PASS")
    }

    func testAB291Search() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(shelf(a), "no shelf")
        a.tabBars.firstMatch.buttons["Search"].tap()
        let field = a.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "no search field")
        field.tap()
        let title = env["HW_TEST_TITLE"] ?? "Hearth Watch test film"
        field.typeText(title)
        sleep(5)
        let nothing = text(a, "hw.search.nothing")
        let family = text(a, "hw.search.family")
        XCTAssertEqual(nothing, "Nothing on the shelf for '\(title)'.")
        XCTAssertEqual(family, "Family mode is on. Some films are not shown.")
        XCTAssertFalse(poster(a, title).exists, "the film is listed")
        shot("step-291")
        print("HWSTEP 291 nothing='\(nothing ?? "-")' family='\(family ?? "-")' PASS")
    }

    /// The walk has aged a fresh trial ask past seven days before this test opens the app.
    func testAB292RanOut() {
        let a = XCUIApplication()
        a.launch()
        let field = a.textFields["hw.name.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "no name card")
        XCTAssertEqual(text(a, "hw.name.ranout"), ranOut)
        XCTAssertEqual((field.value as? String) ?? "", "", "the field is not empty")
        shot("step-292")
        field.tap()
        field.typeText(trialName)
        a.buttons["hw.name.ask"].tap()
        XCTAssertTrue(waitFor(15) { words(a).count == 2 }, "no asked screen with two words")
        assertAsked(a, 292)
        shot("step-292-asked")
        print("HWSTEP 292 words=\(words(a).joined(separator: " ")) PASS")
    }

    // MARK: group AF (the walk has the other trial people playing or not, as each step says)

    func testAF320Full() {
        let a = XCUIApplication()
        a.launch()
        openFilm(a)
        print("HWTIME 320 play-tapped=\(now)")
        a.buttons["Play"].tap()
        XCTAssertTrue(a.staticTexts["hw.full.line"].waitForExistence(timeout: 15), "no line about sharing")
        XCTAssertEqual(text(a, "hw.full.line"), full)
        // what is on screen: the cover stands over the film's page, whose elements stay in the tree but take no tap
        let buttons = a.buttons.allElementsBoundByIndex.filter(\.isHittable).map(\.label)
        XCTAssertEqual(buttons, ["OK"], "other buttons on screen: \(buttons)")
        let texts = a.staticTexts.allElementsBoundByIndex.filter(\.isHittable).map(\.label)
        XCTAssertEqual(texts, [full], "other words on screen: \(texts)")
        XCTAssertFalse(a.tabBars.firstMatch.isHittable, "the page shows through")
        sleep(3)
        XCTAssertTrue(a.staticTexts["hw.full.line"].exists, "the line went by itself")
        shot("step-320")
        print("HWSTEP 320 PASS")
        a.buttons["hw.full.ok"].tap()
        XCTAssertTrue(a.buttons["Play"].waitForExistence(timeout: 10), "OK did not go back to the film's page")
        XCTAssertTrue(a.tabBars.firstMatch.exists, "the page is not as it was")
        sleep(3)
        XCTAssertTrue(a.tabBars.firstMatch.exists && !a.staticTexts["hw.full.line"].exists, "something is playing")
        shot("step-321")
        print("HWSTEP 321 PASS")
    }

    /// Steps 322 and 323: Play, and the film plays with no line about sharing (HW_STEP names which).
    func testAF322Plays() {
        let step = env["HW_STEP"] ?? "322"
        let a = XCUIApplication()
        a.launch()
        openFilm(a)
        let tapped = Date()
        a.buttons["Play"].tap()
        var lineSeen = false
        let up = waitFor(30) {
            lineSeen = lineSeen || a.staticTexts["hw.full.line"].exists
            return playerUp(a)
        }
        XCTAssertTrue(up, "the player did not come up")
        print("HWTIME \(step) player-up-after=\(String(format: "%.1f", Date().timeIntervalSince(tapped)))")
        sleep(10)
        lineSeen = lineSeen || a.staticTexts["hw.full.line"].exists
        XCTAssertFalse(lineSeen, "a line about sharing showed")
        XCTAssertTrue(playerUp(a), "the player went")
        shot("step-\(step)")
        print("HWSTEP \(step) line-seen=\(lineSeen) PASS")
        a.terminate()
    }

    /// Step 324: this phone plays; the walk starts a second play and has a third ask for a seat while this one watches on.
    func testAF324Holds() {
        let a = XCUIApplication()
        a.launch()
        openFilm(a)
        a.buttons["Play"].tap()
        XCTAssertTrue(waitFor(30) { playerUp(a) }, "the player did not come up")
        print("HWTIME 324 player-up=\(now)")
        let hold = TimeInterval(env["HW_HOLD"] ?? "") ?? 100
        let end = Date().addingTimeInterval(hold)
        var stopped = false
        var lineSeen = false
        while Date() < end {
            stopped = stopped || !playerUp(a)
            lineSeen = lineSeen || a.staticTexts["hw.full.line"].exists
            usleep(500_000)
        }
        print("HWTIME 324 watched-until=\(now)")
        shot("step-324")
        XCTAssertFalse(stopped, "the player went")
        XCTAssertFalse(lineSeen, "a line showed on this phone")
        print("HWSTEP 324 stopped=\(stopped) line-seen=\(lineSeen) PASS")
        a.terminate()
    }

    // MARK: Done means: taken out while the shelf shows, opened again

    func testGAPShutAndOpen() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(shelf(a), "no shelf")
        print("HWTIME shut shelf-up=\(now)")
        let wait = TimeInterval(env["HW_WAIT"] ?? "") ?? 120
        XCTAssertTrue(a.staticTexts["hw.shut.title"].waitForExistence(timeout: wait), "no not-open line")
        print("HWTIME shut line=\(now)")
        XCTAssertEqual(text(a, "hw.shut.title"), "Hearth Watch isn't open on this phone right now.")
        XCTAssertEqual(text(a, "hw.shut.body"), "Nothing to do. If the house opens it again, it opens by itself.")
        XCTAssertEqual(a.buttons.allElementsBoundByIndex.map(\.label), ["About"])
        XCTAssertEqual(a.textFields.count, 0)
        XCTAssertFalse(a.tabBars.firstMatch.exists)
        shot("gap-shut")
        print("HWSTEP shut PASS")
        XCTAssertTrue(shelf(a, wait), "no shelf after opening again")
        print("HWTIME open shelf=\(now)")
        XCTAssertEqual(a.textFields.count, 0, "something to type")
        shot("gap-open")
        print("HWSTEP open PASS")
    }
}
