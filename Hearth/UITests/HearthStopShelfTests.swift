//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthStopShelfTests.swift: walk steps 241 to 248 of USER-SCRIPT.md section 5g, group Y, the shelf and
// search under a stop time (order 2026-11-22-1240-DQG) [via Alfred seat]. Ours, MPL-2.0. Driven by tools/walk_dqg.sh as
// the trial person `walk` in Family mode at Up to PG on the trial PIN slot, on an admin-marked trial simulator; the
// short stop times and the kept place are the walk recipe's (media_switch.py --walk-stop, tools/stop_place.sh). Lines the
// walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> <what>=<epoch>, HWDONE <what> PASS|FAIL (...). The films come in
// the environment: HW_SHORT (the short film), HW_LONG and HW_LONG_ID (the long film), HW_MID (a film between them).
//

import ObjectiveC
import XCTest

final class HearthStopShelfTests: XCTestCase {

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
    private static let familySearch = "Family mode is on. Some films are not shown."
    private static let nothing = "Nothing is short enough for the time left."
    private static let ask = "Ask Mom or Dad."
    private static let tooLong = "This one is too long for the time left."
    /// Words that would say a film is left out (line 50: no mark, no count, no line).
    private static let tells = ["hidden", "left out", "not shown", "more film", "too long", "doesn't fit", "does not fit", "stop time"]

    private var short: String {
        env["HW_SHORT"] ?? ""
    }

    private var long: String {
        env["HW_LONG"] ?? ""
    }

    private var mid: String {
        env["HW_MID"] ?? "A Trip to the Moon"
    }

