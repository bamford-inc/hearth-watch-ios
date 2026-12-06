//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthBrowseTests.swift: walk steps 3 to 7 of USER-SCRIPT.md section 5c, the hidden list and the
// forbidden words (order 2026-11-15-1914-CGI) [via Ultra]. Ours, MPL-2.0. Driven by tools/walk_cgi.sh, as the
// trial person `walk` on an admin-marked trial simulator. Lines the walk script reads: HWSTEP, HWTIME, HWHIDDEN, HWWORDS.
//

import ObjectiveC
import XCTest

final class HearthBrowseTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    /// As in HearthWalkTests: the borrowed home never goes idle, so the runner's wait for quiescence is skipped.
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

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
    }

    /// The first three letters of the film's first word of three letters or more ("Tri" for A Trip to the Moon).
    private var letters: String {
        if let l = env["HW_LETTERS"], l.count == 3 {
            return l
        }
        let word = film.split(separator: " ").first { $0.count >= 3 } ?? Substring(film)
        return String(word.prefix(3))
    }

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

    private func any(_ a: XCUIApplication, _ format: String, _ args: CVarArg...) -> XCUIElement {
        a.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: args)).firstMatch
    }

    private func waitForLiveShelf(_ a: XCUIApplication, _ seconds: TimeInterval = 60) -> Bool {
        guard a.tabBars.firstMatch.waitForExistence(timeout: seconds) else { return false }

        return any(a, "label CONTAINS[c] %@ AND NOT (identifier == 'hw.kept.poster')", film).waitForExistence(timeout: 30)
    }

    private func livePoster(_ a: XCUIApplication) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND identifier != 'hw.kept.poster'", film)).firstMatch
    }

    /// Every label and value on the screen, from one read of the tree.
    private func labels(_ a: XCUIApplication) -> [String] {
        let d = a.debugDescription
        guard let re = try? NSRegularExpression(
            pattern: "(?:label|value|placeholderValue): '(.*?)'(?=[,\\s}]|$)",
            options: [.anchorsMatchLines]
        )
        else { return [] }

        return re.matches(in: d, range: NSRange(d.startIndex..., in: d))
            .compactMap {
                Range($0.range(at: 1), in: d).map { String(d[$0]) }
            }
            .filter { !$0.isEmpty }
    }

    /// A page's labels, scrolled to its end.
    private func page(_ a: XCUIApplication, scroll: Bool = true) -> Set<String> {
        var seen = Set(labels(a))
        guard scroll else { return seen }

        for _ in 0 ..< 6 {
            a.swipeUp()
            let more = Set(labels(a))
            if more.isSubset(of: seen) {
                break
            }
            seen.formUnion(more)
        }
        for _ in 0 ..< 3 {
            a.swipeDown()
        }
        return seen
    }

    private func tapRow(_ a: XCUIApplication, _ name: String) -> Bool {
        let p = NSPredicate(format: "label ==[c] %@", name)
        for _ in 0 ..< 5 {
            for q in [a.buttons, a.cells, a.staticTexts] {
                let e = q.matching(p).firstMatch
                if e.exists, e.isHittable {
                    e.tap()
                    sleep(1)
                    return true
                }
            }
            a.swipeUp()
        }
        return false
    }

    private func back(_ a: XCUIApplication) {
        let b = a.navigationBars.buttons.element(boundBy: 0)
        if b.exists {
            b.tap()
        }
        sleep(1)
    }

    private func window(_ a: XCUIApplication) -> CGRect {
        a.windows.firstMatch.frame
    }

    private func onScreen(_ a: XCUIApplication, _ e: XCUIElement) -> Bool {
        e.exists && window(a).contains(e.frame) && !e.frame.isEmpty
    }

    private static let banned = try? NSRegularExpression(
        pattern: "\\b(jellyfin|swiftfin|servers?|tokens?|transcod\\w*|polic(y|ies))\\b",
        options: [.caseInsensitive]
    )

    private func forbidden(_ texts: Set<String>) -> [String] {
        guard let re = Self.banned else { return ["(the pattern did not compile)"] }

        return texts.sorted().filter { re.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
    }

    private func openFilm(_ a: XCUIApplication) -> XCUIElement {
        let poster = livePoster(a)
        XCTAssertTrue(poster.waitForExistence(timeout: 30), "no poster of \(film) on the shelf")
        poster.tap()
        let play = a.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 30), "the film's page did not open")
        sleep(2)
        return play
    }

    // MARK: step 3

    /// Opened once to draw and keep the shelf, then closed and opened again three times: the kept rows with their
    /// posters inside 2 seconds each time.
    func testB3KeptShelfOnReopen() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the live shelf did not draw")
        sleep(6) // the rows and their posters are kept behind
        for run in 1 ... 3 {
            a.terminate()
            let t0 = Date()
            a.launch()
            // the app's own figure, from its process start (XCUITest's launch call alone takes seconds)
            let mark = a.descendants(matching: .any)["hw.perf"]
            XCTAssertTrue(mark.waitForExistence(timeout: 20), "run \(run): the shelf never appeared")
            let ms = Int(mark.label.components(separatedBy: "ms=").last?.components(separatedBy: " ").first ?? "") ?? -1
            print("HWTIME step=3 run=\(run) \(mark.label) (launch call to mark: \(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
            XCTAssertTrue(mark.label.hasSuffix("source=kept"), "run \(run): the first shelf was not the kept one")
            XCTAssertTrue(ms >= 0 && ms < 2000, "run \(run): the rows and posters took \(ms) ms")
            XCTAssertTrue(a.staticTexts["Recently Added"].exists, "run \(run): no Recently Added row")
            if run == 3 {
                shot("step-03")
            }
            sleep(4)
        }
        print("HWSTEP 3 PASS")
    }

    // MARK: step 4

    // Order CLE (walk CLD step 4): ONE tap on Search and the field is there, with no drag; it stays when the page
    // is scrolled; three letters list the film inside 2 s. A failure here is the step's FAIL (no pull-down fallback).
    func testB4FieldOnFirstTap() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let tab = a.tabBars.buttons["Search"].firstMatch.exists ? a.tabBars.buttons["Search"].firstMatch : a.buttons["Search"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no Search")
        let tap0 = Date()
        tab.tap()
        let field = a.searchFields.firstMatch
        let there = field.waitForExistence(timeout: 2)
        print("HWTIME step=4 first-tap field=\(there ? "yes" : "no") ms=\(Int(Date().timeIntervalSince(tap0) * 1000)) taps=1 drags=0")
        shot("step-04-first-tap")
        XCTAssertTrue(there && field.isHittable, "no search field on the first screen after one tap")
        a.windows.firstMatch.swipeUp()
        sleep(1)
        let stays = a.searchFields.firstMatch.exists && a.searchFields.firstMatch.isHittable
        print("HWTIME step=4 after-scroll field=\(stays ? "yes" : "no")")
        shot("step-04-after-scroll")
        XCTAssertTrue(stays, "the field left when the page was scrolled")
        let chip = a.buttons.matching(NSPredicate(format: "label ==[c] %@", "Filters")).count
        print("HWTIME step=4 filters-chip count=\(chip)")
        a.searchFields.firstMatch.tap()
        a.searchFields.firstMatch.typeText(letters)
        let t0 = Date()
        let hit = a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", film)).firstMatch
        let ok = hit.waitForExistence(timeout: 2.0)
        print("HWTIME step=4 letters=\(letters) found ms=\(Int(Date().timeIntervalSince(t0) * 1000)) (from the third letter)")
        shot("step-04-letters")
        XCTAssertTrue(ok, "\(film) not in the results inside 2 s of '\(letters)'")
        XCTAssertEqual(chip, 0, "a chip named Filters is on the Search page")
        print("HWSTEP 4 PASS")
    }

    func testB4SearchThreeLetters() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let tab = a.tabBars.buttons["Search"].firstMatch.exists ? a.tabBars.buttons["Search"].firstMatch : a.buttons["Search"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "no Search")
        tab.tap()
        sleep(1)
        // a second tap on the Search tab opens its field (upstream: a repeat tap focuses search)
        tab.tap()
        var field = a.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) {
            // the field sits in a drawer under the title: pull the page down to show it
            a.windows
                .firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            field = a.searchFields.firstMatch
            _ = field.waitForExistence(timeout: 5)
        }
        if !field.exists {
            shot("step-04-debug")
            for line in a.debugDescription.components(separatedBy: "\n")
                where line.localizedCaseInsensitiveContains("search") || line.contains("Field") || line.contains("Keyboard")
            {
                print("HWTIME step=4 tree: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        if field.exists {
            field.tap()
            field.typeText(letters)
        } else {
            XCTAssertTrue(a.keyboards.firstMatch.waitForExistence(timeout: 3), "no search field and no keyboard")
            a.typeText(letters)
        }
        let t0 = Date()
        let hit = a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", film)).firstMatch
        let ok = hit.waitForExistence(timeout: 2.0)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("HWTIME step=4 letters=\(letters) found ms=\(ms) (from the third letter)")
        XCTAssertTrue(ok, "\(film) not in the results inside 2 s of '\(letters)'")
        shot("step-04")
        print("HWSTEP 4 PASS")
    }

    // MARK: step 5

    func testB5FilmPage() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let texts = Array(Set(labels(a)))
        let shown = a.staticTexts.allElementsBoundByIndex.filter { onScreen(a, $0) }.map(\.label)
        let title = shown.contains { $0.localizedCaseInsensitiveContains(film) } || a.navigationBars[film].exists
        let year = shown.contains { $0.range(of: "^(18|19|20)[0-9]{2}$", options: .regularExpression) != nil }
        let rating = shown.contains { $0.range(of: "^(G|PG|PG-13|R|NC-17|NR|TV-[A-Z0-9]+)$", options: .regularExpression) != nil }
            || shown.contains("No rating. Hidden in Family mode.")
        let runtime = shown.contains { $0.range(of: "^[0-9]+ ?(h|hr|min|m)\\b", options: .regularExpression) != nil }
        let story = shown.contains { $0.count >= 40 }
        print(
            "HWTIME step=5 title=\(title) year=\(year) rating=\(rating) runtime=\(runtime) story=\(story) play-on-screen=\(onScreen(a, play)) labels=\(texts.count)"
        )
        XCTAssertTrue(title, "no title")
        XCTAssertTrue(year, "no year")
        XCTAssertTrue(rating, "no rating")
        XCTAssertTrue(runtime, "no running time")
        XCTAssertTrue(story, "no story")
        XCTAssertTrue(onScreen(a, play) && play.isHittable, "Play is not on screen without scrolling")
        shot("step-05")
        print("HWSTEP 5 PASS")
    }

    // MARK: step 6 (the Debug fixture shelf)

    func testB6NoRatingOnTheFixtureShelf() {
        let a = app(["-hwFixtureUnrated"])
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        _ = openFilm(a)
        let line = a.staticTexts["hw.norating"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no no-rating line")
        XCTAssertEqual(line.label, "No rating. Hidden in Family mode.")
        XCTAssertTrue(onScreen(a, line), "the line is not on screen")
        shot("step-06")
        print("HWSTEP 6 PASS")
    }

    // MARK: step 7 (both addresses unreachable)

    func testB7HouseUnreachable() {
        let a = app(["-hwUnreachable"])
        a.launch()
        let line = a.staticTexts["hw.unreachable"]
        XCTAssertTrue(line.waitForExistence(timeout: 20), "no unreachable line")
        let shape = "^Can't reach the house\\. This is the shelf as of [0-9]{1,2}:[0-9]{2} (AM|PM)\\. Nothing plays until the house answers\\.$"
        XCTAssertNotNil(line.label.range(of: shape, options: .regularExpression), "the line is not the script's: \(line.label)")
        let kept = a.buttons["hw.kept.poster"].firstMatch
        XCTAssertTrue(kept.waitForExistence(timeout: 5), "no kept shelf under the line")
        shot("step-07-shelf")
        kept.tap()
        let play = a.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 20), "the kept film's page did not open")
        sleep(2)
        XCTAssertFalse(play.isEnabled, "Play is not greyed")
        XCTAssertTrue(a.staticTexts["hw.unreachable"].exists, "the line is not on the film's page")
        print("HWTIME step=7 line='\(line.label)' play-enabled=\(play.isEnabled)")
        shot("step-07")
        print("HWSTEP 7 PASS")
    }

    // MARK: the hidden list and the forbidden words

    func testB8HiddenAndWords() {
        let a = app()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        var pages: [String: Set<String>] = [:]

        pages["home"] = page(a)
        let poster = livePoster(a)
        if poster.exists {
            poster.press(forDuration: 1.2)
            sleep(1)
            pages["home", default: []].formUnion(labels(a))
            a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            sleep(1)
        }

        let play = openFilm(a)
        pages["film"] = page(a)
        play.press(forDuration: 1.2)
        sleep(1)
        pages["film", default: []].formUnion(labels(a))
        a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        sleep(1)
        let menu = a.buttons.matching(NSPredicate(format: "label ==[c] 'Menu' OR label ==[c] 'More'")).firstMatch
        if menu.exists, menu.isHittable {
            menu.tap()
            sleep(1)
            pages["film", default: []].formUnion(labels(a))
            a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            sleep(1)
        }
        print("HWTIME film page menu present=\(menu.exists)")
        back(a)

        let search = a.tabBars.buttons["Search"].firstMatch.exists ? a.tabBars.buttons["Search"].firstMatch : a.buttons["Search"].firstMatch
        if search.exists {
            search.tap()
            sleep(1)
            search.tap()
            sleep(1)
            let field = a.searchFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.tap()
                field.typeText(letters)
                sleep(3)
            }
            pages["search"] = page(a, scroll: false)
        }
        let media = a.tabBars.buttons["Media"].firstMatch
        if media.exists {
            media.tap()
            sleep(3)
            pages["media"] = page(a)
        }
        let home = a.tabBars.buttons["Home"].firstMatch
        if home.exists {
            home.tap()
            sleep(2)
        }

        let gear = a.buttons["Settings"].firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 10), "no Settings control")
        gear.tap()
        sleep(2)
        pages["settings"] = page(a)
        XCTAssertTrue(tapRow(a, "Advanced"), "no Advanced")
        pages["advanced"] = page(a)
        for (row, name) in [("Search", "advanced-search"), ("Items", "items"), ("Libraries", "libraries"), ("Posters", "posters")] {
            if tapRow(a, row) {
                pages[name] = page(a)
                back(a)
            }
        }
        if tapRow(a, "Video player") {
            pages["videoPlayer"] = page(a)
            for (row, name) in [
                ("Gestures", "gestures"),
                ("Bar buttons", "player-bar"),
                ("Menu buttons", "player-menu"),
                ("Supplements", "supplements")
            ] {
                if tapRow(a, row) {
                    pages[name] = page(a)
                    back(a)
                }
            }
        }
        shot("settings-advanced")

        var reachable = 0
        for e in HearthHiddenTable.entries {
            let hits = e.pages
                .flatMap { p in (pages[p] ?? []).filter { t in e.labels.contains { $0.caseInsensitiveCompare(t) == .orderedSame } } }
            let looked = e.pages.filter { pages[$0] != nil }
            reachable += hits.isEmpty ? 0 : 1
            print(
                "HWHIDDEN | \(e.entry) | \(e.file) | looked on: \(looked.isEmpty ? "the check only" : looked.joined(separator: ", ")) | reachable: \(hits.isEmpty ? "no" : "YES (" + hits.joined(separator: ", ") + ")")"
            )
        }
        var total = 0
        for name in pages.keys.sorted() {
            let words = forbidden(pages[name] ?? [])
            total += words.count
            print(
                "HWWORDS page=\(name) texts=\(pages[name]?.count ?? 0) forbidden=\(words.count)\(words.isEmpty ? "" : " " + words.joined(separator: " | "))"
            )
        }
        print("HWWORDS forbidden words on reachable screens: \(total)")
        XCTAssertEqual(reachable, 0, "a hidden entry is reachable")
        XCTAssertEqual(total, 0, "forbidden words on reachable screens")
        print("HWSTEP hidden-and-words PASS")
    }
}
