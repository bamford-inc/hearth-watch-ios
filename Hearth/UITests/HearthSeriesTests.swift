//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthSeriesTests.swift: USER-SCRIPT.md section 5c group M, the steps of order 2026-11-17-0038-CLB
// (house media C5): 134 to 138 (S5 to S9) as the trial person Unfiltered on the trial PIN, 140 (S11) and 141 (S12, the
// trial series) in Family mode at Up to PG [via Engineer]. Ours, MPL-2.0. Driven by tools/walk_clb.sh. One test a step.
// The trial PIN arrives as HW_PIN (made at random on the Mac, never printed: a shot shows dots); the series' id for the
// link arrives as HW_SERIES_ID (read on the house by the walk, never printed or saved).
// Order 2026-11-17-0038-CLC (house media C6) [via Engineer] adds 130 to 133 (S1 to S4) Unfiltered, 139 (S10) and 142 (S13,
// the trial series) in Family at Up to PG: the home's rows and the kept shelf, driven by tools/walk_clc.sh.
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> ..., HWWORDS page=<p> ..., HWHIDDEN | ... .
//

import ObjectiveC
import XCTest

final class HearthSeriesTests: XCTestCase {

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
    private static let familyLink = "This one is not on the shelf in Family mode."
    private static let familySearch = "Family mode is on. Some films are not shown."

    private var series: String {
        env["HW_SERIES"] ?? "Resident Evil"
    }

    private var seriesCount: Int {
        Int(env["HW_SERIES_N"] ?? "") ?? 6
    }

    private var trial: String {
        env["HW_TRIAL"] ?? "Hearth Watch trial series"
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

    /// Unfiltered on the trial PIN: the pill, Unfiltered, the pad. Nothing typed when the pill already says it.
    private func unfiltered(_ a: XCUIApplication) -> Bool {
        if waitPill(a, Self.untilFive, 8) {
            return true
        }
        guard pill(a).exists, let pin = env["HW_PIN"], pin.count == 4 else { return false }

        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }

        row.tap()
        guard a.buttons["hw.pad.1"].waitForExistence(timeout: 10) else { return false }

        for d in pin {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
        }
        return waitPill(a, Self.untilFive, 20)
    }

    private func texts(_ a: XCUIApplication, _ format: String, _ args: CVarArg...) -> [XCUIElement] {
        a.staticTexts.matching(NSPredicate(format: format, argumentArray: args)).allElementsBoundByIndex
    }

    /// Every label and value on the screen, from one read of the tree (HearthBrowseTests' reader).
    private func labels(_ a: XCUIApplication) -> [String] {
        let d = a.debugDescription
        guard let re = try? NSRegularExpression(
            pattern: "(?:label|value|placeholderValue): '(.*?)'(?=[,\\s}]|$)",
            options: [.anchorsMatchLines]
        )
        else { return [] }

        return re.matches(in: d, range: NSRange(d.startIndex..., in: d))
            .compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            .filter { !$0.isEmpty }
    }

    private func page(_ a: XCUIApplication, scroll: Bool = true) -> Set<String> {
        var seen = Set(labels(a))
        guard scroll else { return seen }

        for _ in 0 ..< 5 {
            a.swipeUp()
            let more = Set(labels(a))
            if more.isSubset(of: seen) {
                break
            }
            seen.formUnion(more)
        }
        for _ in 0 ..< 4 {
            a.swipeDown()
        }
        return seen
    }

    private static let banned = try? NSRegularExpression(
        pattern: "\\b(jellyfin|swiftfin|servers?|tokens?|transcod\\w*|polic(y|ies)|collections?|box ?sets?)\\b",
        options: [.caseInsensitive]
    )

