//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthPeopleTests.swift: walk steps 294 to 301 (script section 5h group AC, People on the House page)
// and 313 to 319 (group AE, taken out and opened again), order GAQ (Hearth Watch G11, 2026-12-07) [via Archiver].
// Ours, MPL-2.0. Driven by tools/walk_gaq.sh. The testAC and testAE cases run as the owner on the trial admin device (a trial
// simulator seeded as the trial user, the house's trial admin mark on its device id); the testAQ cases run as
// `walkout`, the trial person outside the house, on its own simulator. Where a step's figure is the house's own, the
// test prints what the page reads (HWVALUE) and the walk judges it against the house's own read.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWVALUE <what>='<words>', HWTIME <what>=<seconds since 1970>.
//

import ObjectiveC
import XCTest

final class HearthPeopleTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private var now: String {
        String(format: "%.1f", Date().timeIntervalSince1970)
    }

    private var who: String {
        env["HW_NAME"] ?? "walkout"
    }

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
    }

    private static let levels = ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]
    private static let nobody = "Nobody outside the house has asked."
    private static let askFirst = "Ask them for their two words first."
    private static let lower = "They can set themselves lower, never higher."
    private static let takeOutBody = "A film they are watching stops. Their profile is kept."
    private static let shutTitle = "Hearth Watch isn't open on this phone right now."
    private static let shutBody = "Nothing to do. If the house opens it again, it opens by itself."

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
        el(a, "hw.pad.dots").exists || a.buttons["hw.pad.1"].exists
    }

    /// The owner's side opens with the Debug argument -hwOpenHere, as step 36's walk does: the house's Watch tab stands at
    /// "admin" (the household's admin mark) and the trial admin device carries the trial mark only. The family
    /// member's phone opens with none.
    private func launch(_ args: [String] = ["-hwOpenHere"]) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        return a
    }

    /// The gear in Hearth Watch, then House; then the page scrolled until the People group (or the house's last row)
    /// is on screen.
    private func openHouse(_ a: XCUIApplication, people: Bool = true) -> Bool {
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 30) else {
            shot("no-gear-\(name.filter(\.isLetter).suffix(14))")
            return false
        }

        gear.tap()
        let house = a.buttons["hw.settings.house"].firstMatch
        guard house.waitForExistence(timeout: 15) else { return false }

        house.tap()
        guard el(a, "hw.house.level").waitForExistence(timeout: 20) else { return false }

        _ = el(a, "hw.house.away").waitForExistence(timeout: 10)
        if people {
            _ = el(a, "hw.people.head").waitForExistence(timeout: 15)
            sleep(1)
        } else {
            sleep(6)
        }
        reveal(a)
        return true
    }

    /// Swipes up a little at a time until nothing more moves (the group sits under the house's rows).
    private func reveal(_ a: XCUIApplication) {
        for _ in 0 ..< 3 {
            a.swipeUp(velocity: .slow)
            usleep(400_000)
        }
    }

    private func pickedLevel(_ a: XCUIApplication, _ prefix: String) -> String? {
        Self.levels.first { (el(a, "\(prefix).level.\($0)").value as? String) == "picked" }
    }

    private func levelsDrawn(_ a: XCUIApplication, _ prefix: String) -> [String] {
        Self.levels
            .filter { el(a, "\(prefix).level.\($0)").exists }
            .sorted { el(a, "\(prefix).level.\($0)").frame.minY < el(a, "\(prefix).level.\($1)").frame.minY }
    }

    private func askRow(_ a: XCUIApplication) -> XCUIElement {
        el(a, "hw.people.ask.\(who)")
    }

    private func personRow(_ a: XCUIApplication) -> XCUIElement {
        el(a, "hw.people.person.\(who)")
    }

    private func personLine(_ a: XCUIApplication) -> String {
        label(a, "hw.people.line.\(who)")
    }

    private func flash(_ a: XCUIApplication, _ words: String) -> (seen: Bool, gone: TimeInterval) {
        let f = el(a, "hw.people.flash")
        guard waitFor(8, { f.exists && f.label == words }) else { return (false, -1) }

        let t0 = Date()
        _ = waitFor(10) { !f.exists }
        return (true, Date().timeIntervalSince(t0))
    }

    private func pillText(_ a: XCUIApplication) -> String {
        let p = a.buttons["hw.pill"].firstMatch
        guard p.exists else { return "" }

        return [p.label, (p.value as? String) ?? ""].joined(separator: " ")
    }

    private func poster(_ a: XCUIApplication, _ title: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", title)).firstMatch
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

    /// The film's poster under "Continue watching", looked for up to `seconds`.
    private func inContinue(_ a: XCUIApplication, _ seconds: TimeInterval) -> XCUIElement? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let head = a.staticTexts.allElementsBoundByIndex.first(where: { $0.label == "Continue watching" }),
               let hit = a.buttons.allElementsBoundByIndex.first(where: {
                   $0.frame.minY > head.frame.maxY && $0.frame.minY < head.frame.maxY + 400
                       && $0.label.localizedCaseInsensitiveContains(self.film)
               })
            {
                return hit
            }
            usleep(500_000)
        }
        return nil
    }

    private func shutUp(_ a: XCUIApplication) -> Bool {
        label(a, "hw.shut.title") == Self.shutTitle
    }

    // MARK: group AC, the owner on the trial admin device

    /// 294: nobody asking and nobody let in. Also step 29's read: the house's four rows, in order, above People.
    func testAC294Nobody() {
        let a = launch()
        guard openHouse(a) else { return step("294", false, "the gear, then House, did not open the page") }

        // the trial admin device carries no household admin mark, so its House page is the one step 36 reads (the plain
        // line and the level row); the four rows of step 29 are read on an admin-marked phone by walk_cgl.sh
        let ids = ["hw.house.pin", "hw.house.plain", "hw.house.level", "hw.house.unrated", "hw.house.away"].filter { el(a, $0).exists }
        let ys = ids.map { el(a, $0).frame.minY }
        value("rows", ids.map { "\($0)=\(label(a, $0))" }.joined(separator: " | "))
        let headY = el(a, "hw.people.head").exists ? el(a, "hw.people.head").frame.minY : -1
        let rowsOK = !ids.isEmpty && headY > (ys.max() ?? 0)
        shot("step-294")
        let head = label(a, "hw.people.head")
        let line = label(a, "hw.people.nobody")
        let asking = el(a, "hw.people.asking").exists
        let letin = el(a, "hw.people.letin").exists
        step(
            "294",
            head == "People" && line == Self.nobody && !asking && !letin,
            "head '\(head)', line '\(line)', Asking to come in drawn \(asking), Let in drawn \(letin)"
        )
        step("house-rows", rowsOK, "the house's rows on this phone \(ids), People under them: \(rowsOK)")
    }

    /// 295: the ask's row on the first open of the page after the ask. HW_WORDS and HW_ASKED_LINE are the house's.
    func testAC295Ask() {
        let a = launch()
        guard openHouse(a) else { return step("295", false, "the gear, then House, did not open the page") }

        let row = askRow(a)
        let there = row.waitForExistence(timeout: 5)
        let all = row.exists ? row.label : "-"
        value("ask-row", all)
        shot("step-295")
        let words = env["HW_WORDS"] ?? "?"
        let when = env["HW_ASKED_LINE"] ?? "?"
        let asking = label(a, "hw.people.asking")
        let ok = there && asking == "Asking to come in" && all.contains(who) && all.contains(words) && all.contains(when)
        step("295", ok, "head '\(asking)', row '\(all)'; the house's two words '\(words)', the ask's line '\(when)'")
    }

    /// 296: the let-in sheet, then Cancel.
    func testAC296Cancel() {
        let a = launch()
        guard openHouse(a), askRow(a).waitForExistence(timeout: 10) else { return step("296", false, "no ask row") }

        askRow(a).tap()
        guard el(a, "hw.letin.title").waitForExistence(timeout: 10) else { return step("296", false, "no sheet") }

        sleep(1)
        let title = label(a, "hw.letin.title")
        let words = label(a, "hw.letin.words")
        let first = label(a, "hw.letin.first")
        let head = label(a, "hw.letin.levelhead")
        let drawn = levelsDrawn(a, "hw.letin")
        let picked = pickedLevel(a, "hw.letin")
        let same = el(a, "hw.letin.same").exists
        let go = label(a, "hw.letin.go")
        let cancel = label(a, "hw.letin.cancel")
        shot("step-296")
        a.buttons["hw.letin.cancel"].firstMatch.tap()
        sleep(2)
        let still = askRow(a).exists
        shot("step-296-after")
        let ok = title == "Let \(who) in?" && words == (env["HW_WORDS"] ?? words) && first == Self.askFirst && head == "Level"
            && drawn == Self.levels && picked == "Up to PG-13" && !same && go == "Let in" && cancel == "Cancel" && still
        step(
            "296",
            ok,
            "'\(title)' / '\(words)' / '\(first)'; '\(head)' over \(drawn), tick on \(picked ?? "none"); "
                + "Same person as drawn \(same); buttons '\(go)', '\(cancel)'; after Cancel the ask still in its row \(still)"
        )
    }

    /// 297: Up to PG, Let in. The walk runs group AB's step 287 on the asking phone at the same time.
    func testAC297LetIn() {
        let a = launch()
        guard openHouse(a), askRow(a).waitForExistence(timeout: 10) else { return step("297", false, "no ask row") }

        askRow(a).tap()
        guard el(a, "hw.letin.title").waitForExistence(timeout: 10) else { return step("297", false, "no sheet") }

        a.buttons["hw.letin.level.Up to PG"].firstMatch.tap()
        usleep(500_000)
        shot("step-297-sheet")
        print("HWTIME 297 tap=\(now)")
        a.buttons["hw.letin.go"].firstMatch.tap()
        var pad = false
        let f = el(a, "hw.people.flash")
        let words = "\(who) is let in. Their phone opens by itself."
        let seen = waitFor(10) { pad = pad || padSeen(a)
            return f.exists && f.label == words
        }
        shot("step-297")
        let t0 = Date()
        _ = waitFor(10) { pad = pad || padSeen(a)
            return !f.exists
        }
        let lasted = Date().timeIntervalSince(t0)
        sleep(1)
        reveal(a)
        let line = personLine(a)
        let asking = el(a, "hw.people.asking").exists || askRow(a).exists
        let letHead = label(a, "hw.people.letin")
        shot("step-297-after")
        let ok = seen && lasted >= 2 && lasted <= 5 && personRow(a).exists && line == "Up to PG, 1 device, 0.0 GB this month"
            && letHead == "Let in" && !asking && !pad
        step(
            "297",
            ok,
            "line '\(words)' seen \(seen), gone after \(String(format: "%.1f", lasted)) s; under '\(letHead)': "
                + "'\(line)'; Asking to come in still drawn \(asking); PIN pad seen \(pad)"
        )
    }

    /// 298: a second device asking under the same name; Same person as, Let in.
    func testAC298Same() {
        let a = launch()
        guard openHouse(a), askRow(a).waitForExistence(timeout: 10) else { return step("298", false, "no ask row") }

        let before = personLine(a)
        askRow(a).tap()
        guard el(a, "hw.letin.title").waitForExistence(timeout: 10) else { return step("298", false, "no sheet") }

        let sw = el(a, "hw.letin.same")
        guard sw.waitForExistence(timeout: 5) else { return step("298", false, "no Same person as row") }

        let sameLabel = sw.label
        let levelsBefore = el(a, "hw.letin.levelhead").exists
        sw.switches.firstMatch.exists ? sw.switches.firstMatch.tap() : sw.tap()
        sleep(1)
        let levelsAfter = el(a, "hw.letin.levelhead").exists || el(a, "hw.letin.level.Up to PG").exists
        shot("step-298-sheet")
        a.buttons["hw.letin.go"].firstMatch.tap()
        sleep(5)
        reveal(a)
        let line = personLine(a)
        let rows = a.descendants(matching: .any).matching(identifier: "hw.people.person.\(who)").count
        shot("step-298")
        let ok = sameLabel.contains("Same person as \(who)") && sameLabel.contains("Adds this phone to their profile.")
            && levelsBefore && !levelsAfter && line.contains("2 devices") && rows == 1
        step(
            "298",
            ok,
            "row '\(sameLabel)'; levels drawn before \(levelsBefore), after the row on \(levelsAfter); "
                + "the person's line '\(before)' then '\(line)'; rows of that name under Let in: \(rows)"
        )
    }

    /// 299: the person's month and the foot. The walk judges the figures against the house's own.
    func testAC299Month() {
        let a = launch()
        guard openHouse(a), personRow(a).waitForExistence(timeout: 10) else { return step("299", false, "no person row") }

        reveal(a)
        value("person-line", personLine(a))
        value("foot", label(a, "hw.people.foot"))
        shot("step-299")
    }

    /// 300: eight let in, a ninth ask, Let in.
    func testAC300Ceiling() {
        let a = launch()
        guard openHouse(a), askRow(a).waitForExistence(timeout: 10) else { return step("300", false, "no ask row") }

        let n = a.descendants(matching: .any).matching(identifier: "hw.people.person.\(who)").count
        askRow(a).tap()
        guard el(a, "hw.letin.title").waitForExistence(timeout: 10) else { return step("300", false, "no sheet") }

        a.buttons["hw.letin.level.Up to PG"].firstMatch.tap()
        usleep(500_000)
        a.buttons["hw.letin.go"].firstMatch.tap()
        let words = "Eight people is the most the house lets in."
        let seen = waitFor(15) { label(a, "hw.letin.line") == words }
        let up = el(a, "hw.letin.title").exists
        shot("step-300")
        value("people-rows-before", "\(n)")
        step("300", seen && up, "line '\(label(a, "hw.letin.line"))'; the sheet still up \(up); people rows drawn before \(n)")
    }

    /// 301: a trial device without the admin mark: no People anywhere behind the gear.
    func testAC301Plain() {
        let a = launch()
        guard openHouse(a, people: false) else { return step("301", false, "the gear, then House, did not open the page") }

        let ids = ["hw.people.head", "hw.people.nobody", "hw.people.asking", "hw.people.letin", "hw.people.foot"]
        let any = ids.filter { el(a, $0).exists }
        let word = a.staticTexts.allElementsBoundByIndex.contains { $0.label == "People" }
        let rows = ["hw.house.pin", "hw.house.plain", "hw.house.level", "hw.house.unrated", "hw.house.away"]
            .count(where: { el(a, $0).exists })
        shot("step-301")
        print("HWTIME 301 read=\(now)")
        step("301", any.isEmpty && !word && rows >= 1, "People parts drawn \(any); the word People drawn \(word); house rows \(rows)")
    }

    // MARK: group AE, the owner on the trial admin device

    private func openPerson(_ a: XCUIApplication) -> Bool {
        guard openHouse(a), personRow(a).waitForExistence(timeout: 10) else { return false }

        personRow(a).tap()
        return el(a, "hw.person.title").waitForExistence(timeout: 10)
    }

    /// 313: the person's sheet.
    func testAE313Sheet() {
        let a = launch()
        guard openPerson(a) else { return step("313", false, "no person's sheet") }

        sleep(1)
        let title = label(a, "hw.person.title")
        let drawn = levelsDrawn(a, "hw.person")
        let picked = pickedLevel(a, "hw.person")
        let lower = label(a, "hw.person.lower")
        let take = label(a, "hw.person.takeout")
        let open = el(a, "hw.person.open").exists
        shot("step-313")
        let ok = title == who && label(a, "hw.person.levelhead") == "Level" && drawn == Self.levels
            && picked == (env["HW_LEVEL"] ?? "Up to PG") && lower == Self.lower && take == "Take out" && !open
        step("313", ok, "'\(title)'; levels \(drawn), tick on \(picked ?? "none"); '\(lower)'; '\(take)'; Open again drawn \(open)")
    }

    /// The level changed on the person's sheet (HW_LEVEL), the tick read back after the house answered.
    func testAELevel() {
        let a = launch()
        guard openPerson(a) else { return step("level", false, "no person's sheet") }

        let want = env["HW_LEVEL"] ?? "Up to PG-13"
        a.buttons["hw.person.level.\(want)"].firstMatch.tap()
        let moved = waitFor(15) { pickedLevel(a, "hw.person") == want }
        let pad = padSeen(a)
        shot("level-\(want.replacing(" ", with: "-"))")
        step("level", moved && !pad, "tick on \(pickedLevel(a, "hw.person") ?? "none") after the tap on \(want); PIN pad \(pad)")
    }

    /// 314: Take out, then Cancel.
    func testAE314Cancel() {
        let a = launch()
        guard openPerson(a) else { return step("314", false, "no person's sheet") }

        a.buttons["hw.person.takeout"].firstMatch.tap()
        let alert = a.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else { return step("314", false, "no question") }

        let title = alert.label
        let body = alert.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = alert.buttons.allElementsBoundByIndex.map(\.label)
        shot("step-314")
        alert.buttons["Cancel"].tap()
        sleep(2)
        let back = el(a, "hw.person.takeout").exists && pickedLevel(a, "hw.person") == (env["HW_LEVEL"] ?? "Up to PG")
        shot("step-314-after")
        let ok = title == "Take \(who) out?" && body.contains(Self.takeOutBody) && Set(buttons) == ["Take out", "Cancel"]
            && buttons.count == 2 && back
        step("314", ok, "'\(title)' over \(body); buttons \(buttons); after Cancel the sheet as it was \(back)")
    }

    /// 315: Take out, Take out, while the person plays (the walk starts testAQ316 first).
    func testAE315TakeOut() {
        let a = launch()
        guard openPerson(a) else { return step("315", false, "no person's sheet") }

        a.buttons["hw.person.takeout"].firstMatch.tap()
        let alert = a.alerts.firstMatch
        guard alert.waitForExistence(timeout: 10) else { return step("315", false, "no question") }

        print("HWTIME 315 second-tap=\(now)")
        alert.buttons["Take out"].tap()
        var pad = false
        let opened = waitFor(30) { pad = pad || padSeen(a)
            return el(a, "hw.person.open").exists
        }
        let take = el(a, "hw.person.takeout").exists
        shot("step-315-sheet")
        a.swipeDown(velocity: .fast)
        sleep(2)
        reveal(a)
        let line = personLine(a)
        shot("step-315")
        step(
            "315",
            opened && !take && line == "Taken out" && !pad,
            "Open again on the sheet \(opened), Take out still drawn \(take); the row reads '\(line)'; PIN pad \(pad)"
        )
    }

    /// 318: Open again, one tap. HW_BEFORE is the row's line before step 315.
    func testAE318Open() {
        let a = launch()
        guard openPerson(a) else { return step("318", false, "no person's sheet") }
        guard a.buttons["hw.person.open"].firstMatch.waitForExistence(timeout: 5) else { return step("318", false, "no Open again") }

        print("HWTIME 318 tap=\(now)")
        a.buttons["hw.person.open"].firstMatch.tap()
        let f = flash(a, "\(who) is open again.")
        let alert = a.alerts.firstMatch.exists
        let picked = pickedLevel(a, "hw.person")
        shot("step-318-sheet")
        a.swipeDown(velocity: .fast)
        sleep(2)
        reveal(a)
        let line = personLine(a)
        shot("step-318")
        let before = env["HW_BEFORE"] ?? "?"
        let ok = f.seen && f.gone >= 2 && f.gone <= 5 && !alert && picked == "Up to PG" && line == before
        step(
            "318",
            ok,
            "line seen \(f.seen), gone after \(String(format: "%.1f", f.gone)) s; a question \(alert); "
                + "tick on \(picked ?? "none"); the row '\(line)', before step 315 '\(before)'"
        )
    }

    // MARK: the family member's phone (walkout)

    /// The asking phone plays the film for HW_PLAY seconds and closes the player (the month of 299, Continue watching).
    func testAQPlay() {
        let a = launch([])
        let p = poster(a, film)
        guard p.waitForExistence(timeout: 40) else { return step("play", false, "no poster of \(film)") }

        p.tap()
        guard a.buttons["Play"].waitForExistence(timeout: 30) else { return step("play", false, "no film's page") }

        sleep(2)
        a.buttons["Play"].tap()
        let up = waitFor(30) { !a.tabBars.firstMatch.exists }
        print("HWTIME play started=\(now)")
        sleep(UInt32(env["HW_PLAY"] ?? "") ?? 60)
        shot("aq-play")
        closePlayer(a)
        print("HWTIME play stopped=\(now)")
        step("play", up, "the player came up \(up)")
        sleep(5)
        a.terminate()
    }

    /// 298's second device: the person's shelf, A Trip to the Moon in Continue watching.
    func testAQ298Second() {
        let a = launch([])
        let shelf = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        let hit = shelf ? inContinue(a, 40) : nil
        shot("step-298-second")
        step("298-second", shelf && hit != nil, "shelf \(shelf); \(film) in Continue watching \(hit != nil)")
    }

    /// 316: playing when taken out: the film stops and the whole screen reads line 65's words.
    func testAQ316Shut() {
        let a = launch([])
        let p = poster(a, film)
        guard p.waitForExistence(timeout: 40) else { return step("316", false, "no poster of \(film)") }

        p.tap()
        guard a.buttons["Play"].waitForExistence(timeout: 30) else { return step("316", false, "no film's page") }

        sleep(2)
        a.buttons["Play"].tap()
        let up = waitFor(30) { !a.tabBars.firstMatch.exists && !a.buttons["Play"].exists }
        sleep(20)
        print("HWTIME 316 playing=\(now)")
        shot("step-316-playing")
        let wait = TimeInterval(env["HW_WAIT"] ?? "") ?? 150
        let shut = waitFor(wait) { shutUp(a) }
        print("HWTIME 316 line=\(now)")
        sleep(1)
        let body = label(a, "hw.shut.body")
        let buttons = a.buttons.allElementsBoundByIndex.map(\.label)
        let fields = a.textFields.count
        let shelf = a.tabBars.firstMatch.exists
        shot("step-316")
        step(
            "316",
            up && shut && body == Self.shutBody && buttons == ["About"] && fields == 0 && !shelf,
            "player up \(up); the line \(shut); '\(body)'; buttons \(buttons); fields \(fields); shelf \(shelf)"
        )
    }

    /// 317: taken out: closed and opened, then A Trip to the Moon by its link: the same calm screen each time.
    func testAQ317Link() {
        var seenOther = [String]()
        func watch(_ a: XCUIApplication, _ seconds: TimeInterval, _ tag: String) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            var up = false
            while Date() < end {
                if a.tabBars.firstMatch.exists {
                    seenOther.append("\(tag): shelf")
                }
                if a.buttons["Play"].exists {
                    seenOther.append("\(tag): film page")
                }
                if a.textFields.firstMatch.exists {
                    seenOther.append("\(tag): a field")
                }
                up = up || shutUp(a)
                usleep(200_000)
            }
            return up
        }
        var a = XCUIApplication()
        a.launch()
        let first = watch(a, 10, "open")
        shot("step-317-open")
        a.terminate()
        a = XCUIApplication()
        a.launch()
        let second = watch(a, 10, "reopen")
        var linked = false
        if let id = env["HW_FILM_ID"], let url = URL(string: "hearthwatch://item/\(id)") {
            a.open(url)
            linked = watch(a, 12, "link")
        }
        shot("step-317")
        step(
            "317",
            first && second && linked && seenOther.isEmpty,
            "calm screen on open \(first), reopen \(second), by the link \(linked) (film id given \(env["HW_FILM_ID"] != nil)); else seen \(Set(seenOther).sorted())"
        )
    }

    /// 319: with step 316's screen up, nothing tapped: the shelf, the pill, Continue watching, "Resume from".
    func testAQ319Back() {
        let a = XCUIApplication()
        a.launch()
        let calm = waitFor(20) { shutUp(a) }
        print("HWTIME 319 calm=\(now)")
        shot("step-319-before")
        let wait = TimeInterval(env["HW_WAIT"] ?? "") ?? 150
        let shelf = a.tabBars.firstMatch.waitForExistence(timeout: wait)
        print("HWTIME 319 shelf=\(now)")
        _ = waitFor(20) { pillText(a).contains("Family") }
        let pill = pillText(a)
        sleep(8) // the gate's own read behind the kept shelf
        var hit = shelf ? inContinue(a, 40) : nil
        shot("step-319")
        var resume = "-"
        var tries = 0
        while let h = hit, tries < 2, !resume.hasPrefix("Resume from ") {
            tries += 1
            h.tap()
            if a.buttons["Play"].firstMatch.waitForExistence(timeout: 20) {
                sleep(2)
                let b = a.buttons["Play"].firstMatch
                resume = (b.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? b.label
            } else {
                resume = a.staticTexts.allElementsBoundByIndex.map(\.label).first { $0.contains("shelf") } ?? "-"
            }
            shot("step-319-page-\(tries)")
            print("HWVALUE 319-try-\(tries)='\(resume)' at=\(now)")
            if !resume.hasPrefix("Resume from ") {
                a.navigationBars.buttons.element(boundBy: 0).tap()
                sleep(10)
                hit = inContinue(a, 20)
            }
        }
        step(
            "319",
            calm && shelf && pill.contains("Family: up to PG") && hit != nil && resume.hasPrefix("Resume from "),
            "calm screen first \(calm); shelf \(shelf); pill '\(pill)'; in Continue watching \(hit != nil); Play reads '\(resume)' (tries \(tries))"
        )
    }
}
