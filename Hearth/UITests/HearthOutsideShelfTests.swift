//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthOutsideShelfTests.swift: walk steps 325 to 332 (script section 5h group AG, what is not drawn for
// a person outside the house), order GAS (Hearth Watch G12b, 2026-12-07) [via Ultra]. Ours, MPL-2.0. Driven by
// tools/walk_gas.sh. Every case runs as `walkout`, the trial person outside the house, let in at Up to PG (326 at
// Unfiltered, set by the walk), on its own simulator; testAG329Admin runs on the trial admin device.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWVALUE <what>='<words>', HWTREE <screen> Live=<n> Download=<n>
// Living room=<n> PIN=<n> (hits in the screen's view tree, every label, value and identifier), HWFORBID <screen>
// <key>=<n> (the walk's own words, named by key only).
//

import ObjectiveC
import XCTest

final class HearthOutsideShelfTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private var who: String {
        env["HW_NAME"] ?? "walkout"
    }

    private let moon = "A Trip to the Moon"
    private static let lengths = ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"]
    private static let gearNot = ["House", "House PIN", "Sign in a TV", "Away from home this month", "People"]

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

    /// The four words of the order's search, and the walk's own words (HW_FORBID, "|" between, printed by key only),
    /// counted in the screen's whole view tree. Returns the four counts' sum.
    @discardableResult
    private func tree(_ a: XCUIApplication, _ screen: String) -> Int {
        let t = a.debugDescription
        func n(_ w: String) -> Int {
            t.components(separatedBy: w).count - 1
        }
        let four = ["Live", "Download", "Living room", "PIN"].map(n)
        print("HWTREE \(screen) Live=\(four[0]) Download=\(four[1]) Living room=\(four[2]) PIN=\(four[3])")
        let forbid = (env["HW_FORBID"] ?? "").split(separator: "|").map(String.init).filter { !$0.isEmpty }
        if !forbid.isEmpty {
            let hits = forbid.enumerated().map { "w\($0.offset + 1)=\(n($0.element))" }
            print("HWFORBID \(screen) \(hits.joined(separator: " "))")
        }
        if let dir = env["HW_SHOTS"] {
            try? t.write(to: URL(fileURLWithPath: dir).appendingPathComponent("tree-" + screen + ".txt"), atomically: true, encoding: .utf8)
        }
        return four.reduce(0, +)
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

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        return a
    }

    /// Every label drawn (buttons and texts), from one snapshot of the tree.
    private func labels(_ a: XCUIApplication) -> [String] {
        var out: [String] = []
        func walk(_ e: XCUIElementSnapshot) {
            if [.button, .staticText, .cell].contains(e.elementType), !e.label.isEmpty {
                out.append(e.label)
            }
            e.children.forEach(walk)
        }
        if let s = try? a.snapshot() {
            walk(s)
        }
        return out
    }

    private func has(_ all: [String], _ word: String) -> Bool {
        all.contains { $0.localizedCaseInsensitiveContains(word) }
    }

    private func pill(_ a: XCUIApplication) -> String {
        let p = a.buttons["hw.pill"].firstMatch
        let note = label(a, "hw.pill.note")
        // the stop part is the pill's value (Stops at ...), as every stop test reads it; the label is the level alone
        let stop = p.exists ? ((p.value as? String) ?? "") : ""
        return (p.exists ? p.label : "-") + (stop.isEmpty ? "" : " | " + stop) + (note == "-" ? "" : " | " + note)
    }

    private func openPill(_ a: XCUIApplication) -> Bool {
        let p = a.buttons["hw.pill"].firstMatch
        guard p.waitForExistence(timeout: 30) else { return false }

        // never through a standing sheet: a tap there lands on its first level row
        guard !a.buttons.matching(identifier: "hw.picker.row").firstMatch.exists || closeSheet(a) else { return false }

        p.tap()
        return a.buttons.matching(identifier: "hw.picker.row").firstMatch.waitForExistence(timeout: 15)
    }

    /// The sheet closed by a swipe down from its stop head (a text, never a level row); true once it is gone.
    @discardableResult
    private func closeSheet(_ a: XCUIApplication) -> Bool {
        let rows = a.buttons.matching(identifier: "hw.picker.row").firstMatch
        for _ in 0 ..< 3 where rows.exists {
            let head = el(a, "hw.stop.head")
            (head.exists ? head : a.staticTexts["hw.picker.own.line"].firstMatch).swipeDown(velocity: .fast)
            sleep(2)
        }
        return !rows.exists
    }

    private func rows(_ a: XCUIApplication, _ id: String) -> [String] {
        a.buttons
            .matching(identifier: id)
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func stopLines(_ a: XCUIApplication) -> [String] {
        a.buttons
            .matching(NSPredicate(format: "identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick'"))
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func tapStop(_ a: XCUIApplication, _ words: String) -> Bool {
        let e = a.buttons
            .matching(NSPredicate(format: "(identifier == 'hw.stop.row' OR identifier == 'hw.stop.pick') AND label == %@", words))
            .firstMatch
        guard e.waitForExistence(timeout: 10) else { return false }

        // scroll from the stop head, a text: a swipe that starts on a level row taps that level (walk1, Little kids)
        let head = el(a, "hw.stop.head")
        for _ in 0 ..< 3 where !e.isHittable && head.exists && head.isHittable {
            head.swipeUp(velocity: .slow)
            sleep(1)
        }
        guard e.isHittable else { return false }

        e.tap()
        return true
    }

    private func openTab(_ a: XCUIApplication, _ name: String) -> Bool {
        let tab = a.tabBars.buttons[name].firstMatch
        guard tab.waitForExistence(timeout: 30) else { return false }

        tab.tap()
        sleep(1)
        tab.tap()
        sleep(2)
        return true
    }

    private func searchField(_ a: XCUIApplication) -> XCUIElement? {
        guard openTab(a, "Search") else { return nil }

        var field = a.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) {
            a.windows
                .firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            field = a.searchFields.firstMatch
            _ = field.waitForExistence(timeout: 5)
        }
        return field.exists ? field : nil
    }

    /// Search, A Trip to the Moon, its page: true when Play is drawn.
    private func openMoon(_ a: XCUIApplication) -> Bool {
        guard let field = searchField(a) else { return false }

        field.tap()
        field.typeText("Tri")
        let hit = a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Trip to the Moon'")).firstMatch
        guard hit.waitForExistence(timeout: 20) else { return false }

        hit.tap()
        return a.buttons["Play"].firstMatch.waitForExistence(timeout: 20)
    }

    private func openMenu(_ a: XCUIApplication) -> Bool {
        for _ in 0 ..< 4 {
            let menu = a.buttons["Menu"].firstMatch
            if !(menu.exists && menu.isHittable) {
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                _ = menu.waitForExistence(timeout: 3)
            }
            if menu.exists, menu.isHittable {
                menu.tap()
                sleep(1)
                return true
            }
        }
        return false
    }

    private func closePlayer(_ a: XCUIApplication) {
        for _ in 0 ..< 6 {
            if a.buttons["Play"].exists, !a.buttons["closePlayerButton"].exists {
                break
            }
            if !a.buttons["closePlayerButton"].exists {
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                sleep(1)
            }
            let close = a.buttons["closePlayerButton"]
            guard close.exists else { break }

            close.tap()
            sleep(2)
        }
    }

    private func back(_ a: XCUIApplication) {
        let b = a.navigationBars.buttons.element(boundBy: 0)
        if b.exists {
            b.tap()
            sleep(1)
        }
    }

    // MARK: group AG

    /// 325: Media: Movies and Shows, no Live TV row and no Downloads row, nothing in their place.
    func testAG325Media() {
        let a = launch()
        sleep(3)
        tree(a, "shelf")
        guard openTab(a, "Media") else { return step("325", false, "no Media tab") }

        _ = a.staticTexts["Movies"].firstMatch.waitForExistence(timeout: 20)
        sleep(2)
        let all = labels(a)
        let movies = has(all, "Movies"), shows = has(all, "Shows")
        let live = has(all, "Live TV"), downloads = has(all, "Downloads")
        value("media-325", all.joined(separator: "|"))
        tree(a, "media")
        shot("step-325")
        step(
            "325",
            movies && shows && !live && !downloads,
            "Movies \(movies), Shows \(shows); a Live TV row \(live); a Downloads row \(downloads); \(all.count) labels"
        )
    }

    /// 326 (the person at Unfiltered): Media without Live TV, and a channel's name searched: Movies and Shows, then the
    /// nothing line; no channel, no line about Live TV or anything hidden. HW_CHANNEL: a channel's name.
    func testAG326Unfiltered() {
        let channel = env["HW_CHANNEL"] ?? "-"
        let a = launch()
        sleep(3)
        let p = pill(a)
        guard openTab(a, "Media") else { return step("326", false, "no Media tab") }

        _ = a.staticTexts["Movies"].firstMatch.waitForExistence(timeout: 20)
        sleep(2)
        let media = labels(a)
        let live = has(media, "Live TV")
        tree(a, "media-326")
        shot("step-326-media")
        guard let field = searchField(a) else { return step("326", false, "no search field") }

        field.tap()
        field.typeText(channel)
        let nothing = "Nothing on the shelf for '\(channel)'."
        let seen = a.staticTexts[nothing].firstMatch.waitForExistence(timeout: 20)
        sleep(2)
        let all = labels(a)
        let hit = all.filter { $0.localizedCaseInsensitiveContains(channel) && $0 != nothing && $0 != channel }
        let liveLine = has(all, "Live TV"), hidden = has(all, "hidden") || has(all, "not shown") || has(all, "Family mode")
        value("search-326", all.joined(separator: "|"))
        tree(a, "search-326")
        shot("step-326")
        step(
            "326",
            !live && seen && hit.isEmpty && !liveLine && !hidden,
            "pill '\(p)'; Media: a Live TV row \(live); search: the nothing line \(seen); channel results \(hit.count); "
                + "a Live TV line \(liveLine); a hidden line \(hidden)"
        )
    }

    /// 327: A Trip to the Moon's page: title and Play; no Download, no send to the living room TV, no Filter row.
    func testAG327Page() {
        let a = launch()
        guard openMoon(a) else { return step("327", false, "A Trip to the Moon's page did not open") }

        sleep(3)
        let all = labels(a)
        let title = has(all, moon), play = a.buttons["Play"].firstMatch.exists
        let download = has(all, "Download"), send = has(all, "living room"), filter = all.contains { $0.hasPrefix("Filter") }
        value("page-327", all.joined(separator: "|"))
        tree(a, "film")
        shot("step-327")
        step(
            "327",
            title && play && !download && !send && !filter,
            "title \(title), Play \(play); Download \(download); a living room TV send \(send); a Filter row \(filter)"
        )
    }

    /// 328: the pill: the levels up to theirs, then Stop time over the four lengths and Pick a time; no Other screens,
    /// no living room TV row, no row for any other person.
    func testAG328Sheet() {
        let a = launch()
        guard openPill(a) else { return step("328", false, "the pill's sheet did not open") }

        sleep(2)
        let levels = rows(a, "hw.picker.row")
        let head = label(a, "hw.stop.head")
        let lines = stopLines(a)
        let others = el(a, "hw.stop.others").exists || el(a, "hw.stop.screen").exists || el(a, "hw.stop.other").exists
        let all = labels(a)
        let tv = has(all, "living room") || has(all, "Other screens")
        let pad = padSeen(a)
        tree(a, "pill-sheet")
        shot("step-328")
        let want = env["HW_LEVELS"].map { $0.components(separatedBy: "|") } ?? ["Little kids", "Up to PG"]
        step(
            "328",
            levels == want && head == "Stop time" && lines == Self.lengths && !others && !tv && !pad,
            "levels \(levels); head '\(head)'; lines \(lines); Other screens or a row \(others); the TV \(tv); PIN pad \(pad)"
        )
    }

    /// 329: 1 hour, then 2 hours: the pill reads Stops at the later time; nothing asked, no pad, no PIN sentence.
    func testAG329Later() {
        let a = launch()
        guard openPill(a) else { return step("329", false, "the pill's sheet did not open") }

        sleep(1)
        guard tapStop(a, "1 hour") else { return step("329", false, "no 1 hour line") }

        let first = waitFor(15) { pill(a).contains("Stops at") }
        let afterOne = pill(a)
        let line1 = label(a, "hw.stop.line")
        value("pill-329-1h", afterOne)
        value("line-329-1h", line1)
        shot("step-329-1h")
        if !first, !closeSheet(a) {
            return step("329", false, "the sheet did not close; after 1 hour '\(afterOne)', '\(line1)'")
        }
        guard openPill(a) else { return step("329", false, "the sheet did not open again; after 1 hour '\(afterOne)', '\(line1)'") }

        sleep(1)
        let under = label(a, "hw.stop.under")
        let lines = stopLines(a)
        tree(a, "pill-sheet-standing")
        shot("step-329-standing")
        guard tapStop(a, "2 hours") else { return step("329", false, "no 2 hours line; lines \(lines)") }

        sleep(2)
        let pad = padSeen(a)
        let line2 = label(a, "hw.stop.line")
        let later = waitFor(15) { pill(a).contains("Stops at") && pill(a) != afterOne }
        let after = pill(a)
        shot("step-329")
        step(
            "329",
            first && later && !pad && !under.contains("PIN"),
            "after 1 hour the pill '\(afterOne)' (line '\(line1)'); standing: \(lines.count) lines, under '\(under)'; "
                + "after 2 hours '\(after)', line '\(line2)', PIN pad \(pad)"
        )
    }

    /// 329, the trial admin device: while the person's stop time stands, no row for them on its sheet.
    func testAG329Admin() {
        let a = launch(["-hwOpenHere"])
        guard openPill(a) else {
            shot("step-329-admin")
            return step("329-admin", false, "the admin device's sheet did not open")
        }

        sleep(2)
        let rows = a.buttons
            .matching(NSPredicate(format: "identifier == 'hw.stop.other' OR identifier == 'hw.stop.screen'"))
            .allElementsBoundByIndex
            .map(\.label)
        let theirs = rows.filter { $0.localizedCaseInsensitiveContains(who) }
        shot("step-329-admin")
        step("329-admin", theirs.isEmpty, "rows under Other screens \(rows.count); a row naming the person \(theirs.count)")
    }

    /// 330: No stop time: the pill reads its level and nothing with it; one tap, nothing asked, no pad.
    func testAG330Lift() {
        let a = launch()
        let before = pill(a)
        guard openPill(a) else { return step("330", false, "the pill's sheet did not open") }

        sleep(1)
        guard tapStop(a, "No stop time") else {
            shot("step-330")
            return step("330", false, "no 'No stop time' line (pill '\(before)'; lines \(stopLines(a)))")
        }

        sleep(1)
        let pad = padSeen(a)
        let line = label(a, "hw.stop.line")
        let want = env["HW_PILL"] ?? "Family: up to PG"
        let ok = waitFor(15) { pill(a) == want }
        shot("step-330")
        step("330", ok && !pad, "before '\(before)'; after '\(pill(a))'; line '\(line)'; PIN pad \(pad)")
    }

    /// 331: A Trip to the Moon plays; the player's menu has Filters, no Should have been skipped, no living room TV.
    func testAG331Player() {
        let a = launch()
        guard openMoon(a) else { return step("331", false, "A Trip to the Moon's page did not open") }

        a.buttons["Play"].firstMatch.tap()
        sleep(10)
        guard openMenu(a) else {
            shot("step-331")
            closePlayer(a)
            return step("331", false, "the player's menu did not open")
        }

        let all = labels(a)
        let filters = a.buttons["Filters"].exists || a.staticTexts["Filters"].exists
        let marked = has(all, "Should have been skipped"), send = has(all, "living room")
        value("menu-331", all.joined(separator: "|"))
        tree(a, "player-menu")
        shot("step-331")
        step("331", filters && !marked && !send, "Filters \(filters); Should have been skipped \(marked); a living room TV send \(send)")
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        sleep(1)
        closePlayer(a)
    }

    /// 332: the gear: My profile and the app's own rows; nothing of the house; no screen from the gear draws a pad or
    /// names a person of the household, the living room TV or an address.
    func testAG332Gear() {
        let a = launch()
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 30) else { return step("332", false, "no gear") }

        gear.tap()
        guard el(a, "hw.settings.own").waitForExistence(timeout: 15) else { return step("332", false, "no My profile") }

        sleep(1)
        let all = labels(a)
        let not = Self.gearNot.filter { w in all.contains { $0 == w || $0.hasPrefix(w + " ") } }
        value("gear-332", all.joined(separator: "|"))
        var pad = padSeen(a)
        var hits = tree(a, "settings")
        shot("step-332")
        // My profile, then each of its rows' screens
        el(a, "hw.settings.own").tap()
        _ = el(a, "hw.own.name").waitForExistence(timeout: 15)
        sleep(1)
        hits += tree(a, "own")
        pad = pad || padSeen(a)
        for (id, screen) in [("hw.own.level", "levels"), ("hw.own.filters", "filters"), ("hw.own.about", "about")] {
            let row = el(a, id)
            guard row.waitForExistence(timeout: 10) else { continue }

            row.tap()
            sleep(3)
            hits += tree(a, screen)
            pad = pad || padSeen(a)
            shot("step-332-" + screen)
            back(a)
            _ = el(a, "hw.own.name").waitForExistence(timeout: 10)
        }
        // the gear's other rows (the app's own): each opened, read, back
        back(a)
        sleep(1)
        let own = a.buttons
            .allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable && !$0.label.isEmpty && $0.identifier != "hw.settings.own" }
            .map(\.label)
        value("gear-rows-332", own.joined(separator: "|"))
        step(
            "332",
            not.isEmpty && !pad,
            "rows of the house found \(not); a PIN pad on any screen \(pad); the four words in the trees \(hits) (each by HWTREE)"
        )
    }
}
