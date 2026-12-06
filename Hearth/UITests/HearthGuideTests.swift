//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthGuideTests.swift: USER-SCRIPT.md section 5e group U (the guide as a list on the phone) and the
// amended steps 144, 148 and 151 of group N, for order 2026-11-21-1902-DHA [via Archiver]. Ours, MPL-2.0.
// Driven by tools/walk_dha.sh, one test a step, as the trial person Unfiltered on the trial PIN, 204 in Family mode, 205
// as the pinned stand-in. A channel is found by its place in the list, never by a name: a name or a programme's title
// read off the screen is held in the test's memory, or in the walk's held folder on the Mac (HW_HELD, removed by the
// walk's trap), and is never printed. The no-listing row is the walk's own fixture channel (HW_FIXTURE, a name of the
// walk's own making). The trial PIN arrives as HW_PIN (never printed).
// Lines the walk reads: HWSTEP <n> PASS|FAIL|SKIP (...), HWTIME <n> ..., HWWORDS page=<p> texts=<n> forbidden=<n> record=<n>.
//

import ObjectiveC
import XCTest

final class HearthGuideTests: XCTestCase {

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

    // MARK: words (the script's, letter for letter)

    private static let row = "Live TV"
    private static let family = "Family: up to PG"
    private static let untilFive = "Unfiltered until 05:00"
    private static let noGuide = "No guide for this channel yet."
    private static let nothingNext = "Next: nothing listed yet."
    private static let familyLink = "Live TV is not shown in Family mode."
    private static let familySearch = "Family mode is on. Some films are not shown."

    // MARK: helpers

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func step(_ n: Int, _ verdict: String, _ detail: String) {
        print("HWSTEP \(n) \(verdict) (\(detail))")
    }

    private func step(_ n: Int, _ ok: Bool, _ detail: String) {
        step(n, ok ? "PASS" : "FAIL", detail)
    }