    /// The forbidden words and the hidden table's entries for one page; prints HWWORDS and HWHIDDEN lines.
    private func words(_ name: String, _ seen: Set<String>) {
        let re = Self.banned
        let hits = seen.sorted().filter { t in re?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        print("HWWORDS page=\(name) texts=\(seen.count) forbidden=\(hits.count)\(hits.isEmpty ? "" : " " + hits.joined(separator: " | "))")
        for e in HearthHiddenTable.entries where e.pages.contains(name) {
            let found = seen.filter { t in e.labels.contains { $0.caseInsensitiveCompare(t) == .orderedSame } }
            print(
                "HWHIDDEN | \(e.entry) | looked on: \(name) | reachable: \(found.isEmpty ? "no" : "YES (" + found.sorted().joined(separator: ", ") + ")")"
            )
        }
    }

    private func openMovies(_ a: XCUIApplication) -> Bool {
        let media = a.tabBars.buttons["Media"].firstMatch
        guard media.waitForExistence(timeout: 10) else { return false }

        media.tap()
        sleep(1)
        let movies = a.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'Movies'")).firstMatch
        guard movies.waitForExistence(timeout: 15) else { return false }

        movies.tap()
        sleep(3)
        return true
    }

    /// The series' place in the list drawn: a text of exactly its name (scrolled to, at most four swipes).
    private func findNamed(_ a: XCUIApplication, _ name: String) -> XCUIElement? {
        for _ in 0 ..< 5 {
            let hit = texts(a, "label == %@", name).first { $0.isHittable }
            if let hit {
                return hit
            }
            a.swipeUp()
            sleep(1)
        }
        return nil
    }

    private struct PageRead {
        var name = "-"
        var count = "-"
        var rows: [String] = []
        var years: [Int] {
            rows.compactMap { Int($0.components(separatedBy: ", ").last ?? "") }
        }
    }

    private func readPage(_ a: XCUIApplication) -> PageRead {
        var r = PageRead()
        let name = a.staticTexts["hw.series.name"].firstMatch
        guard name.waitForExistence(timeout: 20) else { return r }

        sleep(1)
        r.name = name.label
        r.count = a.staticTexts["hw.series.count"].firstMatch.label
        r.rows = a.buttons
            .matching(identifier: "hw.series.film")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
        return r
    }

    private func openSeriesFromMovies(_ a: XCUIApplication, _ name: String) -> PageRead? {
        guard openMovies(a), let hit = findNamed(a, name) else { return nil }

        hit.tap()
        return readPage(a)
    }

    // MARK: step 134 (S5), the page

    func testM134Page() {
        let a = launch()
        let unf = unfiltered(a)
        guard let p = openSeriesFromMovies(a, series) else {
            shot("step-134")
            step(134, false, "Unfiltered \(unf); the series was not found in the Movies list")
            return
        }

        shot("step-134")
        a.swipeUp()
        sleep(1)
        shot("step-134-foot")
        a.swipeDown()
        sleep(1)
        words("series", page(a))
        let ordered = p.years == p.years.sorted()
        step(
            134,
            unf && p.name == series && p.count == "\(seriesCount) films" && p.rows.count == seriesCount && ordered
                && p.years.first == 2002 && p.years.last == 2016,
            "Unfiltered \(unf); name '\(p.name)'; count '\(p.count)'; \(p.rows.count) rows: \(p.rows.joined(separator: " | ")); "
                + "years oldest first \(ordered)"
        )
    }

    // MARK: step 135 (S6), a film in several versions

    func testM135Versions() {
        let a = launch()
        let unf = unfiltered(a)
        guard let p = openSeriesFromMovies(a, series) else {
            step(135, false, "Unfiltered \(unf); the series' page did not open")
            return
        }

        let apocalypse = p.rows.filter { $0.hasPrefix("Resident Evil: Apocalypse") }
        a.swipeUp()
        sleep(1)
        shot("step-135")
        step(
            135,
            unf && apocalypse.count == 1 && p.count == "\(p.rows.count) films" && p.rows.count == seriesCount,
            "Apocalypse rows \(apocalypse.count) (\(apocalypse.joined(separator: " | "))); count '\(p.count)' over \(p.rows.count) rows"
        )
    }

    // MARK: step 136 (S7), a film's page and back

    func testM136FilmAndBack() {
        let a = launch()
        let unf = unfiltered(a)
        guard let p = openSeriesFromMovies(a, series), p.rows.count > 1 else {
            step(136, false, "Unfiltered \(unf); the series' page did not open")
            return
        }

        let row = a.buttons
            .matching(identifier: "hw.series.film")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }[1]
        let title = row.label.components(separatedBy: ", ").first ?? "-"
        let year = row.label.components(separatedBy: ", ").last ?? "-"
        row.tap()
        let play = a.buttons["Play"].firstMatch.waitForExistence(timeout: 30)
        sleep(2)
        let named = a.staticTexts.matching(NSPredicate(format: "label == %@", title)).count > 0
        let yearShown = a.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", year)).count > 0
        let rated = a.staticTexts.matching(NSPredicate(format: "label == 'R'")).count > 0
        shot("step-136-film")
        a.navigationBars.buttons.element(boundBy: 0).tap()
        let back = a.staticTexts["hw.series.name"].firstMatch.waitForExistence(timeout: 10)
        sleep(1)
        shot("step-136")
        step(
            136,
            unf && play && named && yearShown && back,
            "the film '\(title)': its title \(named), year \(yearShown), rating R \(rated), Play \(play); back on the series' page \(back)"
        )
    }

