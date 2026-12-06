//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthFiltersTests.swift: walk steps 61 to 75 of USER-SCRIPT.md section 5d, group I, the Filters page
// (order 2026-11-16-1943-CJO, F12) [via Engineer]. Ours, MPL-2.0. Driven by tools/walk_cjo.sh as the trial person `walk`
// on the trial PIN slot (steps 61 to 74) and as the pinned stand-in `walkpinned`, "Walk" on a screen (step 75). The
// trial PIN and a different one arrive as HW_PIN and HW_WRONG from the walk (made at random on the Mac, held in
// memory); they are typed on the pad and never printed: a shot shows dots.
// Order 2026-11-16-1943-CJQ [via Engineer]: steps 76 to 78, the Words page, on the test film's own list (tools/walk_cjq.sh).
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWVALUE <what>='<words>'.
//

import ObjectiveC
import XCTest

final class HearthFiltersTests: XCTestCase {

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

    // MARK: the script's words (section 4 lines 15 to 17, 22, 23; section 5d steps 61 to 75)

    private static let keys = ["language", "violence", "gore", "sexual", "nudity", "drugs"]
    private static let names = ["Language", "Violence", "Gore", "Sexual content", "Nudity", "Drugs"]
    private static let top = "These rows change what plays inside a film. They do not change which films are on the shelf."
    private static let positions = [
        ("Off", "Nothing is taken out."),
        ("Some", "Takes out the strongest."),
        ("Most", "Takes out the strong and the strongest."),
        ("Strict", "Takes out all of it, the mild included."),
    ]
    private static let less = "Taking less out of a film asks for the house PIN."
    private static let wrong = "Wrong PIN. 4 tries left."
    private static let cleanTo = "Clean to"
    private static let cleanLine = "A shortcut. It sets all six rows at once. Each row can still be moved by itself."
    private static let levels = [
        ("Little kids", "Every row Strict"),
        ("Up to PG", "Every row Most"),
        ("Up to PG-13", "Every row Some"),
        ("Up to R", "Every row Off"),
        ("Unfiltered", "Every row Off"),
    ]
    private static let resetOff = "Puts all six rows back to Off."
    private static let resetStart = "Puts all six rows back to where they started."
    private static let nudity = "Catches most of it, not all. A short flash can be missed."
    private static let foot = "Muting and skipping work in Hearth Watch on a phone or an iPad. The living room TV plays films whole for now."
    private static let standIn = "Walk"
    private static let forPad = "Walk's rows are set behind the house PIN."
    private static let forTop = "Walk's rows. They hold on every screen that is Walk's."

    // MARK: helpers

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        print("HWSHOT \(name)")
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

