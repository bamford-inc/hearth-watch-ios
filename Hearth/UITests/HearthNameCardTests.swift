//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import XCTest

/// Order GAO [via Engineer]: script section 5h group AA, steps 278 to 284, the name card on a phone the house does not
/// know, walked as the trial person outside the house (`walkout`) on a fresh simulator by tools/walk_gao.sh, which puts
/// the fixtures in place (nothing connected: -hwUnreachable; the house taking no more asks: three trial asks from the
/// same place first) and removes every trial ask after.
final class HearthNameCardTests: XCTestCase {

    private let trialName = "walkout"
    private let title = "A name for your profile"
    private let help = "The name the family knows you by."
    private let button = "Ask to come in"
    private let haveCode = "I have a household code"
    private let about = "About"

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: helpers

    private func app(_ extra: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments += extra
        return a
    }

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

    @discardableResult
    private func nameCard(_ a: XCUIApplication) -> XCUIElement {
        let field = a.textFields["hw.name.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 30), "no name card")
        return field
    }

    /// Types a name into the field and checks it reads as typed before anything is sent (a trial ask must carry the
    /// trial name exactly, or the walk's clean-up could not find it).
    private func type(_ text: String, into field: XCUIElement) {
        field.tap()
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text, "the field does not read what was typed")
    }

