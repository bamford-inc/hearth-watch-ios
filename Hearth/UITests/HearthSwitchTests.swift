//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthSwitchTests.swift: walk steps 17 to 28 of USER-SCRIPT.md section 5c, group C, the switch (order
// 2026-11-15-1914-CGK, W8) [via Ultra]. Ours, MPL-2.0. Driven by tools/walk_cgk.sh as the trial person `walk` on
// admin-marked trial simulators, on the trial PIN slot. The trial PIN and a wrong one arrive as HW_PIN and HW_WRONG from
// the walk (made at random on the Mac, held in memory); they are typed on the pad and never printed: a shot shows dots.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> <what>=<epoch>.
//

import ObjectiveC
import XCTest

final class HearthSwitchTests: XCTestCase {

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
    private static let untilFive = "Unfiltered until 05:00"
    private static let notArmed = "Set the house PIN first: the gear in Hearth Watch, then House."
    private static let order = ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
    }

    private var rFilm: String {
        env["HW_RFILM"] ?? "Hansel & Gretel: Witch Hunters"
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

    private func any(_ a: XCUIApplication, _ format: String, _ args: CVarArg...) -> XCUIElement {
        a.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: args)).firstMatch
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func waitPill(_ a: XCUIApplication, _ words: String, _ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if pill(a).exists, pill(a).label == words {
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

    private func onHome(_ a: XCUIApplication, _ title: String) -> Bool {
        any(a, "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", title).exists
    }

    private func waitHome(_ a: XCUIApplication, _ title: String, present: Bool, _ seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if onHome(a, title) == present {
                return true
            }
            usleep(500_000)
        }
        return false
    }

    private func row(_ a: XCUIApplication, _ word: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == %@", word)).firstMatch
    }

    private func line(_ a: XCUIApplication) -> XCUIElement {
        a.staticTexts["hw.switch.line"].firstMatch
    }

    private func waitLine(_ a: XCUIApplication, _ test: (String) -> Bool, _ seconds: TimeInterval) -> String? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if line(a).exists, test(line(a).label) {
                return line(a).label
            }
            usleep(250_000)
        }
        return line(a).exists ? line(a).label : nil
    }

    private func type(_ a: XCUIApplication, _ digits: String) {
        for d in digits {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
        }
    }

    private func openPicker(_ a: XCUIApplication) -> Bool {
        guard pill(a).waitForExistence(timeout: 20) else { return false }

        pill(a).tap()
        return row(a, "Unfiltered").waitForExistence(timeout: 10)
    }

    private func unfilter(_ a: XCUIApplication) -> Bool {
        guard openPicker(a), let pin = env["HW_PIN"], pin.count == 4 else { return false }

        row(a, "Unfiltered").tap()
        guard a.buttons["hw.pad.1"].waitForExistence(timeout: 10) else { return false }

        type(a, pin)
        return waitPill(a, Self.untilFive, 20)
    }

    // MARK: step 17, before the trial PIN is set

    func testC17NotArmed() {
        let a = launch()
        // order CIT: the sentence says "the gear", so the control at the top right must draw a gear (HearthGearTests)
        let gear = HearthGearRead.read(a)
        print("HWVALUE gear='\(gear.summary)'")
        let before = pill(a).exists ? pill(a).label : "-"
        guard openPicker(a) else {
            step(17, false, "the picker did not open; pill '\(before)'")
            return
        }

        row(a, "Up to PG-13").tap()
        let said = waitLine(a, { $0 == Self.notArmed }, 10) ?? "-"
        let padUp = a.buttons["hw.pad.1"].exists
        shot("step-17")
        a.swipeDown(velocity: .fast)
        sleep(2)
        let after = pill(a).exists ? pill(a).label : "-"
        step(
            17,
            said == Self.notArmed && before == after && !padUp && gear.isGear,
            "line '\(said)'; pill before '\(before)', after '\(after)'; pad shown \(padUp); gear \(gear.isGear)"
        )
    }

    // MARK: steps 18 to 21, with the trial PIN set

    func testC18to21() {
        let a = launch()
        let p18 = waitPill(a, Self.family, 30)
        _ = waitHome(a, film, present: true, 30)
        let rAbsent = !onHome(a, rFilm)
        shot("step-18")
        step(18, p18 && rAbsent, "pill '\(pill(a).label)'; the R film on the home: \(!rAbsent)")

        guard openPicker(a) else {
            step(19, false, "the picker did not open")
            return
        }

        let rows = a.buttons
            .matching(identifier: "hw.picker.row")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
        let ticked = a.buttons
            .matching(identifier: "hw.picker.row")
            .allElementsBoundByIndex
            .filter { $0.value as? String == "ticked" }
            .map(\.label)
        shot("step-19")
        step(19, rows == Self.order && ticked == ["Up to PG"], "lines \(rows); tick on \(ticked)")

        row(a, "Unfiltered").tap()
        let pad = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
        let dots = a.descendants(matching: .any)["hw.pad.dots"].firstMatch
        let reach = a.staticTexts["hw.pad.reach"].firstMatch
        let reachText = reach.exists ? reach.label : "-"
        let behind = pill(a).exists ? pill(a).label : "-"
        shot("step-20")
        step(
            20,
            pad && dots.exists && reachText == "This changes every screen signed in as Walk, the TV included."
                && behind == Self.family,
            "pad \(pad), dots \(dots.exists ? (dots.value as? String ?? "?") : "none"); line '\(reachText)'; pill behind '\(behind)'"
        )

        guard let pin = env["HW_PIN"], pin.count == 4 else {
            step(21, false, "no trial PIN handed to the test")
            return
        }

        type(a, pin)
        let p21 = waitPill(a, Self.untilFive, 20)
        print("HWTIME 21 unfiltered-at=\(now)")
        let rHere = waitHome(a, rFilm, present: true, 40)
        shot("step-21")
        step(21, p21 && rHere, "pill '\(pill(a).label)'; the R film '\(rFilm)' on the shelf: \(rHere)")
    }

    // MARK: step 22, the second device: open before step 21, never touched

    func testC22SecondDevice() {
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        print("HWTIME 22 family-seen=\(now) (\(fam))")
        let turned = waitPill(a, Self.untilFive, 300)
        print("HWTIME 22 unfiltered-seen=\(now) (\(turned))")
        shot("step-22")
        step(22, fam && turned, "first read '\(fam ? Self.family : "-")', then '\(pill(a).label)' with no tap")
    }

    // MARK: steps 23 to 25, back to Family; the R film by its title and by its link

    func testC23to25() {
        let a = launch()
        let start = waitPill(a, Self.untilFive, 30)
        _ = waitHome(a, rFilm, present: true, 30)
        guard openPicker(a) else {
            step(23, false, "the picker did not open (start '\(pill(a).label)')")
            return
        }

        row(a, "Up to PG").tap()
        var padSeen = false
        let end = Date().addingTimeInterval(15)
        while Date() < end, !(pill(a).exists && pill(a).label == Self.family) {
            padSeen = padSeen || a.buttons["hw.pad.1"].exists
            usleep(200_000)
        }
        padSeen = padSeen || a.buttons["hw.pad.1"].exists
        let p23 = waitPill(a, Self.family, 5)
        let gone = waitHome(a, rFilm, present: false, 30)
        _ = waitHome(a, film, present: true, 30)
        shot("step-23")
        step(
            23,
            start && p23 && !padSeen && gone,
            "from '\(Self.untilFive)' (\(start)); pill '\(pill(a).label)'; PIN pad shown \(padSeen); the R film gone \(gone)"
        )

        // 24: search the R film's full title
        let tab = a.tabBars.buttons["Search"].firstMatch.exists ? a.tabBars.buttons["Search"].firstMatch : a.buttons["Search"].firstMatch
        tab.tap()
        sleep(1)
        tab.tap()
        var field = a.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) {
            a.windows
                .firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            field = a.searchFields.firstMatch
            _ = field.waitForExistence(timeout: 5)
        }
        field.tap()
        field.typeText(rFilm)
        let nothing = a.staticTexts["hw.search.nothing"].firstMatch
        _ = nothing.waitForExistence(timeout: 15)
        sleep(2)
        let said = nothing.exists ? nothing.label : "-"
        let famLine = a.staticTexts["hw.search.family"].firstMatch
        let famText = famLine.exists ? famLine.label : "-"
        // the film is not listed: no poster or button carries its title (the field and the sentence hold the words)
        let listed = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Witch Hunters")).count
            + a.images.matching(NSPredicate(format: "label CONTAINS[c] %@", "Witch Hunters")).count
        shot("step-24")
        step(
            24,
            said == "Nothing on the shelf for '\(rFilm)'." && famText == "Family mode is on. Some films are not shown." && listed == 0,
            "'\(said)' / '\(famText)'; posters or buttons naming it: \(listed)"
        )

        // 25: the film's page by the app's own link, as an old card would open it (from the home)
        let cancel = a.buttons["Cancel"].firstMatch
        if cancel.exists {
            cancel.tap()
        }
        let home = a.tabBars.buttons.element(boundBy: 0)
        if home.exists {
            home.tap()
        }
        sleep(1)
        guard let id = env["HW_RFILM_ID"], let url = URL(string: "hearthwatch://item/\(id)") else {
            step(25, false, "no film id handed to the test")
            return
        }

        a.open(url)
        let sentence = a.staticTexts["hw.link.family"].firstMatch
        let shown = sentence.waitForExistence(timeout: 20)
        sleep(2)
        let titled = any(a, "label CONTAINS[c] %@", "Witch Hunters").exists
        let play = a.buttons["Play"].exists
        shot("step-25")
        step(
            25,
            shown && sentence.label == "This one is not on the shelf in Family mode." && !titled && !play,
            "'\(shown ? sentence.label : "-")'; its title anywhere \(titled); Play \(play)"
        )
    }

    // MARK: step 25's bar (order CKB): the hidden page's bar holds the back control and no word; an allowed film's page

    // opened the same way keeps its title. HW_LAYOUT (iphone or ipad) names the shots.

    private func barRead(_ a: XCUIApplication) -> (words: [String], ids: [String], buttons: Int) {
        var words: [String] = []
        var ids: [String] = []
        var buttons = 0
        for bar in a.navigationBars.allElementsBoundByIndex where bar.exists && bar.frame.height > 0 {
            ids.append(bar.identifier)
            words += bar.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
            buttons += bar.buttons.count
        }
        return (words, ids, buttons)
    }

    func testC25Bar() {
        let layout = env["HW_LAYOUT"] ?? "iphone"
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        guard let id = env["HW_RFILM_ID"], let url = URL(string: "hearthwatch://item/\(id)") else {
            step(25, false, "no film id handed to the test")
            return
        }

        a.open(url)
        let sentence = a.staticTexts["hw.link.family"].firstMatch
        let shown = sentence.waitForExistence(timeout: 20)
        sleep(2)
        let titled = any(a, "label CONTAINS[c] %@", "Witch Hunters").exists
        let poster = a.images.matching(NSPredicate(format: "label CONTAINS[c] %@", "Witch Hunters")).count
        let play = a.buttons["Play"].exists
        let bar = barRead(a)
        let unknown = any(a, "label ==[c] %@", "Unknown").exists
        shot("step-25-\(layout)")
        step(
            25,
            fam && shown && sentence.label == "This one is not on the shelf in Family mode." && !titled && poster == 0 && !play
                && bar.words.isEmpty && !unknown && bar.buttons >= 1,
            "\(layout): pill Family \(fam); '\(shown ? sentence.label : "-")'; its title anywhere \(titled); posters \(poster); Play \(play); "
                + "bar words \(bar.words) (bar ids \(bar.ids)); 'Unknown' anywhere \(unknown); bar buttons \(bar.buttons)"
        )

        // an allowed film by its link: its page as before, its title in place
        a.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(2)
        guard let fid = env["HW_FILM_ID"], let furl = URL(string: "hearthwatch://item/\(fid)") else {
            print("HWSTEP 25-allowed FAIL (no allowed film id handed to the test)")
            return
        }

        a.open(furl)
        let playOK = a.buttons["Play"].firstMatch.waitForExistence(timeout: 30)
        sleep(3)
        let named = any(a, "label ==[c] %@", film).exists
        let fbar = barRead(a)
        let hidden = a.staticTexts["hw.link.family"].exists
        shot("allowed-\(layout)")
        print(
            "HWSTEP 25-allowed \(playOK && named && !hidden ? "PASS" : "FAIL") (\(layout): '\(film)' on the page \(named); Play \(playOK); "
                + "the hidden sentence \(hidden); bar words \(fbar.words) (bar ids \(fbar.ids)))"
        )
    }

    // MARK: step 26, the return time passes

    func testC26Return() {
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        let unf = unfilter(a)
        print("HWTIME 26 unfiltered-at=\(now) (\(fam) \(unf))")
        let back = waitPill(a, Self.family, 240)
        print("HWTIME 26 family-at=\(now) (\(back))")
        shot("step-26")
        step(26, fam && unf && back, "Unfiltered by the pad \(unf); then '\(pill(a).label)' with no tap (the walk times it)")
    }

    // MARK: steps 27 and 28, wrong PINs

    func testC27to28() {
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        guard openPicker(a), let wrong = env["HW_WRONG"], wrong.count == 4 else {
            step(27, false, "the picker did not open or no wrong PIN handed")
            return
        }

        row(a, "Unfiltered").tap()
        _ = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
        type(a, wrong)
        let first = waitLine(a, { $0.hasPrefix("Wrong PIN.") }, 15) ?? "-"
        let behind = pill(a).exists ? pill(a).label : "-"
        shot("step-27")
        step(27, fam && first == "Wrong PIN. 4 tries left." && behind == Self.family, "'\(first)'; pill '\(behind)'")

        var said = first
        for n in 0 ..< 4 {
            let prev = said
            type(a, wrong)
            said = waitLine(a, { $0 != prev }, 15) ?? "-"
            print("HWTIME 28 try=\(n + 2) said='\(said)'")
        }
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        f.amSymbol = "AM"
        f.pmSymbol = "PM"
        let hourOn = Date().addingTimeInterval(3600)
        let near = [-60.0, 0, 60].map { f.string(from: hourOn.addingTimeInterval($0)) }
        let timeOK = near.contains { said == "Too many wrong PINs. This phone can try again at \($0). Family mode stays on." }
        a.buttons["hw.pad.1"].firstMatch.tap()
        a.buttons["hw.pad.2"].firstMatch.tap()
        sleep(1)
        let dots = a.descendants(matching: .any)["hw.pad.dots"].firstMatch
        let count = dots.exists ? (dots.value as? String ?? "?") : "none"
        let enabled = a.buttons["hw.pad.1"].isEnabled
        let still = pill(a).exists ? pill(a).label : "-"
        shot("step-28")
        step(
            28,
            timeOK && count == "0 of 4" && !enabled && still == Self.family,
            "'\(said)'; an hour on \(timeOK); after two more taps the dots read '\(count)', keys enabled \(enabled); pill '\(still)'"
        )
    }
}