    private func held(_ key: String) -> String? {
        guard let dir = env["HW_HELD"] else { return nil }

        return (try? String(contentsOfFile: dir + "/" + key, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func hold(_ key: String, _ value: String) {
        guard let dir = env["HW_HELD"] else { return }

        try? value.write(toFile: dir + "/" + key, atomically: true, encoding: .utf8)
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

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        if env["HW_AT_HOME"] == "1" {
            a.launchArguments += ["-hwAtHome"]
        }
        a.launchArguments += extra
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    private func unfiltered(_ a: XCUIApplication) -> Bool {
        if !pill(a).exists {
            tab(a, "Home")
        }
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

    private func toFamily(_ a: XCUIApplication) -> Bool {
        if !pill(a).exists {
            tab(a, "Home")
        }
        if waitPill(a, Self.family, 3) {
            return true
        }
        guard pill(a).exists else { return false }

        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Up to PG'")).firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }

        row.tap()
        return waitPill(a, Self.family, 20)
    }

    private func tab(_ a: XCUIApplication, _ name: String) {
        let t = a.tabBars.buttons[name].firstMatch
        guard t.waitForExistence(timeout: 10) else { return }

        t.tap()
        sleep(1)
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
            .compactMap { Range($0.range(at: 1), in: d).map { String(d[$0]) } }
            .filter { !$0.isEmpty }
    }

    private static let banned = try? NSRegularExpression(
        pattern: "\\b(jellyfin|swiftfin|servers?|tokens?|transcod\\w*|polic(y|ies)|tuners?|playlists?|iptv|m3u8?|epg|xmltv)\\b",
        options: [.caseInsensitive]
    )
    private static let record = try? NSRegularExpression(pattern: "\\b(record\\w*|remind\\w*)", options: [.caseInsensitive])

    private static func hits(_ re: NSRegularExpression?, _ seen: Set<String>) -> Int {
        seen.count(where: { t in re?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil })
    }

    @discardableResult
    private func words(_ page: String, _ seen: Set<String>) -> (Int, Int) {
        let f = Self.hits(Self.banned, seen), r = Self.hits(Self.record, seen)
        print("HWWORDS page=\(page) texts=\(seen.count) forbidden=\(f) record=\(r)")
        return (f, r)
    }

    private func liveRow(_ a: XCUIApplication, wait: TimeInterval = 15) -> XCUIElement? {
        let row = a.descendants(matching: .any).matching(NSPredicate(format: "label == %@", Self.row)).firstMatch
        return row.waitForExistence(timeout: wait) ? row : nil
    }

    /// One row of the guide, from one snapshot of the screen: the name and the lines under it, and where it is drawn.
    private struct Row {
        var name: String
        var frame: CGRect
        var now: String?
        var next: String?
        var none: String?
        var heart = false

        var complete: Bool {
            (now != nil && next != nil && none == nil) || (none != nil && now == nil && next == nil)
        }

        var listed: Bool {
            now != nil
        }
    }

    /// The rows drawn on the screen, top to bottom (the guide's own identifiers; content area only).
    private func rows(_ a: XCUIApplication) -> [Row] {
        guard let snap = try? a.snapshot() else { return [] }

        var all: [XCUIElementSnapshot] = []
        func walk(_ s: XCUIElementSnapshot) {
            all.append(s)
            s.children.forEach(walk)
        }
        walk(snap)
        let tabY = all.filter { $0.elementType == .tabBar }.map(\.frame.minY).min() ?? snap.frame.maxY
        let barY = all.filter { $0.elementType == .navigationBar }.map(\.frame.maxY).max() ?? 0
        let ids: Set<String> = ["hw.guide.name", "hw.guide.now", "hw.guide.next", "hw.guide.none", "hw.guide.heart"]
        let found = all
            .filter { ids.contains($0.identifier) && $0.frame.height > 0 && $0.frame.minY >= barY - 2 && $0.frame.maxY <= tabY + 2 }
            .sorted { $0.frame.minY < $1.frame.minY }
        var out: [Row] = []
        for s in found {
            switch s.identifier {
            case "hw.guide.name":
                out.append(Row(name: s.label, frame: s.frame))

            case "hw.guide.heart":
                // the heart sits on the logo, a little above the name's line
                if let i = out.lastIndex(where: { abs($0.frame.minY - s.frame.minY) < 60 }) {
                    out[i].heart = true
                } else {
                    out.append(Row(name: "", frame: s.frame, heart: true))
                }

            default:
                guard !out.isEmpty else { continue }

                let i = out.count - 1
                if s.identifier == "hw.guide.now" {
                    out[i].now = s.label
                }
                if s.identifier == "hw.guide.next" {
                    out[i].next = s.label
                }
                if s.identifier == "hw.guide.none" {
                    out[i].none = s.label
                }
                out[i].frame = out[i].frame.union(s.frame)
            }
        }
        // a heart read before its row's name belongs to the row below it
        var merged: [Row] = []
        var pendingHeart = false
        for r in out {
            if r.name.isEmpty {
                pendingHeart = true
                continue
            }
            var r = r
            if pendingHeart {
                r.heart = true
                pendingHeart = false
            }
            merged.append(r)
        }
        // a row cut by the tab bar at the foot of the screen is not drawn whole yet: left out
        while let last = merged.last, !last.complete, last.frame.maxY > tabY - 90 {
            merged.removeLast()
        }
        return merged
    }

    private func logos(_ a: XCUIApplication) -> Int {
        a.descendants(matching: .any).matching(identifier: "hw.guide.logo").allElementsBoundByIndex.count(where: { $0.frame.height > 30 })
    }

    private func tapRow(_ a: XCUIApplication, _ r: Row) {
        a.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.frame.midX, dy: r.frame.midY)).tap()
    }

    /// Media, then Live TV; the ms from the tap until the first screen of rows is drawn whole (3 rows or more).
    private func openGuide(_ a: XCUIApplication) -> (Bool, Int) {
        tab(a, "Media")
        guard let row = liveRow(a) else { return (false, -1) }

        row.tap()
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 20 {
            let r = rows(a)
            if r.count >= 3, r.allSatisfy(\.complete) {
                return (true, Int(Date().timeIntervalSince(t0) * 1000))
            }
            usleep(100_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000))
    }

    /// Every row of the list, read down screen by screen (the names stay in memory).
    private func allRows(_ a: XCUIApplication, screens: Int = 20) -> [Row] {
        var seen: [Row] = []
        // one read more than swipes: the screen after the last swipe is read too (DHA rerun 2026-11-23: 54 channels ran
        // past 12 screens and the last rows were never read)
        for k in 0 ... screens {
            let before = seen.count
            for r in rows(a) {
                if let i = seen.firstIndex(where: { $0.name == r.name }) {
                    // a row first read with its lines still under the tab bar: the whole sighting takes its place
                    if !seen[i].complete, r.complete {
                        seen[i] = r
                    }
                } else {
                    seen.append(r)
                }
            }
            if seen.count == before || k == screens {
                break
            }
            a.swipeUp()
            sleep(1)
        }
        return seen
    }

    /// Scroll the list until a row of that name is on screen in the upper part; nil when the list ends first.
    private func findRow(_ a: XCUIApplication, _ name: String, screens: Int = 12) -> Row? {
        for _ in 0 ..< screens {
            if let r = rows(a).first(where: { $0.name == name }) {
                if r.frame.maxY > a.windows.firstMatch.frame.height * 0.7 {
                    let w = a.windows.firstMatch
                    w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                        .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
                    sleep(1)
                    return rows(a).first(where: { $0.name == name })
                }
                return r
            }
            a.swipeUp()
            sleep(1)
        }
        return nil
    }

    private func playerOpen(_ a: XCUIApplication) -> Bool {
        a.buttons["closePlayerButton"].exists || a.otherElements["videoPlayer"].exists
    }

    private func closePlayer(_ a: XCUIApplication) {
        for _ in 0 ..< 6 {
            guard playerOpen(a) else { break }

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

    /// A tap on a row; the ms to a moving picture (the player open, the getting-ready line gone), whether a page with
    /// Play or a card came first, and the not-answering line if it showed.
    private func playRow(
        _ a: XCUIApplication,
        _ r: Row,
        seconds: TimeInterval = 60
    ) -> (ok: Bool, ms: Int, pageFirst: Bool, notAnswering: Bool) {
        // a list still gliding from a swipe takes the first tap as a stop: let it settle, read the row's place again
        sleep(2)
        let r = rows(a).first { $0.name == r.name } ?? r
        tapRow(a, r)
        let t0 = Date()
        var pageFirst = false
        let line = a.descendants(matching: .any).matching(identifier: "hw.play.line").firstMatch
        sleep(2)
        while Date().timeIntervalSince(t0) < seconds {
            if a.buttons["Play"].exists, !playerOpen(a) {
                pageFirst = true
            }
            if line.exists, line.label.hasPrefix("This channel is not answering") {
                return (false, Int(Date().timeIntervalSince(t0) * 1000), pageFirst, true)
            }
            if playerOpen(a), !line.exists {
                return (true, Int(Date().timeIntervalSince(t0) * 1000), pageFirst, false)
            }
            usleep(250_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000), pageFirst, false)
    }

    private static let nowRE = try! NSRegularExpression(pattern: "^Now: (.+), until (\\d{1,2}:\\d{2} [AP]M)$")
    private static let nextRE = try! NSRegularExpression(pattern: "^Next: (.+), (\\d{1,2}:\\d{2} [AP]M)$")

    private static func parse(_ re: NSRegularExpression, _ s: String?) -> (String, String)? {
        guard let s, let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges == 3,
              let r1 = Range(m.range(at: 1), in: s), let r2 = Range(m.range(at: 2), in: s)
        else { return nil }

        return (String(s[r1]), String(s[r2]))
    }

    /// "7:30 PM" as the next such moment around now (a time up to 12 hours behind the clock is read as today's).
    private static func moment(_ t: String, near now: Date = Date()) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        guard let tod = f.date(from: t) else { return nil }

        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: tod)
        guard var d = cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: now) else { return nil }

        if d < now.addingTimeInterval(-12 * 3600) {
            d = d.addingTimeInterval(86400)
        }
        if d > now.addingTimeInterval(12 * 3600) {
            d = d.addingTimeInterval(-86400)
        }
        return d
    }

    private func search(_ a: XCUIApplication, _ text: String) -> Bool {
        tab(a, "Search")
        tab(a, "Search")
        let field = a.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { return false }

        field.tap()
        if let v = field.value as? String, !v.isEmpty, v != field.placeholderValue {
            field.buttons.firstMatch.tap()
        }
        field.typeText(text)
        return true
    }

    /// A channel's page, from Search by the name held (search finds channels).
    private func openPage(_ a: XCUIApplication, _ name: String) -> Bool {
        // the name up to its first bracket (the house's search reads words, not a picture size in brackets)
        let words = name.components(separatedBy: " (").first ?? name
        guard search(a, words.count >= 3 ? words : name) else { return false }

        let t0 = Date()
        var hit: XCUIElement?
        while hit == nil, Date().timeIntervalSince(t0) < 20 {
            hit = a.staticTexts
                .matching(NSPredicate(format: "label == %@", name))
                .allElementsBoundByIndex
                .first { $0.frame.minY > 150 && $0.isHittable }
            if hit == nil {
                usleep(400_000)
            }
        }
        guard let hit else { return false }

        hit.tap()
        sleep(2)
        return a.navigationBars.firstMatch.waitForExistence(timeout: 15)
    }

    private func heart(_ a: XCUIApplication, on: Bool) -> Bool {
        let want = on ? "add to favorite" : "remove from favorite"
        let b = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", want)).firstMatch
        guard b.waitForExistence(timeout: 15) else { return false }

        b.tap()
        sleep(2)
        let done = on ? "remove from favorite" : "add to favorite"
        return a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", done)).firstMatch.waitForExistence(timeout: 10)
    }

    private func back(_ a: XCUIApplication) {
        let b = a.navigationBars.buttons.firstMatch
        if b.exists, b.isHittable {
            b.tap()
            sleep(1)
        }
    }

    /// No programme's title (the held one, and any "Now: " or "Next: " line) on the screen.
    private func titleLeaks(_ a: XCUIApplication, _ title: String?) -> Int {
        labels(a).count { l in
            l.hasPrefix("Now: ") || l.hasPrefix("Next: ") || l == Self.noGuide || (title.map { !$0.isEmpty && l.contains($0) } ?? false)
        }
    }

    // MARK: N, amended

    func testN144Guide() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, ms) = openGuide(a)
        let r = rows(a)
        let pics = logos(a)
        shot("step-144")
        words("guide", Set(labels(a)))
        print("HWTIME 144 drawn=\(drawn) ms=\(ms) rows=\(r.count) logos=\(pics)")
        step(
            144,
            unf && drawn && ms <= 3000 && r.count >= 3 && pics >= r.count && r.allSatisfy { !$0.name.isEmpty },
            "Unfiltered \(unf); the guide's first screen drawn in \(ms) ms, \(r.count) rows, \(pics) logos, every row a name"
        )
    }