    private func assertCardUp(_ a: XCUIApplication, keeping text: String) {
        XCTAssertEqual(a.staticTexts["hw.name.title"].label, title, "the card went")
        XCTAssertEqual(a.textFields["hw.name.field"].value as? String, text, "the field did not keep the name")
        XCTAssertEqual(a.textFields.count, 1, "more than one field")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "a shelf is on screen")
        XCTAssertFalse(a.staticTexts["hw.asked.title"].exists, "the asked screen came")
    }

    /// The one sentence under the field after a tap, and nothing else on the card changed.
    private func refusal(_ a: XCUIApplication, _ expected: String) {
        let line = a.staticTexts["hw.name.refusal"]
        XCTAssertTrue(line.waitForExistence(timeout: 30), "no sentence under the field")
        XCTAssertEqual(line.label, expected)
        XCTAssertFalse(a.staticTexts["hw.name.help"].exists, "two sentences under the field")
    }

    // MARK: group AA

    func testAA278NameCard() {
        let a = app()
        a.launch()
        let field = nameCard(a)
        XCTAssertEqual(a.staticTexts["hw.name.title"].label, title)
        XCTAssertEqual(a.staticTexts["hw.name.help"].label, help)
        let ask = a.buttons["hw.name.ask"]
        XCTAssertEqual(ask.label, button)
        XCTAssertFalse(ask.isEnabled, "the button is not greyed with the field empty")
        XCTAssertEqual(a.textFields.count, 1, "more than one field")
        XCTAssertEqual(a.secureTextFields.count, 0, "a password field is on screen")
        XCTAssertFalse(a.textFields["hw.code.field"].exists, "a code field is on screen")
        XCTAssertEqual((field.value as? String) ?? "", "", "the field is not empty")
        shot("step-278")
        print("HWSTEP 278 PASS")
    }

    func testAA279QuietLines() {
        let a = app()
        a.launch()
        nameCard(a)
        XCTAssertEqual(a.buttons["hw.name.code"].label, haveCode)
        XCTAssertEqual(a.buttons["hw.name.about"].label, about)
        XCTAssertTrue(a.buttons["hw.name.code"].isHittable && a.buttons["hw.name.about"].isHittable, "a quiet line takes no tap")
        let allowedTexts: Set = [title, help, button, haveCode, about]
        let texts = a.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = a.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(Set(texts).isSubset(of: allowedTexts), "other words on screen: \(texts)")
        XCTAssertEqual(Set(buttons), [button, haveCode, about], "other buttons on screen: \(buttons)")
        XCTAssertEqual(a.images.count, 0, "a picture is on screen")
        XCTAssertEqual(a.cells.count, 0, "a row is on screen")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "a shelf is behind the card")
        shot("step-279")
        print("HWSTEP 279 PASS")
    }

    func testAA280NameWithADigit() {
        let a = app()
        a.launch()
        let field = nameCard(a)
        let typed = "walk3r"
        type(typed, into: field)
        XCTAssertTrue(a.buttons["hw.name.ask"].isEnabled, "the button stayed greyed with letters in the field")
        a.buttons["hw.name.ask"].tap()
        refusal(a, "Use letters and spaces, 24 at most.")
        assertCardUp(a, keeping: typed)
        shot("step-280")
        print("HWSTEP 280 PASS")
    }

    func testAA281NothingConnected() {
        let a = app(["-hwUnreachable"])
        a.launch()
        let field = nameCard(a)
        type(trialName, into: field)
        a.buttons["hw.name.ask"].tap()
        refusal(a, "Can't reach the house. Try again in a little while.")
        assertCardUp(a, keeping: trialName)
        XCTAssertEqual(a.buttons.allElementsBoundByIndex.map(\.label).sorted(), [about, button, haveCode].sorted(), "the screen changed")
        shot("step-281")
        print("HWSTEP 281 PASS")
    }

    func testAA282HouseTakesNoMore() {
        let a = app()
        a.launch()
        let field = nameCard(a)
        type(trialName, into: field)
        a.buttons["hw.name.ask"].tap()
        refusal(a, "The house can't take another name right now. Try again tomorrow.")
        assertCardUp(a, keeping: trialName)
        shot("step-282")
        print("HWSTEP 282 PASS")
    }

    func testAA283CodeCardAndBack() {
        let a = app()
        a.launch()
        nameCard(a)
        a.buttons["hw.name.code"].tap()
        let code = a.textFields["hw.code.field"]
        XCTAssertTrue(code.waitForExistence(timeout: 10), "no code card")
        XCTAssertEqual(a.staticTexts["hw.code.title"].label, "Type your household code.")
        XCTAssertEqual(a.staticTexts["hw.code.help"].label, "Ask Alfred for one. A code works once.")
        XCTAssertEqual(a.textFields.count, 1, "more than one field on the code card")
        XCTAssertFalse(a.textFields["hw.name.field"].exists, "the name field is on the code card")
        shot("step-283-code")
        let back = a.buttons["hw.code.back"]
        XCTAssertTrue(back.exists, "no way back")
        back.tap()
        nameCard(a)
        XCTAssertEqual(a.staticTexts["hw.name.title"].label, title)
        XCTAssertFalse(a.textFields["hw.code.field"].exists, "the code card stayed")
        shot("step-283")
        print("HWSTEP 283 PASS")
    }

    func testAA284Ask() {
        let a = app()
        a.launch()
        let field = nameCard(a)
        type(trialName, into: field)
        let tapped = Date()
        a.buttons["hw.name.ask"].tap()
        let asked = a.staticTexts["hw.asked.title"]
        var shelfSeen = false
        while !asked.exists, Date().timeIntervalSince(tapped) < 10 {
            if a.tabBars.firstMatch.exists || a.staticTexts["Recently Added"].exists {
                shelfSeen = true
            }
            usleep(100_000)
        }
        let seconds = Date().timeIntervalSince(tapped)
        print(String(format: "HWSTEP 284 asked after %.1f s", seconds))
        XCTAssertTrue(asked.exists, "the asked screen did not come")
        XCTAssertLessThanOrEqual(seconds, 5, "the asked screen came after 5 s")
        XCTAssertEqual(asked.label, "The house has been asked.")
        XCTAssertFalse(shelfSeen, "a shelf showed")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "a shelf is on screen")
        XCTAssertEqual(a.textFields.count, 0, "a field is on the asked screen")
        XCTAssertEqual(a.images.count, 0, "a picture is on the asked screen")
        shot("step-284")
        print("HWSTEP 284 PASS")
    }
}