    // MARK: step 137 (S8), the Movies list

    func testM137MoviesList() {
        let a = launch()
        let unf = unfiltered(a)
        guard openMovies(a) else {
            step(137, false, "Unfiltered \(unf); no Movies under Media")
            return
        }

        sleep(2)
        // the tap first, on the list as drawn: it must open the series' page, which proves the entry is the series
        let opened = findNamed(a, series).map { e -> Bool in
            e.tap()
            return a.staticTexts["hw.series.name"].firstMatch.waitForExistence(timeout: 20)
        } ?? false
        if opened {
            a.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(2)
        }
        var named = 0, films = Set<String>(), seen = Set<String>()
        for pass in 0 ..< 4 {
            named = max(named, texts(a, "label == %@", series).count)
            texts(a, "label BEGINSWITH %@", series + ":").forEach { films.insert($0.label) }
            seen.formUnion(labels(a))
            if pass == 0 {
                shot("step-137")
            }
            a.swipeUp()
            sleep(1)
        }
        for _ in 0 ..< 4 {
            a.swipeDown()
        }
        words("movies", seen)
        step(
            137,
            unf && named == 1 && films.isEmpty && opened,
            "'\(series)' listed \(named) time(s); its films beside it: \(films.count) \(films.sorted().joined(separator: " | ")); "
                + "a tap on it opens the series' page \(opened)"
        )
    }

    // MARK: step 138 (S9), search

    private func searchField(_ a: XCUIApplication) -> XCUIElement? {
        let tab = a.tabBars.buttons["Search"].firstMatch
        guard tab.waitForExistence(timeout: 10) else { return nil }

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
        return field.exists ? field : nil
    }

    func testM138Search() {
        let a = launch()
        let unf = unfiltered(a)
        guard let field = searchField(a) else {
            step(138, false, "Unfiltered \(unf); no search field")
            return
        }

        let letters = String(series.prefix(3))
        field.tap()
        field.typeText(letters)
        let t0 = Date()
        let first = a.staticTexts.matching(NSPredicate(format: "label == %@", series)).firstMatch
        let found = first.waitForExistence(timeout: 2.0)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("HWTIME 138 letters=\(letters) found=\(found) ms=\(ms) (from the third letter)")
        sleep(2)
        shot("step-138")
        let snap = (texts(a, "label == %@", series) + texts(a, "label BEGINSWITH %@", series + ":"))
            .map { ($0.label, $0.frame) }
            .filter { $0.1.width > 0 }
            .sorted { $0.1.minX < $1.1.minX }
        let leftY = snap.first?.1.midY ?? 0
        let sameRow = snap.filter { abs($0.1.midY - leftY) < 40 }
        var titles = sameRow.map(\.0)
        let origin = a.coordinate(withNormalizedOffset: .zero)
        let right = origin.withOffset(CGVector(dx: 340, dy: leftY))
        let left = origin.withOffset(CGVector(dx: 40, dy: leftY))
        for _ in 0 ..< 3 {
            right.press(forDuration: 0.05, thenDragTo: left)
            sleep(1)
            titles += texts(a, "label BEGINSWITH %@", series + ":").map(\.label)
        }
        let filmTitles = Set(titles.filter { $0.hasPrefix(series + ":") })
        let both = sameRow.count(where: { $0.0 == series })
        words("search", Set(labels(a)))
        for _ in 0 ..< 4 {
            left.press(forDuration: 0.05, thenDragTo: right)
        }
        sleep(1)
        let leftmost = (texts(a, "label == %@", series) + texts(a, "label BEGINSWITH %@", series + ":"))
            .filter(\.isHittable)
            .sorted { $0.frame.minX < $1.frame.minX }
            .first
        leftmost?.tap()
        let isSeries = a.staticTexts["hw.series.name"].firstMatch.waitForExistence(timeout: 15)
        step(
            138,
            unf && found && ms <= 2000 && isSeries && both >= 2 && filmTitles.count == seriesCount - 1,
            "'\(letters)': listed in \(ms) ms; the first in the row opens the series' page \(isSeries); then its films: '\(series)' and "
                + "\(filmTitles.count) more by their own titles (\(filmTitles.sorted().joined(separator: " | ")))"
        )
    }