    func testN148Heart() {
        heartStep(148)
    }

    func testN151Page() {
        let a = launch()
        let unf = unfiltered(a)
        guard let fixture = env["HW_FIXTURE"], let listed = held("listed") else {
            step(151, false, "Unfiltered \(unf); no fixture name or no listed channel held from step 194")
            return
        }

        let p1 = openPage(a, fixture)
        let none = a.staticTexts["hw.guide.none"].firstMatch
        let noneOK = none.waitForExistence(timeout: 15) && none.label == Self.noGuide
        let nowOnFixture = a.staticTexts["hw.guide.now"].firstMatch.exists
        shot("step-151-none")
        back(a)
        let p2 = openPage(a, listed)
        let now = a.staticTexts["hw.guide.now"].firstMatch
        let nowOK = now.waitForExistence(timeout: 15) && now.label.hasPrefix("Now: ")
        let next = a.staticTexts["hw.guide.next"].firstMatch
        let nextOK = next.exists && next.label.hasPrefix("Next: ")
        let noneOnListed = a.staticTexts.matching(NSPredicate(format: "label == %@", Self.noGuide)).firstMatch.exists
        shot("step-151-listed")
        let (f, r) = words("channel-pages", Set(labels(a)))
        step(
            151,
            unf && p1 && noneOK && !nowOnFixture && p2 && nowOK && nextOK && !noneOnListed,
            "Unfiltered \(unf); the fixture's page \(p1) reads the no-guide words \(noneOK) (a Now line \(nowOnFixture)); a listed channel's page "
                + "\(p2) reads Now \(nowOK) and Next \(nextOK), the no-guide words \(noneOnListed); forbidden \(f), record \(r)"
        )
    }

