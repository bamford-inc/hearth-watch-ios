//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import ObjectiveC
import XCTest

final class HearthWalkTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    /// The borrowed home never goes idle for XCUITest (it waited over five minutes on 2026-11-15), so the test runner's
    /// wait for quiescence is skipped; every check below waits for its own element instead.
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
        continueAfterFailure = false
        _ = Self.skipQuiescence
    }

    // MARK: helpers

    private func app() -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments += ["-hwProofWhoami"]
        if env["HW_SEED_AT_HOME"] == "1" {
            a.launchArguments += ["-hwSeedAtHome"] // order DUM: the seed as on the house's Wi-Fi (Debug only)
        }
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

    /// The borrowed home under its tab bar: the shelf.
    private func waitForShelf(_ a: XCUIApplication, _ seconds: TimeInterval = 60) -> Bool {
        guard a.tabBars.firstMatch.waitForExistence(timeout: seconds) else { return false }

        // the first row drawn (a soft wait for the shot; how fast is step 3's, a later order's)
        _ = a.staticTexts["Recently Added"].waitForExistence(timeout: 15)
        sleep(2)
        return true
    }

    private func assertNothingAsked(_ a: XCUIApplication) {
        XCTAssertFalse(a.textFields["hw.code.field"].exists, "the code card is on screen")
        XCTAssertFalse(a.textFields["hw.name.field"].exists, "the name card is on screen") // order GAO
        XCTAssertEqual(a.secureTextFields.count, 0, "a password field is on screen")
        XCTAssertFalse(a.staticTexts["hw.notopen.title"].exists, "the calm screen is on screen")
    }

    /// Order GAO: a phone the house does not know opens on the name card; steps 58 to 60 are walked with the tap on
    /// "I have a household code" first (script 5h, the code card from the build that holds group AA).
    private func codeCard(_ a: XCUIApplication) -> XCUIElement {
        let field = a.textFields["hw.code.field"]
        let haveCode = a.buttons["hw.name.code"]
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, !field.exists, !haveCode.exists {
            usleep(200_000)
        }
        if haveCode.exists {
            XCTAssertEqual(haveCode.label, "I have a household code")
            haveCode.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 30), "no code card")
        return field
    }

    // MARK: group A, steps 2 then 1

    func testA2FirstOpenWithHearthAndHome() {
        let a = app()
        a.launch()
        let open = waitForShelf(a)
        if !open {
            shot("step-02-not-open") // order DUM: the screen the seed left, when it is not the shelf
        }
        XCTAssertTrue(open, "the shelf did not open")
        assertNothingAsked(a)
        shot("step-02")
        print("HWSTEP 2 PASS")
    }

    func testA1IconOpensTheShelf() {
        let a = app()
        a.terminate()
        a.launch()
        XCTAssertTrue(waitForShelf(a, 30), "the shelf is not the first screen")
        assertNothingAsked(a)
        shot("step-01")
        print("HWSTEP 1 PASS")
    }

    // MARK: group H and step 8

    func testH58CodeCard() {
        let a = app()
        a.launch()
        let field = codeCard(a)
        XCTAssertEqual(a.staticTexts["hw.code.title"].label, "Type your household code.")
        XCTAssertEqual(a.staticTexts["hw.code.help"].label, "Ask Alfred for one. A code works once.")
        XCTAssertEqual(a.textFields.count, 1, "more than one field")
        XCTAssertEqual(a.secureTextFields.count, 0, "a password field is on screen")
        shot("step-58")
        print("HWSTEP 58 PASS")
    }

    func testH59aTypeCodeNotOpenYet() throws {
        let code = try XCTUnwrap(env["HW_CODE"], "no HW_CODE given")
        let a = app()
        a.launch()
        let field = codeCard(a)
        field.tap()
        field.typeText(code)
        let title = a.staticTexts["hw.notopen.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 40), "the calm screen did not come")
        XCTAssertEqual(title.label, "Hearth Watch isn't open on this phone yet.")
        XCTAssertEqual(
            a.staticTexts["hw.notopen.body"].label,
            "Nothing to set up. It opens by itself when the house turns it on."
        )
        XCTAssertEqual(a.textFields.count, 0, "a field is on the calm screen")
        XCTAssertEqual(a.buttons.count, 0, "a button is on the calm screen")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "a shelf is on the calm screen")
        shot("step-08")
        print("HWSTEP 8 PASS")
    }

    func testH59bShelfAndNothingAskedOnReopen() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForShelf(a), "the shelf did not open")
        assertNothingAsked(a)
        a.terminate()
        a.launch()
        XCTAssertTrue(waitForShelf(a, 30), "the shelf did not open again")
        assertNothingAsked(a)
        shot("step-59")
        print("HWSTEP 59 PASS")
    }

    /// The used code of step 59 when HW_CODE carries it, else a made-up wrong one (the script allows either).
    func testH60UsedCode() {
        let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        let given = env["HW_CODE"] ?? ""
        let code = given.count >= 8 ? given : String((0 ..< 8).map { _ in alphabet.randomElement()! })
        let a = app()
        a.launch()
        let field = codeCard(a)
        field.tap()
        field.typeText(code)
        let refusal = a.staticTexts["hw.code.refusal"]
        XCTAssertTrue(refusal.waitForExistence(timeout: 30), "no refusal line")
        XCTAssertEqual(refusal.label, "That code didn't work. A code works once. Ask Alfred for a new one.")
        XCTAssertTrue(a.textFields["hw.code.field"].exists, "the field went")
        XCTAssertEqual(a.staticTexts["hw.code.title"].label, "Type your household code.")
        XCTAssertFalse(a.tabBars.firstMatch.exists, "a shelf opened")
        shot("step-60")
        print("HWSTEP 60 PASS")
    }
}