    private func wait(_ seconds: TimeInterval, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if cond() {
                return true
            }
            usleep(250_000)
        }
        return cond()
    }

    /// True when the pad shows at any moment in the next `seconds`.
    private func padShows(_ a: XCUIApplication, within seconds: TimeInterval) -> Bool {
        let shown = wait(seconds) { el(a, "hw.pad.dots").exists }
        if shown {
            sleep(1) // the pad has finished sliding in before a digit is typed
        }
        return shown
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    /// The gear in Hearth Watch (upstream's Settings button at the top right of the home), then House.
    private func openHouse(_ a: XCUIApplication) -> Bool {
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 20) else { return false }

        gear.tap()
        let house = a.buttons["hw.settings.house"].firstMatch
        guard house.waitForExistence(timeout: 15) else { return false }

        house.tap()
        return el(a, "hw.house.level").waitForExistence(timeout: 20)
    }

    /// The gear, then House, then Filters.
    private func openFilters(_ a: XCUIApplication) -> Bool {
        guard openHouse(a) else { return false }

        let row = el(a, "hw.house.filters")
        guard row.waitForExistence(timeout: 15) else { return false }

        row.tap()
        return el(a, "hw.filters.row.drugs").waitForExistence(timeout: 20)
    }

    /// Brings an element of the page on screen (the page scrolls; the foot sits under the card).
    private func reveal(_ a: XCUIApplication, _ id: String, up: Bool = true) {
        var n = 0
        while n < 4, !(el(a, id).exists && el(a, id).isHittable) {
            if up {
                a.swipeUp(velocity: .slow)
            } else {
                a.swipeDown(velocity: .slow)
            }
            n += 1
            usleep(400_000)
        }
    }

    private func tap(_ a: XCUIApplication, _ id: String, up: Bool = true) {
        reveal(a, id, up: up)
        el(a, id).tap()
    }

    private func pos(_ a: XCUIApplication, _ key: String) -> String {
        label(a, "hw.filters.pos.\(key)")
    }

    private func rows(_ a: XCUIApplication) -> [String] {
        Self.keys.map { pos(a, $0) }
    }

    private func type(_ a: XCUIApplication, _ digits: String) {
        for d in digits {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
            usleep(150_000)
        }
    }

    /// The choices of the open sheet: (name, line) in order of the screen.
    private func choices(_ a: XCUIApplication, _ n: Int) -> [(String, String)] {
        (0 ..< n).map { (label(a, "hw.filters.choice.name.\($0)"), label(a, "hw.filters.choice.line.\($0)")) }
    }

    private func ticked(_ a: XCUIApplication) -> String {
        let t = el(a, "hw.filters.tick")
        guard t.exists else { return "none" }

        for i in 0 ..< 5 {
            let c = el(a, "hw.filters.choice.\(i)")
            if c.exists, c.frame.minY <= t.frame.midY, t.frame.midY <= c.frame.maxY {
                return label(a, "hw.filters.choice.name.\(i)")
            }
        }
        return "?"
    }

    private func pick(_ a: XCUIApplication, _ name: String) {
        for i in 0 ..< 5 where label(a, "hw.filters.choice.name.\(i)") == name {
            el(a, "hw.filters.choice.\(i)").tap()
            return
        }
    }

    private func openSheet(_ a: XCUIApplication, _ id: String, title: String, up: Bool = false) -> Bool {
        // the sheet before this one is gone first: a pick taken on a sheet that is closing is lost
        _ = wait(8) { !el(a, "hw.filters.sheet.title").exists }
        tap(a, id, up: up)
        let up = waitLabel(a, "hw.filters.sheet.title", title, 10)
        sleep(1) // the sheet has finished sliding in: a tap during the slide is lost
        return up
    }

    /// Back from Filters, House and Settings to the home.
    private func backHome(_ a: XCUIApplication) {
        for _ in 0 ..< 2 {
            let back = a.navigationBars.buttons.element(boundBy: 0)
            if back.exists {
                back.tap()
                sleep(1)
            }
        }
        let close = a.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "close", "Done"])).firstMatch
        if close.exists {
            close.tap()
        } else {
            a.swipeDown(velocity: .fast)
        }
        _ = pill(a).waitForExistence(timeout: 15)
    }

    // MARK: steps 61 to 64 (before the trial PIN is set)

    func testI61to64() {
        let a = launch()
        guard openFilters(a) else {
            step(61, false, "the gear, then House, then Filters did not open the page")
            return
        }

        // 61: the top line over six rows, in order, each Off
        _ = waitLabel(a, "hw.filters.pos.drugs", "Off", 10)
        let ys = Self.keys.map { el(a, "hw.filters.row.\($0)").frame.minY }
        let names = Self.keys.map { label(a, "hw.filters.name.\($0)") }
        let topLine = label(a, "hw.filters.top")
        let r61 = rows(a)
        print("HWVALUE rows='\(zip(names, r61).map { "\($0) \($1)" }.joined(separator: " | "))'")
        print("HWVALUE mode-line='\(label(a, "hw.filters.mode"))'")
        shot("step-61")
        step(
            61,
            topLine == Self.top && names == Self.names && ys == ys.sorted() && r61.allSatisfy { $0 == "Off" }
                && !el(a, "hw.filters.mode").exists,
            "top line '\(topLine)'; rows \(names) at \(r61); mode line \(el(a, "hw.filters.mode").exists ? "shown" : "absent") before a PIN"
        )

        // 62: Language lists four positions with their lines, the tick on Off
        guard openSheet(a, "hw.filters.row.language", title: "Language") else {
            step(62, false, "no positions sheet")
            return
        }

        let four = choices(a, 4)
        let tick = ticked(a)
        shot("step-62")
        step(
            62,
            four.map(\.0) == Self.positions.map(\.0) && four.map(\.1) == Self.positions.map(\.1) && tick == "Off",
            "\(four.map { "\($0.0): \($0.1)" }.joined(separator: "; ")); the tick on \(tick)"
        )

        // 63: Some, no pad, the other five Off
        pick(a, "Some")
        let pad63 = padShows(a, within: 3)
        _ = waitLabel(a, "hw.filters.pos.language", "Some", 10)
        let r63 = rows(a)
        shot("step-63")
        step(
            63,
            r63 == ["Some", "Off", "Off", "Off", "Off", "Off"] && !pad63,
            "rows \(r63); pad shown \(pad63)"
        )

        // 64: before the trial PIN, Language back to Off with no pad
        guard openSheet(a, "hw.filters.row.language", title: "Language") else {
            step(64, false, "no positions sheet")
            return
        }

        pick(a, "Off")
        let pad64 = padShows(a, within: 3)
        _ = waitLabel(a, "hw.filters.pos.language", "Off", 10)
        let r64 = rows(a)
        shot("step-64")
        step(64, r64.allSatisfy { $0 == "Off" } && !pad64, "rows \(r64); pad shown \(pad64)")
    }

    // MARK: steps 65 to 74 (the trial PIN set on the trial slot)

    func testI65to74() {
        guard let pin = env["HW_PIN"], let other = env["HW_WRONG"], pin.count == 4, other.count == 4, pin != other else {
            step(65, false, "no trial PIN handed to the test")
            return
        }

        let a = launch()
        let pill0 = pill(a).label
        guard openFilters(a) else {
            step(65, false, "the gear, then House, then Filters did not open the page")
            return
        }

        // Language to Some first (taking more out: free)
        guard openSheet(a, "hw.filters.row.language", title: "Language") else {
            step(65, false, "no positions sheet")
            return
        }

        pick(a, "Some")
        _ = waitLabel(a, "hw.filters.pos.language", "Some", 10)
        let modeLine = label(a, "hw.filters.mode")
        print("HWVALUE mode-line='\(modeLine)'")

        // 65: Some to Off opens the pad with the house's line; the row behind still reads Some
        guard openSheet(a, "hw.filters.row.language", title: "Language") else {
            step(65, false, "no positions sheet")
            return
        }

        pick(a, "Off")
        let pad65 = padShows(a, within: 10)
        let line65 = label(a, "hw.filters.padline")
        let dots65 = el(a, "hw.pad.dots").exists ? (el(a, "hw.pad.dots").value as? String ?? "-") : "-"
        let behind65 = pos(a, "language")
        shot("step-65")
        step(
            65,
            pad65 && line65 == Self.less && dots65 == "0 of 4" && behind65 == "Some",
            "pad \(pad65), dots \(dots65), '\(line65)'; the row behind reads \(behind65); the mode line now '\(modeLine)'"
        )

        // 66: a wrong PIN
        type(a, other)
        let said66 = waitLabel(a, "hw.filters.padnote", Self.wrong, 10)
        let behind66 = pos(a, "language")
        shot("step-66")
        step(66, said66 && behind66 == "Some", "'\(label(a, "hw.filters.padnote"))'; the row reads \(behind66)")

        // 67: the right PIN
        type(a, pin)
        let gone67 = wait(10) { !el(a, "hw.pad.dots").exists }
        _ = waitLabel(a, "hw.filters.pos.language", "Off", 10)
        let r67 = rows(a)
        shot("step-67")
        step(67, gone67 && r67.allSatisfy { $0 == "Off" }, "pad gone \(gone67); rows \(r67)")

        // 68: Clean to and its line
        let c68 = (label(a, "hw.filters.cleanto.name"), label(a, "hw.filters.cleanto.line"))
        shot("step-68")
        step(68, c68.0 == Self.cleanTo && c68.1 == Self.cleanLine, "'\(c68.0)' with '\(c68.1)'")

        // 69: five level words, each with what it sets, no tick
        guard openSheet(a, "hw.filters.cleanto", title: Self.cleanTo) else {
            step(69, false, "no Clean to sheet")
            return
        }

        let five = choices(a, 5)
        let tick69 = el(a, "hw.filters.tick").exists
        shot("step-69")
        step(
            69,
            five.map(\.0) == Self.levels.map(\.0) && five.map(\.1) == Self.levels.map(\.1) && !tick69,
            "\(five.map { "\($0.0): \($0.1)" }.joined(separator: "; ")); a tick \(tick69)"
        )

        // 70: Up to PG, six rows at Most, no pad (the pill is read on the shelf at the end)
        pick(a, "Up to PG")
        let pad70 = padShows(a, within: 3)
        _ = wait(10) { rows(a).allSatisfy { $0 == "Most" } }
        let r70 = rows(a)
        shot("step-70")

        // 71: Reset, its line, the pad once, six rows Off
        reveal(a, "hw.filters.reset")
        let reset71 = label(a, "hw.filters.reset.line")
        tap(a, "hw.filters.reset")
        let pad71 = padShows(a, within: 10)
        let line71 = label(a, "hw.filters.padline")
        shot("step-71-pad")
        type(a, pin)
        let gone71 = wait(10) { !el(a, "hw.pad.dots").exists }
        _ = wait(10) { rows(a).allSatisfy { $0 == "Off" } }
        let again71 = padShows(a, within: 3)
        let r71 = rows(a)
        shot("step-71")
        step(
            71,
            reset71 == Self.resetOff && pad71 && line71 == Self.less && gone71 && !again71 && r71.allSatisfy { $0 == "Off" },
            "'\(reset71)'; the pad once (\(pad71), again \(again71)) with '\(line71)'; rows \(r71)"
        )

        // 72: the Nudity row's own line, on no other row
        let lines72 = Self.keys.map { label(a, "hw.filters.line.\($0)") }
        print("HWVALUE row-lines='\(lines72.joined(separator: " | "))'")
        shot("step-72")
        step(
            72,
            lines72[4] == Self.nudity && lines72.count(where: { $0 == Self.nudity }) == 1,
            "Nudity: '\(lines72[4])'; carried by \(lines72.count(where: { $0 == Self.nudity })) row"
        )

        // 73: the foot line
        reveal(a, "hw.filters.foot")
        let foot73 = label(a, "hw.filters.foot")
        shot("step-73")
        step(73, foot73 == Self.foot, "'\(foot73)'")

        // 74: For, the stand-in behind the trial PIN
        guard openSheet(a, "hw.filters.for", title: "For") else {
            step(74, false, "no For sheet")
            return
        }

        let people = choices(a, 2).map(\.0)
        let third = el(a, "hw.filters.choice.2").exists
        shot("step-74-for")
        pick(a, Self.standIn)
        let pad74 = padShows(a, within: 10)
        let line74 = label(a, "hw.filters.padline")
        let before74 = (label(a, "hw.filters.top"), rows(a))
        let none74 = before74.0 == Self.top && before74.1.allSatisfy { $0 == "Off" }
        shot("step-74-pad")
        type(a, pin)
        _ = waitLabel(a, "hw.filters.top", Self.forTop, 10)
        _ = wait(10) { rows(a).allSatisfy { $0 == "Most" } }
        let top74 = label(a, "hw.filters.top")
        let r74 = rows(a)
        let for74 = label(a, "hw.filters.for.value")
        reveal(a, "hw.filters.reset")
        let reset74 = label(a, "hw.filters.reset.line")
        shot("step-74")
        reveal(a, "hw.filters.top", up: false)
        step(
            74,
            people == ["Me", Self.standIn] && !third && pad74 && line74 == Self.forPad && none74 && top74 == Self.forTop
                && r74.allSatisfy { $0 == "Most" } && reset74 == Self.resetStart && for74 == Self.standIn,
            "For lists \(people) (a third \(third)); pad \(pad74) with '\(line74)'; before the PIN the page read its own top line and rows \(before74.1); then '\(top74)' over \(r74), For reads \(for74), Reset '\(reset74)'"
        )

        // 70's last read: the pill on the shelf reads as it did before
        backHome(a)
        let pill1 = pill(a).label
        step(
            70,
            r70.allSatisfy { $0 == "Most" } && !pad70 && pill1 == pill0,
            "rows \(r70); pad shown \(pad70); the pill '\(pill0)' before, '\(pill1)' after"
        )
    }

    // MARK: the clean-up's Reset (the walk's trap, after the trial PIN is cleared: taking less out is free then)

    func testIReset() {
        let a = launch()
        guard openFilters(a) else {
            print("HWVALUE tidy='the page did not open'")
            return
        }

        tap(a, "hw.filters.reset")
        if padShows(a, within: 5), let pin = env["HW_PIN"], pin.count == 4 {
            type(a, pin)
        }
        let off = wait(10) { rows(a).allSatisfy { $0 == "Off" } }
        print("HWVALUE tidy='Reset through the route: rows \(rows(a)), all Off \(off)'")
    }

    // MARK: step 75 (a device bound to the pinned stand-in)

    func testI75() {
        let a = launch()
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 20) else {
            step(75, false, "no gear")
            return
        }

        gear.tap()
        _ = a.buttons["hw.settings.house"].firstMatch.waitForExistence(timeout: 15)
        let barred = ["Filters", "Clean to", "Language", "Violence", "Gore", "Sexual content", "Nudity", "Drugs", "Mild", "Strongest"]
        func seen() -> [String] {
            let ids = a.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hw.filters'")).count
            let words = barred.filter { w in
                a.descendants(matching: .any).matching(NSPredicate(format: "label == %@", w)).firstMatch.exists
            }
            return (ids > 0 ? ["hw.filters ids \(ids)"] : []) + words
        }
        let inSettings = seen()
        shot("step-75-settings")
        guard openHouse(a) else {
            step(75, false, "House did not open")
            return
        }

        sleep(2)
        let filtersRow = el(a, "hw.house.filters").exists
        let inHouse = seen()
        shot("step-75")
        step(
            75,
            !filtersRow && inSettings.isEmpty && inHouse.isEmpty,
            "Filters row in House \(filtersRow); seen in Settings \(inSettings); seen in House \(inHouse)"
        )
    }

    // MARK: steps 76 to 78, the Words page (order 2026-11-16-1943-CJQ, F13) [via Engineer]

    //
    // Walked as `walk`, whose list is the test film's own (order CJI) and never the house's. The only words these tests
    // hold, type or shoot are the test film's planted words and its spare (Alfred/home-hub/media/testfilm/truth.json).

    private static let wPad = "The word list is kept behind the house PIN."
    private static let wTop = "The words Language mutes, in three groups. A change holds for the whole house."
    private static let wSaved = "Saved. The house goes through every film again with the new list. Until it has, a film plays with the old one."
    private static let wGroups = [("mild", "Mild"), ("strong", "Strong"), ("strongest", "Strongest")]
    private static let planted = [
        "strongest": ["trombone", "porcupine", "blueberry", "toboggan"],
        "strong": ["tugboat", "harmonica", "cactus", "snowshoe"],
        "mild": ["teacup", "lantern", "walrus", "pancake"],
    ]
    private static let spare = "marmalade"

    /// The count a group's row reads ("Strongest: 4 words"), or -1.
    private func wCount(_ a: XCUIApplication, _ key: String) -> Int {
        let l = label(a, "hw.words.group.\(key)")
        guard let n = l.split(separator: ":").last?.split(separator: " ").first else { return -1 }

        return Int(n) ?? -1
    }

    private func wCounts(_ a: XCUIApplication) -> [Int] {
        Self.wGroups.map { wCount(a, $0.0) }
    }

    /// The entries the open group draws, in order.
    private func wEntries(_ a: XCUIApplication) -> [String] {
        var out: [String] = []
        for i in 0 ..< 40 {
            let e = el(a, "hw.words.entry.\(i)")
            guard e.exists else { break }

            out.append(e.label)
        }
        return out
    }

    /// Every word of the test film's list, and its spare, that any text on the screen holds.
    private func wOnScreen(_ a: XCUIApplication) -> [String] {
        let all = Self.planted.values.flatMap(\.self) + [Self.spare]
        let labels = a.descendants(matching: .any).allElementsBoundByIndex.prefix(400).map { $0.label.lowercased() }
        return all.filter { w in labels.contains { $0.contains(w) } }
    }

    /// The gear, then House, then Filters, then Words; the pad when the house asks, with the trial PIN.
    private func openWords(_ a: XCUIApplication, padLine: inout String) -> Bool {
        guard openFilters(a) else { return false }

        reveal(a, "hw.words.row")
        let row = el(a, "hw.words.row")
        guard row.waitForExistence(timeout: 10) else { return false }

        row.tap()
        if padShows(a, within: 8) {
            padLine = label(a, "hw.filters.padline")
            shot("words-pad")
            if let pin = env["HW_PIN"], pin.count == 4 {
                type(a, pin)
            }
        }
        return el(a, "hw.words.group.strongest").waitForExistence(timeout: 20)
    }

    private func wToggle(_ a: XCUIApplication, _ key: String) {
        el(a, "hw.words.group.\(key)").tap()
        usleep(400_000)
    }

    /// Opens a group (closing any other) and waits for its entries.
    private func wOpen(_ a: XCUIApplication, _ key: String, count: Int) -> [String] {
        if el(a, "hw.words.group.\(key)").value as? String != "open" {
            wToggle(a, key)
        }
        _ = wait(10) { wEntries(a).count == count }
        return wEntries(a)
    }

    private func wTapEntry(_ a: XCUIApplication, _ w: String) -> Bool {
        for i in 0 ..< 40 where label(a, "hw.words.entry.\(i)") == w {
            el(a, "hw.words.entry.\(i)").tap()
            return el(a, "hw.words.remove").waitForExistence(timeout: 5)
        }
        return false
    }

    /// Move to, then a group by its name.
    private func wMove(_ a: XCUIApplication, to name: String) -> Bool {
        el(a, "hw.words.move").tap()
        guard waitLabel(a, "hw.words.sheet.title", "Move to", 10) else { return false }

        sleep(1)
        for i in 0 ..< 3 where label(a, "hw.words.choice.\(i)") == name {
            el(a, "hw.words.choice.\(i)").tap()
            return wait(10) { !el(a, "hw.words.sheet.title").exists }
        }
        return false
    }

    /// Before the trial PIN: Words opens with nothing asked (no pad), on the three groups.
    func testIWordsNoPin() {
        let a = launch()
        var pad = ""
        let opened = openWords(a, padLine: &pad)
        sleep(1)
        print("HWVALUE words-no-pin='opened \(opened), pad \(pad.isEmpty ? "none" : "shown"), counts \(wCounts(a))'")
    }

    func testI76() {
        let a = launch()
        var pad = ""
        guard openWords(a, padLine: &pad) else {
            step(76, false, "Words did not open")
            return
        }

        sleep(1)
        let top = label(a, "hw.words.top")
        let rowsY = Self.wGroups.map { el(a, "hw.words.group.\($0.0)").frame.minY }
        let inOrder = rowsY == rowsY.sorted() && !rowsY.contains(0)
        let labels = Self.wGroups.map { label(a, "hw.words.group.\($0.0)") }
        let shaped = zip(Self.wGroups, labels).allSatisfy { g, l in
            l.hasPrefix(g.1 + ": ") && (l.hasSuffix(" words") || l.hasSuffix(" word"))
        }
        let closed = Self.wGroups.allSatisfy { el(a, "hw.words.group.\($0.0)").value as? String == "closed" }
        let noEntry = !el(a, "hw.words.entry.0").exists && !el(a, "hw.words.add").exists
        let seen = wOnScreen(a)
        shot("step-76")
        print("HWVALUE pad='\(pad)'")
        print("HWVALUE top='\(top)'")
        print("HWVALUE groups='\(labels.joined(separator: " | "))'")
        step(
            76,
            pad == Self.wPad && top == Self.wTop && inOrder && shaped && closed && noEntry && seen.isEmpty,
            "pad line \(pad == Self.wPad); top line \(top == Self.wTop); three groups in order \(inOrder), counted \(shaped), closed \(closed); no entry drawn \(noEntry); list words on screen \(seen.count)"
        )
    }

    func testI77() {
        let a = launch()
        var pad = ""
        guard openWords(a, padLine: &pad) else {
            step(77, false, "Words did not open")
            return
        }

        let before = wCounts(a)
        let strongest = wOpen(a, "strongest", count: before[2])
        guard let w = strongest.first, Self.planted["strongest"]?.contains(w) == true else {
            step(77, false, "Strongest's first entry is not a planted strongest word of the test film: \(strongest.count) drawn")
            return
        }

        _ = wTapEntry(a, w)
        shot("step-77-picked")
        let moved = wMove(a, to: "Strong")
        let saved = waitLabel(a, "hw.words.note", Self.wSaved, 10)
        _ = wait(10) { wCounts(a)[2] == before[2] - 1 }
        let after = wCounts(a)
        let strong = wOpen(a, "strong", count: before[1] + 1)
        let listed = strong.contains(w)
        shot("step-77")
        print("HWVALUE counts='before \(before) after \(after)'")
        print("HWVALUE moved='\(w)' saved='\(label(a, "hw.words.note"))'")
        step(
            77,
            moved && saved && listed && after[2] == before[2] - 1 && after[1] == before[1] + 1 && after[0] == before[0],
            "moved \(moved); listed under Strong \(listed); the Saved line \(saved); Strongest \(before[2]) to \(after[2]), Strong \(before[1]) to \(after[1]), Mild \(before[0]) to \(after[0])"
        )

        // the walk recipe puts the word back
        var back = false
        if wTapEntry(a, w), wMove(a, to: "Strongest") {
            back = wait(10) { wCounts(a) == before }
        }
        print("HWVALUE putback='\(back ? "the word back under Strongest" : "NOT put back"): counts \(wCounts(a))'")
    }

    func testI78() {
        let a = launch()
        var pad = ""
        guard openWords(a, padLine: &pad) else {
            step(78, false, "Words did not open")
            return
        }

        let before = wCounts(a)
        _ = wOpen(a, "mild", count: before[0])
        el(a, "hw.words.add").tap()
        guard waitLabel(a, "hw.words.sheet.title", "Add a word", 10) else {
            step(78, false, "Add a word did not open")
            return
        }

        sleep(1)
        let field = el(a, "hw.words.field")
        field.tap()
        field.typeText(Self.spare)
        shot("step-78-typed")
        for i in 0 ..< 3 where label(a, "hw.words.choice.\(i)") == "Mild" {
            el(a, "hw.words.choice.\(i)").tap()
        }
        _ = wait(10) { !el(a, "hw.words.sheet.title").exists }
        let saved = waitLabel(a, "hw.words.note", Self.wSaved, 10)
        _ = wait(10) { wCount(a, "mild") == before[0] + 1 && wEntries(a).contains(Self.spare) }
        let added = wCounts(a)
        let listed = wEntries(a).contains(Self.spare)
        shot("step-78-added")
        var gone = false
        if wTapEntry(a, Self.spare) {
            el(a, "hw.words.remove").tap()
            gone = wait(10) { !wEntries(a).contains(Self.spare) && wCount(a, "mild") == before[0] }
        }
        let removed = wCounts(a)
        shot("step-78")
        print("HWVALUE counts='before \(before) added \(added) removed \(removed)'")
        step(
            78,
            saved && listed && added[0] == before[0] + 1 && gone && removed == before,
            "listed under Mild \(listed), Mild \(before[0]) to \(added[0]) after the add, the Saved line \(saved); gone after Remove \(gone), counts \(removed) as before \(removed == before)"
        )
    }
}