    // MARK: U. The guide as a list

    func testU193List() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, ms) = openGuide(a)
        let r = rows(a)
        let incomplete = r.count { !$0.complete }
        shot("step-193")
        words("guide", Set(labels(a)))
        print("HWTIME 193 drawn=\(drawn) ms=\(ms) rows=\(r.count) listed=\(r.count(where: \.listed)) none=\(r.count { $0.none != nil })")
        step(
            193,
            unf && drawn && ms <= 3000 && r.count >= 3 && incomplete == 0 && logos(a) >= r.count,
            "Unfiltered \(unf); the first screen drawn in \(ms) ms, \(r.count) rows (with a listing \(r.count(where: \.listed)), "
                + "the no-guide words \(r.count { $0.none != nil })), rows with neither \(incomplete)"
        )
    }

    func testU194Lines() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        let all = allRows(a)
        let clock = Date()
        let listed = all.filter(\.listed)
        var bad = 0, badNow = 0, badNext = 0, ended = 0, early = 0
        for r in listed {
            guard let (_, until) = Self.parse(Self.nowRE, r.now), let end = Self.moment(until, near: clock) else { badNow += 1
                continue
            }

            if r.next == Self.nothingNext {
                if end <= clock {
                    ended += 1
                }
                continue
            }
            guard let (_, at) = Self.parse(Self.nextRE, r.next), let start = Self.moment(at, near: clock) else { badNext += 1
                continue
            }

            if end <= clock.addingTimeInterval(-60) {
                ended += 1
            }
            if start < end {
                early += 1
            }
        }
        bad = badNow + badNext + ended + early
        print("HWTIME 194 now_not_as_script=\(badNow) next_not_as_script=\(badNext) ended=\(ended) next_before_end=\(early)")
        // the walk's programme: a title on now that no channel's name shares (steps 201, 204 to 207), and a listed channel
        let names = Set(all.map(\.name))
        let pick = listed.compactMap { Self.parse(Self.nowRE, $0.now)?.0 }.first { !names.contains($0) && $0.count >= 4 }
        if let pick {
            hold("programme", pick)
        }
        if let first = listed.first {
            hold("listed", first.name)
        }
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        sleep(1)
        shot("step-194")
        step(
            194,
            unf && listed.count >= 1 && bad == 0 && pick != nil,
            "Unfiltered \(unf); \(all.count) rows read, \(listed.count) with a listing, lines not as the script's or times out of order \(bad); "
                + "a programme held \(pick != nil)"
        )
    }

    private func heartStep(_ n: Int) {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        let firstScreen = Set(rows(a).map(\.name))
        for _ in 0 ..< 3 {
            a.swipeUp()
            sleep(1)
        }
        guard let pick = rows(a).filter({ !firstScreen.contains($0.name) && !$0.heart }).last else {
            step(n, false, "Unfiltered \(unf); no channel below the first screen")
            return
        }

        let name = pick.name
        let paged = openPage(a, name)
        let hearted = paged && heart(a, on: true)
        shot("step-\(n)-page")
        back(a)
        tab(a, "Media")
        back(a)
        tab(a, "Media")
        _ = openGuide(a)
        let first = rows(a).first
        let isFirst = first?.name == name
        let lines = first?.complete ?? false
        shot("step-\(n)")
        // the heart taken off again, so the next steps read the list as it was
        let unheart = openPage(a, name) && heart(a, on: false)
        step(
            n,
            unf && hearted && isFirst && lines,
            "Unfiltered \(unf); a channel below the first screen hearted on its page \(hearted); the first row of the guide on opening "
                + "again \(isFirst), with its lines \(lines), the heart on its logo \(first?.heart ?? false); heart taken off after \(unheart)"
        )
    }

    func testU195Heart() {
        heartStep(195)
    }

    func testU196Play() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        guard let r = rows(a).first(where: \.listed) else {
            step(196, false, "Unfiltered \(unf); no row with a listing on the first screen")
            return
        }

        let p = playRow(a, r)
        sleep(3)
        shot("step-196")
        print("HWTIME 196 ok=\(p.ok) ms=\(p.ms) page_first=\(p.pageFirst)")
        closePlayer(a)
        step(
            196,
            unf && p.ok && p.ms <= 30000 && !p.pageFirst,
            "Unfiltered \(unf); a row with a listing tapped: the player up with no getting-ready line in \(p.ms) ms; a page or card first \(p.pageFirst)"
        )
    }

    func testU197NoGuide() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        guard let fixture = env["HW_FIXTURE"] else {
            step(197, false, "no fixture name")
            return
        }

        let fr = findRow(a, fixture)
        let screen = rows(a)
        let idx = screen.firstIndex { $0.name == fixture }
        let words = fr?.none == Self.noGuide && fr?.now == nil && fr?.next == nil
        let neighbours = idx.map { $0 > 0 || $0 < screen.count - 1 } ?? false
        let logoOK = logos(a) >= screen.count
        shot("step-197-row")
        // the fixture is at a documentation address that never answers (step 149's); the play half is a real channel
        // the house has no listing for, by its place: the first such row of the list
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        sleep(1)
        var real: Row?
        for _ in 0 ... 20 {
            real = rows(a)
                .first { $0.none != nil && $0.name != fixture && $0.complete && $0.frame.maxY < a.windows.firstMatch.frame.height * 0.85 }
            if real != nil {
                break
            }
            a.swipeUp()
            sleep(1)
        }
        var p: (ok: Bool, ms: Int, pageFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        if let real {
            p = playRow(a, real)
        }
        sleep(3)
        shot("step-197-play")
        closePlayer(a)
        print("HWTIME 197 play_ok=\(p.ok) ms=\(p.ms)")
        step(
            197,
            unf && words && neighbours && logoOK && p.ok && p.ms <= 30000,
            "Unfiltered \(unf); the walk's fixture row reads the no-guide words exactly \(words), among other rows \(neighbours), logos \(logoOK); "
                + "a real channel with no listing tapped: a picture in \(p.ms) ms (\(p.ok)), not answering \(p.notAnswering)"
        )
    }

    func testU198Short() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        let all = allRows(a)
        guard let short = all.first(where: { $0.next == Self.nothingNext }) else {
            shot("step-198")
            step(
                198,
                "SKIP",
                "Unfiltered \(unf); \(all.count) rows read, none whose listing ends with what is on now, and the walk recipe has no listings of its own making on the house"
            )
            return
        }

        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        let r = findRow(a, short.name)
        shot("step-198")
        var p: (ok: Bool, ms: Int, pageFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        if let r {
            p = playRow(a, r)
        }
        closePlayer(a)
        let nowOK = Self.parse(Self.nowRE, r?.now) != nil
        // the walk's own channels are at a documentation address that never answers (order DPU, as step 149's fixture):
        // the tap has played when the player came up for the row at once, with a picture or with the house's
        // not-answering line for it; a picture from a row is steps 196's and 197's, on real channels
        let played = p.ok || p.notAnswering
        step(
            198,
            unf && r != nil && nowOK && r?.next == Self.nothingNext && played && !p.pageFirst && p.ms <= 30000,
            "Unfiltered \(unf); a row reading Next: nothing listed yet. exactly, found by its place, its Now line in the script's shape \(nowOK); "
                + "a tap: the player up for it in \(p.ms) ms, a picture \(p.ok), the not-answering line of its documentation address \(p.notAnswering), "
                + "a page or card first \(p.pageFirst)"
        )
    }

    func testU199Series() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        guard let series = env["HW_SERIES"], let episode = env["HW_EPISODE"], !series.isEmpty, !episode.isEmpty else {
            step(199, false, "the walk recipe gave no series title or episode name")
            return
        }

        let all = allRows(a)
        // the one-series channel, by its place: the row whose programme on now is the episode the walk recipe placed
        let hits = all.filter { Self.parse(Self.nowRE, $0.now)?.0 == episode }
        guard hits.count == 1, let r = hits.first else {
            shot("step-199")
            step(199, false, "Unfiltered \(unf); \(all.count) rows read, rows whose Now line holds the walk's episode \(hits.count), not 1")
            return
        }

        let now = Self.parse(Self.nowRE, r.now)
        let next = Self.parse(Self.nextRE, r.next)
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        a.swipeDown()
        _ = findRow(a, r.name)
        shot("step-199")
        let nowOK = now?.0 == episode
        let nextOK = next?.0 == series
        // no name on either line that the listing does not hold: the series' title never on the Now line, the episode's
        // never on the Next line, and neither line carries more than the one name
        let clean = !(r.now ?? "").contains(series) && !(r.next ?? "").contains(episode)
        let elsewhere = all.count { $0.name != r.name && (($0.now ?? "") + ($0.next ?? "")).contains(episode) }
        step(
            199,
            unf && nowOK && nextOK && clean && elsewhere == 0,
            "Unfiltered \(unf); \(all.count) rows read; the one-series row by its place: the Now line the episode's name the walk recipe gave \(nowOK), "
                + "the Next line the series' title alone \(nextOK), no name on either the listing does not hold \(clean); the episode on another row \(elsewhere)"
        )
    }

    func testU200Turn() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        let most = TimeInterval(Int(env["HW_TURN_MAX"] ?? "") ?? 1900)
        let clock = Date()
        // the row on the first screen whose programme ends soonest (the turning channel, by its place)
        let cands = rows(a)
            .compactMap { r -> (Row, Date, String)? in
                guard let (_, until) = Self.parse(Self.nowRE, r.now), let end = Self.moment(until, near: clock),
                      let (nextName, _) = Self.parse(Self.nextRE, r.next), end > clock.addingTimeInterval(20)
                else { return nil }

                return (r, end, nextName)
            }
            .sorted { $0.1 < $1.1 }
        guard let (r, end, nextName) = cands.first else {
            step(200, false, "Unfiltered \(unf); no row with a Now and a Next line on the first screen")
            return
        }
        guard end.timeIntervalSince(clock) <= most else {
            step(
                200,
                "SKIP",
                "Unfiltered \(unf); the soonest programme end on the first screen is \(Int(end.timeIntervalSince(clock))) s away, past the walk's \(Int(most)) s"
            )
            return
        }

        print("HWTIME 200 wait_s=\(Int(end.timeIntervalSince(clock)))")
        var turnedAt: Date?
        while Date() < end.addingTimeInterval(90) {
            if Date() >= end, let now = rows(a).first(where: { $0.name == r.name })?.now, let (title, _) = Self.parse(Self.nowRE, now),
               title == nextName
            {
                turnedAt = Date()
                break
            }
            sleep(5)
        }
        shot("step-200")
        let after = turnedAt.map { Int($0.timeIntervalSince(end)) } ?? -1
        print("HWTIME 200 turned_after_s=\(after)")
        step(
            200,
            unf && turnedAt != nil && after <= 60,
            "Unfiltered \(unf); the row of the soonest end left open with no tap and no pull: its Now line read the programme its Next line read "
                + "\(after) s after the end"
        )
    }

    func testU201Search() {
        let a = launch()
        let unf = unfiltered(a)
        guard let title = held("programme") else {
            step(201, false, "Unfiltered \(unf); no programme held from step 194")
            return
        }

        let typed = search(a, title)
        sleep(6)
        let field = a.searchFields.firstMatch.frame
        // the shelf line that names what was typed is not a result
        let hits = a.staticTexts.allElementsBoundByIndex.count {
            $0.frame.minY > field.maxY && $0.label.contains(title) && !$0.label.hasPrefix("Nothing on the shelf for '")
        }
        shot("step-201")
        words("search-programme", Set(labels(a)))
        step(201, unf && typed && hits == 0, "Unfiltered \(unf); a programme's title typed in full: results carrying it \(hits)")
    }

    func testU202NoRecord() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openGuide(a)
        let (_, lr) = words("guide", Set(labels(a)))
        shot("step-202-list")
        guard let r = rows(a).first(where: \.listed) else {
            step(202, false, "Unfiltered \(unf); no listed row")
            return
        }

        let name = r.name
        let p = playRow(a, r)
        sleep(10)
        var menuSeen = Set(labels(a))
        var opened = false
        for _ in 0 ..< 4 {
            let menu = a.buttons["Menu"].firstMatch
            if !(menu.exists && menu.isHittable) {
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                _ = menu.waitForExistence(timeout: 3)
            }
            if menu.exists, menu.isHittable {
                menuSeen.formUnion(labels(a))
                menu.tap()
                sleep(1)
                opened = true
                menuSeen.formUnion(labels(a))
                break
            }
        }
        shot("step-202-player")
        let (_, mr) = words("player-menu", menuSeen)
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        sleep(1)
        closePlayer(a)
        let paged = openPage(a, name)
        sleep(2)
        var pageSeen = Set(labels(a))
        a.swipeUp()
        sleep(1)
        pageSeen.formUnion(labels(a))
        shot("step-202-page")
        let (_, pr) = words("channel", pageSeen)
        step(
            202,
            unf && lr == 0 && mr == 0 && pr == 0 && opened && paged && p.ok,
            "Unfiltered \(unf); Record or remind on the list \(lr), the player and its menu \(mr) (menu opened \(opened), played \(p.ok)), "
                + "the channel's page \(pr) (opened \(paged))"
        )
    }

    /// Run in the background by the walk, which sets the trial slot's return a minute ahead once "open" is printed.
    func testU203Return() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, _) = openGuide(a)
        print("HWTIME 203 open=\(drawn) unfiltered=\(unf) at=\(Date().timeIntervalSince1970)")
        let line = a.staticTexts["hw.guide.family"].firstMatch
        let title = held("programme")
        var at: TimeInterval = 0
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 420 {
            if line.exists {
                at = Date().timeIntervalSince1970
                break
            }
            usleep(500_000)
        }
        let said = line.exists ? line.label : "-"
        let leaks = titleLeaks(a, title)
        shot("step-203")
        tab(a, "Home")
        let fam = waitPill(a, Self.family, 20)
        print("HWTIME 203 family-at=\(at) (\(at > 0))")
        step(
            203,
            unf && drawn && said == Self.familyLink && leaks == 0 && fam,
            "Unfiltered \(unf), the list open \(drawn); with no tap the list closed to line 29's sentence \(said == Self.familyLink); "
                + "programme lines or titles left \(leaks); the pill Family: up to PG \(fam)"
        )
    }

    func testU204Family() {
        let a = launch()
        let fam = toFamily(a)
        tab(a, "Media")
        sleep(2)
        let noRow = liveRow(a, wait: 5) == nil
        shot("step-204-media")
        let title = held("programme") ?? ""
        var said = "-", under = "-"
        if search(a, title) {
            let nothing = a.staticTexts["hw.search.nothing"].firstMatch
            if nothing.waitForExistence(timeout: 15) {
                sleep(2)
                said = nothing.label
                under = a.staticTexts["hw.search.family"].firstMatch.exists ? a.staticTexts["hw.search.family"].firstMatch.label : "-"
            }
        }
        let field = a.searchFields.firstMatch.frame
        let leakSearch = a.staticTexts
            .allElementsBoundByIndex
            .count { $0.frame.minY > field.maxY && $0.label.contains(title) && $0.label != "Nothing on the shelf for '\(title)'." }
        shot("step-204-search")
        a.terminate()
        let b = launch()
        var leakOpen = 0
        for _ in 0 ..< 20 {
            leakOpen += titleLeaks(b, title)
            leakOpen += b.descendants(matching: .any).matching(identifier: "hw.guide.list").count
            usleep(400_000)
        }
        shot("step-204-open")
        step(
            204,
            fam && noRow && said == "Nothing on the shelf for '\(title)'." && under == Self
                .familySearch && leakSearch == 0 && leakOpen == 0,
            "Family \(fam); no Live TV row \(noRow); search: the shelf line \(said.hasPrefix("Nothing on the shelf for '")), the Family line under it "
                + "\(under == Self.familySearch), the title in results \(leakSearch); on opening again, 20 reads in 8 s: a guide or a title \(leakOpen)"
        )
    }

    func testU205Pinned() {
        let a = launch()
        let fam = waitPill(a, Self.family, 20)
        tab(a, "Media")
        sleep(2)
        let noRow = liveRow(a, wait: 5) == nil
        let noGuide = a.descendants(matching: .any).matching(identifier: "hw.guide.list").count == 0
        shot("step-205-media")
        let title = held("programme") ?? ""
        var said = "-", under = false
        if search(a, title) {
            let nothing = a.staticTexts["hw.search.nothing"].firstMatch
            if nothing.waitForExistence(timeout: 15) {
                sleep(2)
                said = nothing.label
                under = a.staticTexts["hw.search.family"].firstMatch.exists
            }
        }
        let lines = Set(labels(a))
        let saysHidden = lines
            .contains { $0.localizedCaseInsensitiveContains("not shown") || $0.contains("Live TV") || $0.contains("Family mode") }
        let field = a.searchFields.firstMatch.frame
        let leak = a.staticTexts
            .allElementsBoundByIndex
            .count { $0.frame.minY > field.maxY && $0.label.contains(title) && !$0.label.hasPrefix("Nothing on the shelf") }
        shot("step-205-search")
        step(
            205,
            fam && noRow && noGuide && said == "Nothing on the shelf for '\(title)'." && !under && !saysHidden && leak == 0,
            "the pinned stand-in, pill Family \(fam); no Live TV row \(noRow), no guide \(noGuide); search: the shelf line "
                + "\(said.hasPrefix("Nothing on the shelf for '")), a line under it \(under), a line saying something is not shown \(saysHidden), the title in results \(leak)"
        )
    }

    func testU206Home() {
        let a = launch()
        let unf = unfiltered(a)
        tab(a, "Home")
        sleep(3)
        let title = held("programme")
        var leaks = 0
        var seen = Set<String>()
        for _ in 0 ..< 6 {
            leaks += titleLeaks(a, title)
            seen.formUnion(labels(a))
            a.swipeUp()
            sleep(1)
        }
        let onNowRow = seen
            .contains { $0.localizedCaseInsensitiveContains("on now") || $0 == "Live TV" || $0.localizedCaseInsensitiveContains("channels")
            }
        shot("step-206")
        step(
            206,
            unf && leaks == 0 && !onNowRow,
            "Unfiltered on the trial PIN \(unf); on the home, every row read: a programme's title or line \(leaks), a row of what is on now \(onNowRow)"
        )
    }

    func testU207Unreachable() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, _) = openGuide(a)
        a.terminate()
        let b = launch(["-hwUnreachable"])
        tab(b, "Home")
        let banner = b.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Can't reach the house."))
            .firstMatch
            .waitForExistence(timeout: 15)
        tab(b, "Media")
        sleep(2)
        let noRow = liveRow(b, wait: 5) == nil
        let title = held("programme")
        let leaks = titleLeaks(b, title)
        shot("step-207")
        step(
            207,
            unf && drawn && banner && noRow && leaks == 0,
            "Unfiltered \(unf), the list drawn first \(drawn); nothing connected: the line that the house cannot be reached \(banner), "
                + "no Live TV row \(noRow), a programme's title or line drawn from what the phone kept \(leaks)"
        )
    }
}