    // MARK: step 140 (S11), Family mode: search and the link

    func testM140Family() {
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        var said = "-", line = "-", leaks = -1
        if let field = searchField(a) {
            field.tap()
            field.typeText(series)
            let nothing = a.staticTexts["hw.search.nothing"].firstMatch
            if nothing.waitForExistence(timeout: 15) {
                sleep(2)
                said = nothing.label
                line = a.staticTexts["hw.search.family"].firstMatch.exists ? a.staticTexts["hw.search.family"].firstMatch.label : "-"
            }
            leaks = texts(a, "label CONTAINS %@ AND NOT (identifier == 'hw.search.nothing')", series).count
                + texts(a, "label MATCHES %@", "[0-9]+ films").count
            shot("step-140-search")
        }
        let searchOK = said == "Nothing on the shelf for '\(series)'." && line == Self.familySearch && leaks == 0

        guard let id = env["HW_SERIES_ID"], let url = URL(string: "hearthwatch://item/\(id)") else {
            step(140, false, "no series id handed to the test")
            return
        }

        a.open(url)
        let sentence = a.staticTexts["hw.link.family"].firstMatch
        let shown = sentence.waitForExistence(timeout: 20)
        sleep(2)
        let named = texts(a, "label CONTAINS %@", series).count
        let count = a.staticTexts["hw.series.count"].exists || !texts(a, "label MATCHES %@", "[0-9]+ films").isEmpty
        let rows = a.buttons.matching(identifier: "hw.series.film").count
        shot("step-140-link")
        step(
            140,
            fam && searchOK && shown && sentence.label == Self.familyLink && named == 0 && !count && rows == 0,
            "pill Family \(fam); search '\(said)' / '\(line)', its name, a tile or a count elsewhere: \(leaks); "
                + "by the link '\(shown ? sentence.label : "-")', its name \(named), a count \(count), rows \(rows)"
        )
    }

    // MARK: step 141 (S12), Family at Up to PG, the trial series

    func testM141TrialSeries() {
        let a = launch()
        let fam = waitPill(a, Self.family, 30)
        guard let p = openSeriesFromMovies(a, trial) else {
            shot("step-141")
            step(141, false, "pill Family \(fam); '\(trial)' was not found in the Movies list")
            return
        }

        shot("step-141")
        let third = env["HW_THIRD"] ?? "Hearth Watch test film"
        let named = labels(a).count(where: { $0 == third || $0.hasPrefix(third + ",") })
        let ordered = p.years == p.years.sorted()
        step(
            141,
            fam && p.name == trial && p.count == "2 films" && p.rows.count == 2 && ordered && named == 0,
            "pill Family \(fam); name '\(p.name)'; count '\(p.count)'; rows \(p.rows.joined(separator: " | ")); older at the top \(ordered); "
                + "the third film named on the page: \(named)"
        )
    }

    // MARK: - Order CLC (house media C6): the home's rows, steps 130 to 133 (S1 to S4), 139 (S10), 142 (S13) [via Engineer]