    private var pin: String {
        env["HW_PIN"] ?? ""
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

    private func done(_ what: String, _ ok: Bool, _ detail: String) {
        print("HWDONE \(what) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func pillValue(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return (pill(a).value as? String) ?? ""
    }

    private func pillLabel(_ a: XCUIApplication) -> String {
        guard pill(a).exists else { return "" }

        return pill(a).label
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

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    /// Launched, with the stop time the walk set read by the pill, and the rows drawn against it.
    private func launchStopped() -> (XCUIApplication, Bool) {
        let a = launch()
        let read = waitFor(40) { pillValue(a).hasPrefix("Stops at") }
        sleep(4)
        return (a, read)
    }

    private func text(_ a: XCUIApplication, _ id: String) -> String? {
        let e = a.descendants(matching: .any)[id].firstMatch
        return e.exists ? e.label : nil
    }

    /// A poster's title on screen: a text of exactly that title (not the search field).
    private func titled(_ a: XCUIApplication, _ title: String) -> Bool {
        guard !title.isEmpty else { return false }

        return a.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch.exists
            || a.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch.exists
    }

    /// Every text on screen, lowercased (to read for a line that says something is left out).
    private func screenWords(_ a: XCUIApplication) -> String {
        a.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | ").lowercased()
    }

    private func tells(_ a: XCUIApplication) -> [String] {
        let w = screenWords(a)
        return Self.tells.filter { w.contains($0) }
    }

    private func drawn(_ a: XCUIApplication) -> String {
        (a.descendants(matching: .any)["hw.stop.drawn"].firstMatch.value as? String) ?? "-"
    }

    private func home(_ a: XCUIApplication) {
        let h = a.tabBars.buttons["Home"].firstMatch
        if h.exists {
            h.tap()
            sleep(1)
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

    private func searchField(_ a: XCUIApplication) -> XCUIElement? {
        let tab = a.tabBars.buttons["Search"].firstMatch
        guard tab.waitForExistence(timeout: 10) else { return nil }

        tab.tap()
        sleep(1)
        tab.tap()
        let field = a.searchFields.firstMatch
        _ = field.waitForExistence(timeout: 5)
        return field.exists ? field : nil
    }

    /// Search for a title: (found as a result, the nothing line, its Family line).
    private func search(_ a: XCUIApplication, _ q: String) -> (found: Bool, nothing: String?, family: String?) {
        guard let field = searchField(a) else { return (false, nil, nil) }

        field.tap()
        // the field keeps the last query: its clear button first, then deletes to spare
        let clear = field.buttons["Clear text"].firstMatch
        if clear.exists {
            clear.tap()
        }
        if let old = field.value as? String, !old.isEmpty, old != "Search" {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 10))
        }
        field.typeText(q)
        sleep(4)
        let found = a.staticTexts
            .matching(NSPredicate(format: "label == %@", q))
            .allElementsBoundByIndex
            .contains { $0.elementType == .staticText && $0.frame.minY > field.frame.maxY }
        return (found, text(a, "hw.search.nothing"), text(a, "hw.search.family"))
    }

    private func clearSearch(_ a: XCUIApplication) {
        let clear = a.searchFields.firstMatch.buttons["Clear text"].firstMatch
        if clear.exists {
            clear.tap()
            sleep(1)
        }
    }

    // MARK: 241: on ten minutes, the short film is on the shelf and the long film is in no row and not under Media

    func testY241() {
        let (a, read) = launchStopped()
        home(a)
        let shortOn = waitFor(10) { titled(a, short) }
        let longOn = titled(a, long)
        let midOn = titled(a, mid)
        let homeTells = tells(a)
        let rows = drawn(a)
        shot("step-241")
        let movies = openMovies(a)
        let longMedia = titled(a, long)
        let midMedia = titled(a, mid)
        let shortMedia = titled(a, short)
        let mediaTells = tells(a)
        shot("step-241-media")
        step(
            241,
            read && shortOn && !longOn && movies && !longMedia && homeTells.isEmpty && mediaTells.isEmpty,
            "pill '\(pillLabel(a))' + '\(pillValue(a))'; home: short \(shortOn), long \(longOn), \(mid) \(midOn), drawn '\(rows)', "
                + "tells \(homeTells); Media's Movies opened \(movies): long \(longMedia), short \(shortMedia), \(mid) \(midMedia), tells \(mediaTells)"
        )
        done(
            "rows",
            shortOn && !midOn && !longOn,
            "a stop time between the short film and \(mid): short on a row \(shortOn), \(mid) on a row \(midOn)"
        )
    }

    // MARK: 242: on that stop time, search the long film's full title

    func testY242() {
        let (a, read) = launchStopped()
        let r = search(a, long)
        let w = screenWords(a)
        let stopWord = w.contains("stop") || w.contains("time left") || w.contains("minutes left")
        shot("step-242")
        step(
            242,
            read && !r.found && r.nothing == "Nothing on the shelf for '\(long)'." && r.family == Self.familySearch && !stopWord,
            "listed \(r.found); '\(r.nothing ?? "-")' / '\(r.family ?? "-")'; a word about a stop time \(stopWord)"
        )
        clearSearch(a)
        let m = search(a, mid)
        shot("step-242-mid")
        clearSearch(a)
        let s = search(a, short)
        shot("step-242-short")
        done(
            "search",
            !m.found && m.nothing == "Nothing on the shelf for '\(mid)'." && s.found && s.nothing == nil,
            "\(mid): listed \(m.found), '\(m.nothing ?? "-")'; the short film: listed \(s.found), nothing line \(s.nothing ?? "none")"
        )
    }

    // MARK: 243: on twenty minutes, with a kept place ten minutes from the long film's end, it is in Continue watching

    func testY243() {
        let (a, read) = launchStopped()
        home(a)
        sleep(2)
        let row = a.descendants(matching: .any).matching(NSPredicate(format: "label == 'Continue watching'")).firstMatch
        let inRow = row.waitForExistence(timeout: 15)
            && row.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", long, long))
            .firstMatch
            .exists
        let shortOn = titled(a, short)
        shot("step-243")
        var resume = "-"
        let poster = row.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", long, long))
            .firstMatch
        if poster.exists {
            poster.tap()
            let play = a.buttons["Play"].firstMatch
            if play.waitForExistence(timeout: 20) {
                resume = (play.value as? String) ?? "-"
            }
            shot("step-243-page")
        }
        step(
            243,
            read && inRow && resume.hasPrefix("Resume from"),
            "pill '\(pillValue(a))'; the long film in Continue watching \(inRow); its page '\(resume)'; the short film on the shelf \(shortOn)"
        )
        done(
            "place",
            inRow && shortOn,
            "the long film counted from its kept place: in Continue watching \(inRow); short on the shelf \(shortOn)"
        )
    }

    // MARK: 244: no stop time, then 1 hour 30 minutes from the pill: the time left once, falling a minute with no tap;

    // then lifted on the trial PIN: the rows as before

    func testY244() {
        let a = launch()
        home(a)
        sleep(4)
        let none = pillLabel(a) == Self.family && pillValue(a).isEmpty && text(a, "hw.stop.left") == nil
        let before = drawn(a)
        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row' AND label == '1 hour 30 minutes'")).firstMatch
        guard row.waitForExistence(timeout: 10) else {
            step(244, false, "no '1 hour 30 minutes' on the sheet")
            return
        }

        row.tap()
        print("HWTIME 244 tap=\(now)")
        _ = waitFor(10) { pillValue(a).hasPrefix("Stops at") }
        let first = waitFor(10) { text(a, "hw.stop.left") != nil } ? (text(a, "hw.stop.left") ?? "-") : "-"
        let t0 = Date()
        let count = a.descendants(matching: .any).matching(identifier: "hw.stop.left").count
        let ribbon = (a.descendants(matching: .any)["hw.stop.ribbon"].firstMatch.value as? String) ?? "-"
        shot("step-244")
        let fell = waitFor(66) { text(a, "hw.stop.left") == "1 hour 29 minutes left" }
        let fellAt = Date().timeIntervalSince(t0)
        print("HWTIME 244 fell=\(now)")
        shot("step-244-fell")
        let during = drawn(a)
        // not on a film's page
        var onPage = true
        let poster = a.staticTexts.matching(NSPredicate(format: "label == %@", short)).firstMatch
        if poster.exists {
            poster.tap()
            _ = a.buttons["Play"].firstMatch.waitForExistence(timeout: 20)
            sleep(1)
            onPage = text(a, "hw.stop.left") != nil
            shot("step-244-page")
            a.navigationBars.buttons.firstMatch.tap()
            sleep(1)
        }
        step(
            244,
            none && first == "1 hour 30 minutes left" && count == 1 && fell && fellAt <= 61 && !onPage,
            "none before \(none); '\(first)' (\(count) on the shelf, ribbon \(ribbon)); '1 hour 29 minutes left' \(fell) after "
                + String(format: "%.1f s", fellAt) + " with no tap; on a film's page \(onPage)"
        )

        // lifted on the trial PIN: the rows as they were before it was set
        home(a)
        pill(a).tap()
        let lift = a.buttons.matching(NSPredicate(format: "identifier == 'hw.stop.row' AND label == 'No stop time'")).firstMatch
        var after = "-"
        if lift.waitForExistence(timeout: 10), pin.count == 4 {
            lift.tap()
            _ = a.descendants(matching: .any)["hw.pad.dots"].firstMatch.waitForExistence(timeout: 8)
            for d in pin {
                let k = a.buttons["hw.pad.\(d)"].firstMatch
                var n = 0
                while !k.exists || !k.isHittable, n < 6 {
                    a.swipeUp()
                    n += 1
                }
                if n > 0 {
                    sleep(1)
                }
                k.tap()
                usleep(400_000)
            }
            _ = waitFor(40) { pillValue(a).isEmpty && !a.staticTexts["hw.stop.head"].exists }
            home(a)
            _ = waitFor(15) { drawn(a) == before }
            after = drawn(a)
        }
        shot("step-244-lifted")
        done(
            "lift",
            after == before && pillValue(a).isEmpty,
            "rows before '\(before)', under 1 hour 30 minutes '\(during)', lifted on the trial PIN '\(after)'"
        )
    }

    // MARK: 245 and 246: on ten minutes, the number falls one a minute, never rises, then the last five, to the last minute

    func testY245() {
        let (a, read) = launchStopped()
        home(a)
        var seen: [String] = []
        var at: [String] = []
        let end = Date().addingTimeInterval(TimeInterval(env["HW_READ"] ?? "660") ?? 660)
        while Date() < end {
            let w = text(a, "hw.stop.left") ?? "none"
            if w != seen.last {
                seen.append(w)
                at.append(now)
                print("HWTIME 245 '\(w)'=\(now)")
                if w == "10 minutes left" || w == "9 minutes left" {
                    shot("step-245-" + w.replacing(" ", with: "-"))
                }
                if w.hasPrefix("Last") {
                    shot("step-246-" + w.replacing(" ", with: "-"))
                }
            }
            if w == "none", seen.contains("Last minute") {
                break
            }
            usleep(500_000)
        }
        let minutes = seen.compactMap { w -> Int? in
            if w == "Last minute" {
                return 1
            }
            if w.hasPrefix("Last ") {
                return Int(w.split(separator: " ")[1])
            }
            if w.hasSuffix(" minutes left") {
                return Int(w.split(separator: " ")[0])
            }
            return nil
        }
        let falls = zip(minutes, minutes.dropFirst()).allSatisfy { $0 - $1 == 1 }
        let ok245 = read && seen.first == "10 minutes left" && seen.dropFirst().first == "9 minutes left" && falls
        let lastFive = ["Last 5 minutes", "Last 4 minutes", "Last 3 minutes", "Last 2 minutes", "Last minute"]
        let ok246 = lastFive.allSatisfy(seen.contains) && seen.filter { $0 != "none" }
            .allSatisfy { $0 != "0 minutes left" && $0 != "Last 0 minutes" }
            && (seen.firstIndex(of: "Last 5 minutes") ?? 99) < (seen.firstIndex(of: "Last minute") ?? 0)
        step(245, ok245, "read in order: \(seen.prefix(3).joined(separator: ", ")); each fall one minute \(falls), never rose")
        step(246, ok246, "then: \(seen.dropFirst(4).joined(separator: ", "))")
    }

    // MARK: 247: on ten minutes, the long film by its link

    func testY247() {
        let (a, read) = launchStopped()
        guard let id = env["HW_LONG_ID"], let url = URL(string: "hearthwatch://item/\(id)") else {
            step(247, false, "no film id handed to the test")
            return
        }

        home(a)
        a.open(url)
        let line = a.descendants(matching: .any)["hw.stop.toolong"].firstMatch
        let shown = line.waitForExistence(timeout: 25)
        sleep(2)
        let askLine = text(a, "hw.stop.ask")
        let title = a.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", long)).firstMatch.exists
        let play = a.buttons["Play"].exists
        let resume = screenWords(a).contains("resume from")
        let send = screenWords(a).contains("living room")
        shot("step-247")
        step(
            247,
            read && shown && line.label == Self.tooLong && askLine == Self.ask && title && !play && !resume && !send,
            "'\(shown ? line.label : "-")' / '\(askLine ?? "-")'; its title \(title); Play \(play); Resume from \(resume); Send to the living room TV \(send)"
        )
    }

    // MARK: 248: on five minutes, the short film goes once it no longer fits, and line 50's two lines where the rows were

    func testY248() {
        let (a, read) = launchStopped()
        home(a)
        let shortOn = waitFor(10) { titled(a, short) }
        let others = a.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@", long, mid)).count
        shot("step-248-before")
        print("HWTIME 248 short-on=\(now) \(shortOn)")
        let gone = waitFor(TimeInterval(env["HW_WAIT"] ?? "330") ?? 330) { !titled(a, short) }
        print("HWTIME 248 short-gone=\(now) \(gone)")
        let line = waitFor(15) { text(a, "hw.stop.nothing") != nil }
        sleep(1)
        let nothing = text(a, "hw.stop.nothing")
        let askLine = text(a, "hw.stop.ask")
        let left = text(a, "hw.stop.left") ?? "-"
        let pillOn = pill(a).exists && pillValue(a).hasPrefix("Stops at")
        let posters = drawn(a)
        shot("step-248")
        let ok = read && shortOn && others == 0 && gone && line && nothing == Self.nothing && askLine == Self.ask && pillOn
            && left.hasPrefix("Last") && posters.hasSuffix(" 0 posters")
        step(
            248,
            ok,
            "short on first \(shortOn), long and \(mid) on screen \(others); gone \(gone); '\(nothing ?? "-")' / '\(askLine ?? "-")'; "
                + "pill '\(pillValue(a))', time left '\(left)'; drawn '\(posters)'"
        )
        done("nothing fits", ok, "line 50's two lines and no poster")
    }
}
