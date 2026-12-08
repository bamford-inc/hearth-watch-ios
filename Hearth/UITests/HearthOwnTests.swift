//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthOwnTests.swift: walk steps 303 to 312 (script section 5h group AD, the person's own page and
// level), order GAR (Hearth Watch G12, 2026-12-07) [via Ultra]. Ours, MPL-2.0. Driven by tools/walk_gar.sh. Every case
// runs as `walkout`, the trial person outside the house, let in at Up to PG-13, on its own simulator; step 307's tap on
// the trial admin device is HearthPeopleTests.testAELevel, run by the walk between 307a and 307b here.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWVALUE <what>='<words>', HWTREE <screen> PIN=<n> House=<n>
// Unfiltered=<n> (hits in the screen's view tree, every label, value and identifier).
//

import ObjectiveC
import XCTest

final class HearthOwnTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private var who: String {
        env["HW_NAME"] ?? "walkout"
    }

    /// The short film of 5g (rated PG), its title as the walk laid it.
    private var short: String {
        env["HW_SHORT"] ?? "-"
    }

    private let moon = "A Trip to the Moon"
    private static let line304 = "The highest level here was set when you were let in."
    private static let title311 = "Delete your profile?"
    private static let body311 = "Your profile, what you have watched and your places in films are removed for good."
    private static let top308 = "These rows change what plays inside a film. They do not change which films are on the shelf."
    private static let keys = ["language", "violence", "gore", "sexual", "nudity", "drugs"]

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

    // MARK: helpers

    private func shot(_ n: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(n + ".png"))
        }
    }

    private func step(_ n: String, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func value(_ what: String, _ words: String) {
        print("HWVALUE \(what)='\(words)'")
    }

    /// The three words searched in the screen's whole view tree (labels, values, identifiers), counted.
    private func tree(_ a: XCUIApplication, _ screen: String) {
        let t = a.debugDescription
        func n(_ w: String) -> Int {
            t.components(separatedBy: w).count - 1
        }
        print("HWTREE \(screen) PIN=\(n("PIN")) House=\(n("House")) Unfiltered=\(n("Unfiltered"))")
        if let dir = env["HW_SHOTS"] {
            try? t.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tree-" + screen + ".txt"), atomically: true, encoding: .utf8)
        }
    }

    private func el(_ a: XCUIApplication, _ id: String) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func label(_ a: XCUIApplication, _ id: String) -> String {
        let e = el(a, id)
        return e.exists ? e.label : "-"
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

    private func padSeen(_ a: XCUIApplication) -> Bool {
        el(a, "hw.pad.dots").exists || a.buttons["hw.pad.1"].exists || el(a, "hw.filters.pad").exists
    }

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = []
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        return a
    }

    private func pillText(_ a: XCUIApplication) -> String {
        let p = a.buttons["hw.pill"].firstMatch
        return p.exists ? p.label : ""
    }

    private func poster(_ a: XCUIApplication, _ title: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", title)).firstMatch
    }

    /// The gear, then (with `own`) My profile. The Settings page's tree is searched once on the way.
    @discardableResult
    private func openOwn(_ a: XCUIApplication, own: Bool = true, treeAs: String? = nil) -> Bool {
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 30) else { return false }

        gear.tap()
        guard el(a, "hw.settings.own").waitForExistence(timeout: 15) else { return false }

        if let treeAs {
            sleep(1)
            tree(a, treeAs)
            shot(treeAs)
        }
        guard own else { return true }

        el(a, "hw.settings.own").tap()
        return el(a, "hw.own.name").waitForExistence(timeout: 15)
    }

    private func openLevels(_ a: XCUIApplication) -> Bool {
        guard openOwn(a) else { return false }

        el(a, "hw.own.level").tap()
        return el(a, "hw.own.levels.line").waitForExistence(timeout: 15)
    }

    private func levelRows(_ a: XCUIApplication) -> [String] {
        a.buttons
            .matching(identifier: "hw.own.levels.row")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func tick(_ a: XCUIApplication) -> String {
        a.buttons
            .matching(identifier: "hw.own.levels.row")
            .allElementsBoundByIndex
            .first { ($0.value as? String) == "ticked" }?
            .label ?? "none"
    }

    private func closeSettings(_ a: XCUIApplication) {
        for _ in 0 ..< 4 {
            let close = a.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "close", "Done"])).firstMatch
            if close.exists {
                close.tap()
                sleep(1)
                return
            }
            let back = a.navigationBars.buttons.element(boundBy: 0)
            guard back.exists else { return }

            back.tap()
            sleep(1)
        }
    }

    /// The shelf's titles: every poster's label drawn on the home, scrolled to the end and back.
    private func shelfTitles(_ a: XCUIApplication) -> Set<String> {
        var seen = Set<String>()
        for _ in 0 ..< 4 {
            // one snapshot of the tree, read whole: a poster button read one by one can go while the home redraws
            // ("Failed to get matching snapshot", the rerun of order GAR, 2026-12-07)
            if let tree = try? a.snapshot() {
                posters(tree, into: &seen)
            }
            a.swipeUp(velocity: .slow)
            usleep(400_000)
        }
        for _ in 0 ..< 4 {
            a.swipeDown(velocity: .fast)
        }
        return seen
    }

    private func posters(_ e: XCUIElementSnapshot, into seen: inout Set<String>) {
        if e.elementType == .button, e.frame.height > 80, !e.label.isEmpty {
            seen.insert(e.label)
        }
        for c in e.children {
            posters(c, into: &seen)
        }
    }

    private func pick(_ a: XCUIApplication, _ word: String) {
        a.buttons.matching(identifier: "hw.own.levels.row").matching(NSPredicate(format: "label == %@", word)).firstMatch.tap()
    }

    // MARK: group AD

    /// 303: the gear and My profile: the name, the four rows, Level at Up to PG-13; nothing of House behind the gear.
    func testAD303Page() {
        let a = launch()
        sleep(3)
        tree(a, "shelf")
        shot("shelf-303")
        guard openOwn(a, treeAs: "settings") else { return step("303", false, "no My profile behind the gear") }

        sleep(1)
        let name = label(a, "hw.own.name")
        let rows = ["hw.own.level.name", "hw.own.filters.name", "hw.own.about.name", "hw.own.delete.name"].map { label(a, $0) }
        let lvl = label(a, "hw.own.level.value")
        let house = el(a, "hw.settings.house").exists || el(a, "hw.house.level").exists
        tree(a, "own")
        shot("step-303")
        let ok = name == who && rows == ["Level", "Filters", "About", "Delete my profile"] && lvl == "Up to PG-13" && !house
        step("303", ok, "head '\(name)'; rows \(rows); Level reads '\(lvl)'; a House row \(house)")
    }

    /// 304: Level: three lines, the tick on Up to PG-13, the line under them.
    func testAD304Levels() {
        let a = launch()
        guard openLevels(a) else { return step("304", false, "no Level page") }

        sleep(1)
        let rows = levelRows(a)
        let t = tick(a)
        let line = label(a, "hw.own.levels.line")
        tree(a, "levels")
        shot("step-304")
        let ok = rows == ["Little kids", "Up to PG", "Up to PG-13"] && t == "Up to PG-13" && line == Self.line304
        step("304", ok, "lines \(rows), tick on \(t); '\(line)'")
        // the pill's sheet lists the same levels (line 68)
        closeSettings(a)
        a.buttons["hw.pill"].firstMatch.tap()
        sleep(2)
        let pillRows = a.buttons
            .matching(identifier: "hw.picker.row")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
        let pillLine = label(a, "hw.picker.own.line")
        let pad = padSeen(a)
        tree(a, "pill-sheet")
        shot("step-304-pill")
        step(
            "304-pill",
            pillRows == rows && pillLine == Self.line304 && !pad,
            "the pill's sheet lists \(pillRows); '\(pillLine)'; PIN pad \(pad)"
        )
    }

    /// 305: Little kids, back to the shelf: the pill reads it, the short film gone, A Trip to the Moon still there.
    func testAD305Little() {
        let a = launch()
        let before = shelfTitles(a)
        value("shelf-before-305", "\(before.count)")
        guard openLevels(a) else { return step("305", false, "no Level page") }

        pick(a, "Little kids")
        var pad = false
        let moved = waitFor(15) {
            pad = pad || padSeen(a)
            return tick(a) == "Little kids"
        }
        closeSettings(a)
        _ = waitFor(10) { pillText(a) == "Family: little kids" }
        sleep(4)
        pad = pad || padSeen(a)
        let pill = pillText(a)
        let after = shelfTitles(a)
        let shortSeen = after.contains { $0.localizedCaseInsensitiveContains(short) }
        let moonSeen = after.contains { $0.localizedCaseInsensitiveContains(moon) }
        value("shelf-after-305", "\(after.count)")
        tree(a, "shelf-305")
        shot("step-305")
        step(
            "305",
            moved && pill == "Family: little kids" && !shortSeen && moonSeen && !pad,
            "tick moved \(moved); pill '\(pill)'; the short film on the shelf \(shortSeen); A Trip to the Moon \(moonSeen); PIN pad \(pad); titles \(before.count) then \(after.count)"
        )
    }

    /// 306: closed and opened: the tick still on Little kids; up to Up to PG-13 with no PIN pad; the short film back.
    func testAD306Up() {
        let a = launch()
        guard openLevels(a) else { return step("306", false, "no Level page") }

        sleep(1)
        let kept = tick(a)
        shot("step-306-kept")
        pick(a, "Up to PG-13")
        var pad = false
        let moved = waitFor(15) {
            pad = pad || padSeen(a)
            return tick(a) == "Up to PG-13"
        }
        a.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(2)
        let row = label(a, "hw.own.level.value")
        shot("step-306")
        closeSettings(a)
        sleep(4)
        pad = pad || padSeen(a)
        let after = shelfTitles(a)
        let shortSeen = after.contains { $0.localizedCaseInsensitiveContains(short) }
        value("shelf-after-306", "\(after.count)")
        step(
            "306",
            kept == "Little kids" && moved && row == "Up to PG-13" && !pad && shortSeen,
            "tick after the reopen on \(kept); moved \(moved); the row reads '\(row)'; PIN pad \(pad); the short film back \(shortSeen); titles \(after.count)"
        )
    }

    /// 307, the family member's half after the owner moved them to Up to PG: the pill and the list.
    func testAD307After() {
        let a = launch()
        _ = waitFor(20) { pillText(a) == "Family: up to PG" }
        let pill = pillText(a)
        guard openLevels(a) else { return step("307", false, "no Level page; pill '\(pill)'") }

        sleep(1)
        let rows = levelRows(a)
        let said = a.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.localizedCaseInsensitiveContains("changed") }
        tree(a, "levels-307")
        shot("step-307")
        step(
            "307",
            pill == "Family: up to PG" && rows == ["Little kids", "Up to PG"] && said.isEmpty,
            "pill '\(pill)'; Level lists \(rows); a line saying it changed: \(said)"
        )
    }

    /// 308 and 309: Filters from My profile, six rows at Some (the Family set at Up to PG-13, A0561);
    /// Language to Off with nothing asked.
    func testAD308Filters() {
        let a = launch()
        guard openOwn(a) else { return step("308", false, "no My profile") }

        el(a, "hw.own.filters").tap()
        let up = el(a, "hw.filters.row.drugs").waitForExistence(timeout: 20)
        sleep(1)
        let top = label(a, "hw.filters.top")
        let clean = label(a, "hw.filters.cleanto.name")
        let pos = Self.keys.map { label(a, "hw.filters.pos.\($0)") }
        let forRow = el(a, "hw.filters.for").exists
        let words = a.staticTexts.allElementsBoundByIndex.contains { $0.label == "Words" }
        let note = label(a, "hw.filters.note")
        tree(a, "filters")
        shot("step-308")
        step(
            "308",
            up && top == Self.top308 && clean == "Clean to" && pos.allSatisfy { $0 == "Some" } && !forRow && !words,
            "the page up \(up); top '\(top)'; '\(clean)'; rows \(pos); For \(forRow); Words \(words); note '\(note)'"
        )
        guard up else { return step("309", false, "no Filters rows (note '\(note)')") }

        el(a, "hw.filters.row.language").tap()
        _ = el(a, "hw.filters.sheet.title").waitForExistence(timeout: 10)
        sleep(1)
        for i in 0 ..< 5 where label(a, "hw.filters.choice.name.\(i)") == "Off" {
            el(a, "hw.filters.choice.\(i)").tap()
            break
        }
        var pad = false
        let off = waitFor(10) {
            pad = pad || padSeen(a)
            return label(a, "hw.filters.pos.language") == "Off"
        }
        let rest = Self.keys.dropFirst().map { label(a, "hw.filters.pos.\($0)") }
        shot("step-309")
        step(
            "309",
            off && !pad && rest.allSatisfy { $0 == "Some" },
            "Language reads '\(label(a, "hw.filters.pos.language"))'; PIN pad \(pad); the other five \(rest)"
        )
    }

    /// 310: About from My profile, then back.
    func testAD310About() {
        let a = launch()
        guard openOwn(a) else { return step("310", false, "no My profile") }

        el(a, "hw.own.about").tap()
        sleep(3)
        let aboutUp = a.navigationBars.staticTexts["About"].exists || a.staticTexts["About"].exists
        tree(a, "about")
        shot("step-310")
        a.navigationBars.buttons.element(boundBy: 0).tap()
        let back = el(a, "hw.own.name").waitForExistence(timeout: 10)
        shot("step-310-back")
        step("310", aboutUp && back, "About open \(aboutUp); back on My profile \(back)")
    }

    /// 311: Delete my profile, then Cancel.
    func testAD311Cancel() {
        let a = launch()
        guard openOwn(a) else { return step("311", false, "no My profile") }

        el(a, "hw.own.delete").tap()
        let alert = a.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else { return step("311", false, "no confirm") }

        let title = alert.label
        let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = Array(Set(alert.buttons.allElementsBoundByIndex.map(\.label))).sorted()
        tree(a, "confirm")
        shot("step-311")
        alert.buttons.matching(NSPredicate(format: "label == 'Cancel'")).firstMatch.tap()
        sleep(2)
        let still = el(a, "hw.own.name").exists && label(a, "hw.own.name") == who
        closeSettings(a)
        let shelf = a.buttons["hw.pill"].waitForExistence(timeout: 15)
        step(
            "311",
            title == Self.title311 && texts.contains(Self.body311) && buttons == ["Cancel", "Delete"] && still && shelf,
            "'\(title)' over \(texts); buttons \(buttons); the page as it was \(still); the shelf \(shelf)"
        )
    }

    /// 312: Delete my profile, Delete: the name card, field empty; closed and opened, the name card again.
    func testAD312Delete() {
        let a = launch()
        guard openOwn(a) else { return step("312", false, "no My profile") }

        el(a, "hw.own.delete").tap()
        let alert = a.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else { return step("312", false, "no confirm") }

        alert.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch.tap()
        let field = a.textFields["hw.name.field"]
        let card = field.waitForExistence(timeout: 30)
        let empty = card && ((field.value as? String) ?? "").isEmpty || (field.value as? String) == field.placeholderValue
        shot("step-312")
        a.terminate()
        sleep(2)
        a.launch()
        let again = a.textFields["hw.name.field"].waitForExistence(timeout: 30)
        let asked = el(a, "hw.asked.title").exists
        shot("step-312-reopen")
        print("HWTIME 312 deleted=\(String(format: "%.1f", Date().timeIntervalSince1970))")
        step(
            "312",
            card && empty && again && !asked,
            "the name card \(card), its field empty \(empty); after close and open the name card \(again), the asked screen \(asked)"
        )
    }
}