    private struct RowRead {
        var found = false
        /// Each tile seen (by its label) and every text read in it.
        var tiles: [String: Set<String>] = [:]
        /// Every other poster under the heading, by its label.
        var films: Set<String> = []
        var tilesOnOneScreen = 0
    }

    private func toTop(_ a: XCUIApplication) {
        for _ in 0 ..< 4 {
            a.swipeDown()
        }
        sleep(1)
    }

    /// A small drag up of the home, so a row comes into the upper half of the screen.
    private func nudge(_ a: XCUIApplication) {
        let w = a.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(1)
    }

    /// One row of the home, by its heading: brought into the upper half of the screen, then read across and swiped to
    /// its end. A tile is a poster marked hw.series.tile; every other poster under the heading is a film. The first
    /// screen that holds a tile of `name` is shot as `shotName`.
    private func readRow(_ a: XCUIApplication, _ title: String, name: String, shotName: String) -> RowRead {
        var r = RowRead()
        toTop(a)
        let head = a.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        let height = a.windows.firstMatch.frame.height
        for _ in 0 ..< 8 {
            if head.exists, head.frame.minY > 80, head.frame.minY < height * 0.5 {
                break
            }
            nudge(a)
        }
        guard head.exists else { return r }

        r.found = true
        var shotTaken = false
        for _ in 0 ..< 8 {
            let top = head.frame.maxY
            let posters = a.buttons.allElementsBoundByIndex.filter {
                $0.frame.minY >= top - 4 && $0.frame.minY < top + 70 && $0.frame.height > 50 && $0.frame.width > 40
            }
            var onScreen = 0
            var grew = false
            for p in posters {
                let label = p.label
                if p.identifier == "hw.series.tile" {
                    let texts = Set(p.staticTexts.allElementsBoundByIndex.map(\.label)).union([label])
                    if texts.contains(where: { $0.contains(name) }), p.frame.maxX > 0, p.frame.minX < a.windows.firstMatch.frame.width {
                        onScreen += 1
                    }
                    if r.tiles[label] == nil {
                        grew = true
                    }
                    r.tiles[label, default: []].formUnion(texts)
                } else if !label.isEmpty, r.films.insert(label).inserted {
                    grew = true
                }
            }
            r.tilesOnOneScreen = max(r.tilesOnOneScreen, onScreen)
            if onScreen > 0, !shotTaken {
                shot(shotName)
                shotTaken = true
            }
            guard grew, let y = posters.first?.frame.midY else { break }

            let origin = a.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: 330, dy: y)).press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 40, dy: y)))
            sleep(1)
        }
        if !shotTaken {
            shot(shotName)
        }
        return r
    }

    /// One tile for the series, with its name and its count; none of its films beside it.
    private func tileRead(_ r: RowRead, _ name: String, _ count: String) -> (Bool, String) {
        let mine = r.tiles.filter { t in t.value.contains { $0.contains(name) } }
        let words = mine.values.reduce(Set<String>()) { $0.union($1) }
        let named = words.contains { $0 == name || $0.hasPrefix(name + ",") }
        let counted = words.contains { $0 == count || $0.hasSuffix(", " + count) || $0.contains(", " + count + ",") }
        let films = r.films.filter { $0.hasPrefix(name) }
        let ok = mine.count == 1 && r.tilesOnOneScreen == 1 && named && counted && films.isEmpty
        let detail = "row read \(r.found); tile '\(mine.keys.sorted().joined(separator: "' / '"))'; its name \(named); "
            + "'\(count)' \(counted); tiles of it on one screen \(r.tilesOnOneScreen); its films beside it: \(films.count)"
            + (films.isEmpty ? "" : " (" + films.sorted().joined(separator: " | ") + ")")
        return (ok, detail)
    }

    /// The pill to Family at Up to PG: going to Family asks nothing.
    private func toFamily(_ a: XCUIApplication) -> Bool {
        if waitPill(a, Self.family, 5) {
            return true
        }
        guard pill(a).exists else { return false }

        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Up to PG'")).firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }

        row.tap()
        return waitPill(a, Self.family, 20)
    }

    // MARK: step 130 (S1), Recently Added

    func testM130RecentlyAdded() {
        let a = launch()
        let un = unfiltered(a)
        sleep(6)
        let r = readRow(a, "Recently Added", name: series, shotName: "step-130")
        let (ok, detail) = tileRead(r, series, "\(seriesCount) films")
        words("home", page(a))
        step(130, un && ok, "Unfiltered \(un); Recently Added: \(detail)")
    }

    // MARK: step 131 (S2), Latest Movies

    func testM131LatestMovies() {
        let a = launch()
        let un = unfiltered(a)
        sleep(6)
        let r = readRow(a, "Latest Movies", name: series, shotName: "step-131")
        let (ok, detail) = tileRead(r, series, "\(seriesCount) films")
        step(131, un && ok, "Unfiltered \(un); Latest Movies: \(detail)")
    }

    // MARK: step 132 (S3), Continue watching

    func testM132ContinueWatching() {
        let a = launch()
        let un = unfiltered(a)
        guard openSeriesFromMovies(a, series) != nil else {
            shot("step-132")
            step(132, false, "Unfiltered \(un); the series was not found in the Movies list")
            return
        }

        // the third film of the series (one title of its own, one version)
        let rows = a.buttons.matching(identifier: "hw.series.film").allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
        guard rows.count >= 3 else {
            step(132, false, "Unfiltered \(un); the series' page held \(rows.count) films")
            return
        }

        let title = rows[2].label.components(separatedBy: ", ").dropLast().joined(separator: ", ")
        rows[2].tap()
        let play = a.buttons["Play"]
        guard play.waitForExistence(timeout: 30) else {
            shot("step-132")
            step(132, false, "Unfiltered \(un); the film's page of '\(title)' did not open")
            return
        }

        sleep(2)
        play.tap()
        // the picture moving: the getting-ready line gone
        let ready = a.descendants(matching: .any).matching(identifier: "hw.play.line").firstMatch
        let t0 = Date()
        sleep(3)
        while ready.exists, Date().timeIntervalSince(t0) < 120 {
            usleep(500_000)
        }
        let moved = !ready.exists
        // HW_MINUTES (default 6): the house keeps a place only past 5 per cent of a film's running time
        let minutes = Int(env["HW_MINUTES"] ?? "") ?? 6
        print("HWTIME 132 play-started=\(moved) ms=\(Int(Date().timeIntervalSince(t0) * 1000)) minutes=\(minutes)")
        sleep(UInt32(minutes * 60))
        for _ in 0 ..< 5 {
            let pause = a.buttons["pause.fill"]
            guard pause.exists else {
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                sleep(1)
                continue
            }

            pause.tap()
            sleep(1)
            break
        }
        for _ in 0 ..< 6 {
            let close = a.buttons["closePlayerButton"]
            guard close.exists else { break }

            close.tap()
            sleep(2)
        }
        let closed = !a.buttons["closePlayerButton"].exists
        let home = a.tabBars.buttons["Home"].firstMatch
        if home.waitForExistence(timeout: 10) {
            home.tap()
            sleep(1)
            home.tap()
        }
        sleep(3)
        toTop(a)
        a.swipeDown()
        sleep(6)
        let r = readRow(a, "Continue watching", name: series, shotName: "step-132-row")
        toTop(a)
        shot("step-132")
        let held = r.films.contains { $0 == title || $0.hasPrefix(title + ",") }
        step(
            132,
            un && moved && closed && r.found && held && r.tiles.isEmpty,
            "Unfiltered \(un); played '\(title)' \(minutes) minutes: started \(moved), closed \(closed); Continue watching read \(r.found): "
                + "'\(title)' under its own title \(held); series tiles in the row: \(r.tiles.count)"
        )
    }

    // MARK: step 133 (S4), opened again: the tile from the kept shelf

    func testM133Reopen() {
        let a = launch()
        let un = unfiltered(a)
        sleep(10) // the rows and their posters are kept behind
        a.terminate()
        let t0 = Date()
        a.launch()
        // from the launch, every 50 ms: the kept tile, read and shot the moment it is drawn (the live rows replace the
        // kept ones within a second or two of the house's answer)
        let mark = a.descendants(matching: .any)["hw.perf"]
        let tile = a.descendants(matching: .any).matching(identifier: "hw.kept.tile").firstMatch
        var seen = false
        var texts = Set<String>()
        let end = Date().addingTimeInterval(20)
        while Date() < end, !seen {
            if tile.exists {
                // one snapshot of the whole tree: the element can go between two queries
                let d = a.debugDescription
                let lines = d.components(separatedBy: "\n").filter { $0.contains("'hw.kept.tile'") }
                if !lines.isEmpty {
                    seen = true
                    shot("step-133")
                    for l in lines {
                        if let r = l.range(of: "label: '") {
                            let rest = l[r.upperBound...]
                            texts.insert(String(rest.prefix { $0 != "'" }))
                        }
                    }
                    print("HWTIME 133 kept tile lines: \(lines.count)")
                }
            }
            usleep(50000)
        }
        let marked = mark.waitForExistence(timeout: 10)
        if !seen {
            shot("step-133")
        }
        let label = marked ? mark.label : "-"
        let ms = Int(label.components(separatedBy: "ms=").last?.components(separatedBy: " ").first ?? "") ?? -1
        let kept = label.hasSuffix("source=kept")
        let named = texts.contains { $0 == series || $0.hasPrefix(series + ",") }
        let count = "\(seriesCount) films"
        let counted = texts.contains { $0 == count || $0.hasSuffix(", " + count) }
        print("HWTIME 133 \(label) (launch call to mark: \(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
        step(
            133,
            un && marked && kept && ms >= 0 && ms < 2000 && seen && named && counted,
            "Unfiltered \(un); '\(label)'; the kept tile drawn \(seen): its name \(named), '\(count)' \(counted)"
        )
    }

    // MARK: step 139 (S10), Family at Up to PG: the series on no row, before or after opening again

    func testM139Family() {
        let a = launch()
        let fam = toFamily(a)
        sleep(8)
        toTop(a)
        let before = page(a)
        let leaks = before.filter { $0.localizedCaseInsensitiveContains(series) }
        let tiles = a.buttons.matching(identifier: "hw.series.tile").count
        words("home", before)
        toTop(a)
        shot("step-139")
        sleep(8) // the Family rows are kept behind
        a.terminate()
        a.launch()
        var samples = 0
        var leaksAfter = 0
        var tilesAfter = 0
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            let ls = labels(a)
            samples += 1
            leaksAfter += ls.count(where: { $0.localizedCaseInsensitiveContains(series) })
            tilesAfter += a.buttons.matching(identifier: "hw.kept.tile").count + a.buttons.matching(identifier: "hw.series.tile").count
            if samples == 2 {
                shot("step-139-reopen")
            }
            usleep(200_000)
        }
        let mark = a.descendants(matching: .any)["hw.perf"]
        let figure = mark.exists ? mark.label : "-"
        step(
            139,
            fam && leaks.isEmpty && tiles == 0 && leaksAfter == 0 && tilesAfter == 0 && samples > 3,
            "pill Family \(fam); rows read: its name \(leaks.count), tiles \(tiles); opened again, \(samples) reads in 8 s from the launch "
                + "('\(figure)'): its name \(leaksAfter), tiles \(tilesAfter)"
        )
    }

    // MARK: step 142 (S13, fixture, the trial series), Family at Up to PG: its tile reads "2 films"

    func testM142TrialTile() {
        let a = launch()
        let fam = toFamily(a)
        sleep(10)
        let r = readRow(a, "Recently Added", name: trial, shotName: "step-142")
        let (ok, detail) = tileRead(r, trial, "2 films")
        let mine = r.tiles.filter { t in t.value.contains { $0.contains(trial) } }
        let pieces = Set(mine.values.flatMap(\.self).flatMap { $0.components(separatedBy: ", ") })
        let only = pieces.isSubset(of: [trial, "2 films"])
        words("home", page(a))
        step(
            142,
            fam && ok && only,
            "pill Family \(fam); Recently Added: \(detail); the tile's words \(pieces.sorted().map { "'\($0)'" }.joined(separator: " ")); "
                + "nothing else on it \(only)"
        )
    }
}
