//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthGridTests.swift: USER-SCRIPT.md section 5e group V (the guide as a time grid on the iPad), for
// order 2026-11-21-1902-DHC [via Engineer]. Ours, MPL-2.0. Driven by tools/walk_dhc.sh on a trial iPad, one test a step,
// lying down, or standing up with HW_ORIENT=portrait, as the trial person Unfiltered on the trial PIN, 221 in Family mode,
// 222 as the pinned stand-in on a second iPad. The helpers above the grid's are order DHA's (HearthGuideTests.swift),
// copied so neither file leans on the other. A channel is found by its place, never by a name but the walk's own; a
// programme's title read off the grid is held in the walk's held folder on the Mac (HW_HELD, removed by the walk's trap)
// and never printed. The walk writes the turning channel's end (turn_end) and the short listing's end (short_end) there
// as epochs. Lines the walk reads: HWSTEP <n> PASS|FAIL|SKIP (...), HWTIME <n> ..., HWWORDS page=<p> texts=<n>
// forbidden=<n> record=<n>.
//

import ObjectiveC
import XCTest

final class HearthGridTests: XCTestCase {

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
        _ = pill(a).waitForExistence(timeout: 60)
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

    /// A tab by its name: the tab bar's button, or on the iPad the sidebar's row of that name (order DHC).
    private func tab(_ a: XCUIApplication, _ name: String) {
        let end = Date().addingTimeInterval(10)
        while Date() < end {
            let t = a.tabBars.buttons[name].firstMatch
            if t.exists, t.isHittable {
                t.tap()
                sleep(1)
                return
            }
            for q in [a.buttons, a.cells, a.staticTexts] {
                let e = q.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.first { $0.isHittable }
                if let e {
                    e.tap()
                    sleep(1)
                    return
                }
            }
            usleep(300_000)
        }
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
        // On the iPad the Search tab of the floating bar is a search role: one tap opens the field (a second tap closes
        // it again, walk3 2026-11-25), and the field that takes the keys is the one holding the focus, found by asking
        // each search field, then tapped in turn until one holds it (rerun of order DHC).
        tab(a, "Search")
        var shown = a.searchFields.firstMatch.waitForExistence(timeout: 6)
        for _ in 0 ..< 2 where !shown {
            // from inside Live TV the first tap can land on the bar before it takes taps (walk5 2026-11-25)
            tab(a, "Search")
            shown = a.searchFields.firstMatch.waitForExistence(timeout: 6)
        }
        guard shown else {
            print("HWTIME search fields=0 (the Search tab showed no field)")
            return false
        }

        func focused() -> XCUIElement? {
            a.searchFields.allElementsBoundByIndex.first { ($0.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        }
        var field = focused()
        var how = "opened"
        var tries = 0
        while field == nil, tries < 6 {
            tries += 1
            sleep(1)
            for f in a.searchFields.allElementsBoundByIndex where f.exists && f.isHittable {
                if tries % 2 == 1 {
                    f.tap()
                } else {
                    f.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
                }
                usleep(700_000)
                if let g = focused() {
                    field = g
                    how = "tap \(tries)"
                    break
                }
            }
            if field == nil, tries == 3 {
                tab(a, "Search")
                how = "tab again"
            }
        }
        let n = a.searchFields.count
        print("HWTIME search fields=\(n) focus=\(field != nil) how=\(how) keyboards=\(a.keyboards.count)")
        guard let field else { return false }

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

    // MARK: the grid (order DHC)

    private static let nothingListed = "Nothing listed yet."
    private static let notOnYet = "Not on yet."
    private static let spanRE = try! NSRegularExpression(pattern: "^(\\d{1,2}:\\d{2} [AP]M) to (\\d{1,2}:\\d{2} [AP]M)$")
    private static let timeRE = try! NSRegularExpression(pattern: "^(\\d{1,2}):(\\d{2}) ([AP]M)$")

    private var upright: Bool {
        env["HW_ORIENT"] == "portrait"
    }

    private func gshot(_ name: String) {
        shot(upright ? name + "-upright" : name)
    }

    private func orient() {
        XCUIDevice.shared.orientation = upright ? .portrait : .landscapeLeft
    }

    private func glaunch(_ extra: [String] = []) -> XCUIApplication {
        orient()
        let a = launch(extra)
        orient()
        sleep(1)
        return a
    }

    private struct GBlock {
        var label: String
        var frame: CGRect
        var now: Bool
    }

    private struct GRow {
        var name = ""
        var cell: CGRect
        var heart = false
        var blocks: [GBlock] = []
        var none: CGRect?
        var noneLabel: String?
        var tail: CGRect?
        var tailLabel: String?

        var listed: Bool {
            blocks.contains(where: \.now)
        }

        var complete: Bool {
            !name.isEmpty && ((none != nil) != !blocks.isEmpty)
        }
    }

    private struct GScreen {
        var rows: [GRow] = []
        var times: [(String, CGRect)] = []
        var line: CGRect?
        var left: CGFloat = 0
        var right: CGFloat = 0
        var top: CGFloat = 0
    }

    /// One read of the grid: the whole rows on the screen, top to bottom, with the blocks seen on each.
    private func grid(_ a: XCUIApplication) -> GScreen {
        var g = GScreen()
        guard let snap = try? a.snapshot() else { return g }

        var all: [XCUIElementSnapshot] = []
        func walk(_ s: XCUIElementSnapshot) {
            all.append(s)
            s.children.forEach(walk)
        }
        walk(snap)
        let win = snap.frame
        let cells = all.filter { $0.identifier == "hw.grid.channel" && $0.frame.height > 0 }
        g.left = cells.map(\.frame.maxX).max() ?? 0
        g.right = win.maxX
        let times = all.filter { $0.identifier == "hw.grid.time" && $0.frame.height > 0 }
        g.top = times.map(\.frame.maxY).max() ?? 0
        g.times = times
            .filter { $0.frame.minX >= g.left - 2 && $0.frame.maxX <= g.right + 2 }
            .sorted { $0.frame.minX < $1.frame.minX }
            .map { ($0.label, $0.frame) }
        g.line = all.first { $0.identifier == "hw.grid.line" }?.frame
        var rows = cells
            .filter { $0.frame.minY >= g.top - 2 && $0.frame.maxY <= win.maxY + 2 }
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { GRow(cell: $0.frame) }
        func row(_ f: CGRect) -> Int? {
            rows.firstIndex { f.midY > $0.cell.minY && f.midY < $0.cell.maxY }
        }
        for s in all where s.frame.height > 0 {
            guard let i = row(s.frame) else { continue }

            let seen = s.frame.maxX > g.left + 4 && s.frame.minX < g.right - 4
            switch s.identifier {
            case "hw.grid.name": rows[i].name = s.label

            case "hw.grid.heart": rows[i].heart = true

            case "hw.grid.block.now", "hw.grid.block.later":
                if seen {
                    rows[i].blocks.append(GBlock(label: s.label, frame: s.frame, now: s.identifier == "hw.grid.block.now"))
                }

            case "hw.grid.none":
                rows[i].none = s.frame
                rows[i].noneLabel = s.label

            case "hw.grid.tail":
                rows[i].tail = s.frame
                rows[i].tailLabel = s.label

            default: break
            }
        }
        for i in rows.indices {
            rows[i].blocks.sort { $0.frame.minX < $1.frame.minX }
        }
        g.rows = rows.filter { !$0.name.isEmpty }
        return g
    }

    /// Media, then Live TV; the ms from the tap until the first screen of the grid is drawn whole (3 rows or more).
    private func openGrid(_ a: XCUIApplication) -> (Bool, Int) {
        tab(a, "Media")
        guard let row = liveRow(a) else { return (false, -1) }

        row.tap()
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 20 {
            let g = grid(a)
            if g.rows.count >= 3, g.rows.allSatisfy(\.complete), g.line != nil, g.times.count >= 2 {
                topRow = g.rows.first?.name
                return (true, Int(Date().timeIntervalSince(t0) * 1000))
            }
            usleep(100_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000))
    }

    private func gridOpen(_ a: XCUIApplication) -> Bool {
        a.descendants(matching: .any).matching(identifier: "hw.grid.channel").firstMatch.exists
    }

    /// Every row of the grid, read down screen by screen.
    private func allGridRows(_ a: XCUIApplication, screens: Int = 20) -> [GRow] {
        var seen: [GRow] = []
        for k in 0 ... screens {
            let before = seen.count
            for r in grid(a).rows where !seen.contains(where: { $0.name == r.name }) {
                seen.append(r)
            }
            if seen.count == before || k == screens {
                break
            }
            swipeRows(a, up: true)
        }
        return seen
    }

    /// Up or down on the channels at the side (the iPad's sidebar sits left of them: a swipe there moves nothing).
    private func swipeRows(_ a: XCUIApplication, up: Bool) {
        let g = grid(a)
        let x = g.left > 120 ? g.left - 90 : a.windows.firstMatch.frame.width * 0.3
        let h = a.windows.firstMatch.frame.height
        let o = a.coordinate(withNormalizedOffset: .zero)
        o.withOffset(CGVector(dx: x, dy: h * (up ? 0.8 : 0.35)))
            .press(forDuration: 0.05, thenDragTo: o.withOffset(CGVector(dx: x, dy: h * (up ? 0.35 : 0.8))))
        sleep(1)
    }

    /// Sideways on the blocks, inside the grid's own area.
    private func swipeSide(_ a: XCUIApplication, later: Bool) {
        let g = grid(a)
        let left = g.left > 0 ? g.left + 40 : a.windows.firstMatch.frame.width * 0.55
        let right = (g.right > 0 ? g.right : a.windows.firstMatch.frame.width) - 40
        let y = a.windows.firstMatch.frame.height * 0.55
        let o = a.coordinate(withNormalizedOffset: .zero)
        o.withOffset(CGVector(dx: later ? right : left, dy: y))
            .press(forDuration: 0.05, thenDragTo: o.withOffset(CGVector(dx: later ? left : right, dy: y)))
        sleep(1)
    }

    /// The top row as the grid opened, so a search going up stops there without a drag past the top (a drag down at
    /// the top closed the grid on the iPad lying down, walk7 2026-11-25).
    private var topRow: String?

    private func findGridRow(_ a: XCUIApplication, _ name: String, screens: Int = 30) -> GRow? {
        // down first, from where the grid stands, until the row is seen or the last row stays put (the grid's end);
        // then up until it is seen or the top row as opened is on the screen (rerun of order DHC, 2026-11-25)
        var last: String?
        for _ in 0 ..< screens {
            let g = grid(a)
            if let r = g.rows.first(where: { $0.name == name }) {
                return r
            }
            if let l = g.rows.last?.name, l == last {
                break
            }
            last = g.rows.last?.name
            swipeRows(a, up: true)
        }
        for _ in 0 ..< screens {
            let g = grid(a)
            if let r = g.rows.first(where: { $0.name == name }) {
                return r
            }
            if let t = topRow, g.rows.contains(where: { $0.name == t }) {
                break
            }
            swipeRows(a, up: false)
        }
        return nil
    }

    private func tapAt(_ a: XCUIApplication, _ x: CGFloat, _ y: CGFloat) {
        a.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }

    /// The middle of what is seen of a block.
    private func spot(_ b: GBlock, _ g: GScreen) -> CGPoint {
        let x0 = max(b.frame.minX, g.left + 6), x1 = min(b.frame.maxX, g.right - 6)
        return CGPoint(x: (x0 + x1) / 2, y: b.frame.midY)
    }

    /// A tap at a point; the ms to the player for it (a picture, or the not-answering line), and whether a card came first.
    private func playAt(
        _ a: XCUIApplication,
        _ p: CGPoint,
        seconds: TimeInterval = 60
    ) -> (ok: Bool, ms: Int, cardFirst: Bool, notAnswering: Bool) {
        tapAt(a, p.x, p.y)
        let t0 = Date()
        var cardFirst = false
        let line = a.descendants(matching: .any).matching(identifier: "hw.play.line").firstMatch
        sleep(1)
        while Date().timeIntervalSince(t0) < seconds {
            if a.descendants(matching: .any)
                .matching(identifier: "hw.grid.card.line")
                .firstMatch
                .exists || (a.buttons["Play"].exists && !playerOpen(a))
            {
                cardFirst = true
            }
            if line.exists, line.label.hasPrefix("This channel is not answering") {
                return (false, Int(Date().timeIntervalSince(t0) * 1000), cardFirst, true)
            }
            if playerOpen(a), !line.exists {
                return (true, Int(Date().timeIntervalSince(t0) * 1000), cardFirst, false)
            }
            usleep(250_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000), cardFirst, false)
    }

    private func closeAfterPlay(_ a: XCUIApplication) {
        closePlayer(a)
        if !gridOpen(a) {
            // a not-answering channel leaves the player itself: back at the grid
            sleep(3)
        }
    }

    /// "7:30 PM" as a moment near now.
    private static func at(_ t: String) -> Date? {
        moment(t)
    }

    private func cardLines(_ a: XCUIApplication) -> [String] {
        a.descendants(matching: .any)
            .matching(identifier: "hw.grid.card.line")
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.label)
    }

    private func gridLeaks(_ a: XCUIApplication, _ title: String?) -> Int {
        titleLeaks(a, title) + a.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hw.grid'")).count
    }

    // MARK: V. The guide as a grid

    func testV208Grid() {
        let a = glaunch()
        let unf = unfiltered(a)
        let (drawn, ms) = openGrid(a)
        let clock = Date()
        let g = grid(a)
        gshot("step-208")
        words("grid", Set(labels(a)))
        let logos = a.descendants(matching: .any)
            .matching(identifier: "hw.grid.logo")
            .allElementsBoundByIndex
            .count { $0.frame.height > 30 && $0.frame.minY >= g.top - 2 }
        // the line stands between the two times at the top that hold the clock: tick of a time = its label's left - 12
        let ticks = g.times.compactMap { t -> (Date, CGFloat)? in Self.at(t.0).map { ($0, t.1.minX - 12) } }
        var between = false
        if let line = g.line, let k = ticks.lastIndex(where: { $0.0 <= clock }), k + 1 < ticks.count {
            between = ticks[k].0 <= clock && clock < ticks[k + 1].0 && line.midX >= ticks[k].1 - 2 && line.midX <= ticks[k + 1].1 + 2
        }
        let blocks = g.rows.flatMap(\.blocks)
        // a programme held for the steps after: one on now whose title no row's name shares
        let names = Set(allGridRows(a).map(\.name))
        if let t = blocks
            .first(where: { b in b.now && b.label.count >= 4 && !names.contains { $0.contains(b.label) || b.label.contains($0) } })?
            .label
        {
            hold("programme", t)
        }
        print("HWTIME 208 drawn=\(drawn) ms=\(ms) rows=\(g.rows.count) logos=\(logos) times=\(g.times.count) upright=\(upright)")
        step(
            208,
            unf && drawn && ms <= 3000 && g.rows.count >= 3 && logos >= g.rows.count && between && !blocks.isEmpty,
            "Unfiltered \(unf); the grid's first screen drawn in \(ms) ms, \(g.rows.count) rows each a logo (\(logos)) and a name, "
                + "\(g.times.count) times across the top, \(blocks.count) blocks; the line between the two times that hold the clock \(between); "
                + (upright ? "standing up" : "lying down")
        )
    }

    func testV209Times() {
        let a = glaunch()
        let unf = unfiltered(a)
        let opened = Date()
        _ = openGrid(a)
        // one time each half hour: read on each screen, the times beside each other half an hour apart (a swipe can
        // pass a time between two reads, so the times gathered over many screens are not checked against each other)
        var gapsOK = true
        func gaps(_ shown: [String]) {
            let ds = shown.compactMap(Self.at)
            for (x, y) in zip(ds, ds.dropFirst()) where (y.timeIntervalSince(x) + 86400).truncatingRemainder(dividingBy: 86400) != 1800 {
                gapsOK = false
            }
        }
        var seen: [String] = grid(a).times.map(\.0)
        gaps(seen)
        var last = seen
        for _ in 0 ..< 40 {
            swipeSide(a, later: true)
            let now = grid(a).times.map(\.0)
            gaps(now)
            seen.append(contentsOf: now.filter { !seen.contains($0) })
            if now == last {
                break
            }
            last = now
        }
        gshot("step-209-end")
        var first: [String] = []
        last = []
        for _ in 0 ..< 40 {
            swipeSide(a, later: false)
            let read = grid(a).times.map(\.0)
            if read.isEmpty {
                continue
            }
            first = read
            if first == last {
                break
            }
            last = first
        }
        gshot("step-209")
        let dates = seen.compactMap { t -> Date? in
            // a time read past midnight is tomorrow's
            guard var d = Self.at(t) else { return nil }

            if d < opened.addingTimeInterval(-1800) {
                d = d.addingTimeInterval(86400)
            }
            return d
        }
        .sorted()
        let shape = seen.allSatisfy { t in
            guard let m = Self.timeRE.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
                  let r = Range(m.range(at: 2), in: t) else { return false }

            return ["00", "30"].contains(String(t[r]))
        }
        let halves = gapsOK
        let latest = dates.last ?? .distantFuture
        var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: opened)
        c.minute = (c.minute ?? 0) < 30 ? 0 : 30
        let openHalf = Calendar.current.date(from: c) ?? opened
        let earliest = dates.first ?? .distantPast
        let firstOK = first.first.flatMap(Self.at) == openHalf
        print("HWTIME 209 times=\(dates.count) first=\(first.first ?? "-") latest_past_clock_s=\(Int(latest.timeIntervalSince(opened)))")
        step(
            209,
            unf && shape && halves && dates.count >= 20 && latest.timeIntervalSince(opened) <= 12 * 3600 && earliest == openHalf && firstOK,
            "Unfiltered \(unf); \(dates.count) times read, each a half hour \(shape), one each half hour \(halves); the latest "
                + "\(Int(latest.timeIntervalSince(opened) / 60)) min past the clock (12 hours at most); swiped back as far as it goes the first is "
                + "the half hour that held the clock at opening \(firstOK && earliest == openHalf)"
        )
    }

    func testV210Heart() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        let firstScreen = Set(grid(a).rows.map(\.name))
        for _ in 0 ..< 3 {
            swipeRows(a, up: true)
        }
        guard let pick = grid(a).rows.filter({ !firstScreen.contains($0.name) && !$0.heart }).last else {
            step(210, false, "Unfiltered \(unf); no channel below the first screen")
            return
        }

        let name = pick.name
        let paged = openPage(a, name)
        let hearted = paged && heart(a, on: true)
        back(a)
        tab(a, "Media")
        back(a)
        tab(a, "Media")
        _ = openGrid(a)
        let top = grid(a).rows.first
        let isFirst = top?.name == name
        gshot("step-210")
        let unheart = openPage(a, name) && heart(a, on: false)
        step(
            210,
            unf && hearted && isFirst,
            "Unfiltered \(unf); a channel below the first screen hearted on its page \(hearted); the top row of the grid on opening again "
                + "\(isFirst), the heart after its name \(top?.heart ?? false); heart taken off after \(unheart)"
        )
    }

    /// Order EDV: step 210 as walk EDT's person did it, by a press and hold on a channel at the side, no search; the
    /// three-dot button gone from the guide. The heart is taken off the same way, and the row goes back to its place.
    func testE210HoldHeart() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        sleep(2)
        let bar = a.navigationBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label)
        let noMenu = !bar.contains { $0.localizedCaseInsensitiveContains("more") || $0.localizedCaseInsensitiveContains("ellipsis") }
        print("HWTIME 210 bar=\(bar)")
        let firstScreen = Set(grid(a).rows.map(\.name))
        for _ in 0 ..< 3 {
            swipeRows(a, up: true)
        }
        guard let pick = grid(a).rows.filter({ !firstScreen.contains($0.name) && !$0.heart }).last else {
            step(210, false, "Unfiltered \(unf); no channel below the first screen")
            return
        }

        let name = pick.name
        func hold(_ r: CGRect) -> String {
            a.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.minX + 40, dy: r.midY)).press(forDuration: 1.3)
            let b = a.buttons.matching(NSPredicate(format: "label == 'Heart this channel' OR label == 'Take the heart off'")).firstMatch
            guard b.waitForExistence(timeout: 6) else { return "-" }

            let said = b.label
            gshot("step-210-hold-\(said == "Heart this channel" ? "on" : "off")")
            b.tap()
            sleep(3)
            return said
        }
        let onSaid = hold(pick.cell)
        back(a)
        tab(a, "Media")
        _ = openGrid(a)
        sleep(2)
        let top = grid(a).rows.first
        let isFirst = top?.name == name && top?.heart == true
        gshot("step-210-opened-again")
        var offSaid = "-"
        if let r = grid(a).rows.first(where: { $0.name == name }) {
            offSaid = hold(r.cell)
        }
        back(a)
        tab(a, "Media")
        _ = openGrid(a)
        sleep(2)
        let topAfter = grid(a).rows.first?.name ?? "-"
        let offTop = topAfter != name
        gshot("step-210-off-opened-again")
        step(
            210,
            unf && onSaid == "Heart this channel" && isFirst && offSaid == "Take the heart off" && offTop && noMenu,
            "Unfiltered \(unf); a channel below the first screen, held at the side: \(onSaid); the top row on opening again with its heart "
                + "\(isFirst); held again: \(offSaid); not the top row after \(offTop); no three-dot button on the guide \(noMenu)"
        )
    }

    /// Order EDV: step 221 as walk EDT's person met it: a channel's page left open on Search, Family by the pill, Search
    /// tapped. Nothing of the channel stays; the page reads line 29's sentence.
    func testE221PageLeft() {
        let a = glaunch()
        let unf = unfiltered(a)
        let name = held("e221channel") ?? "Cheddar News (1080p)"
        let paged = openPage(a, name)
        gshot("step-221-page-unfiltered")
        let fam = toFamily(a)
        tab(a, "Search")
        let line = a.staticTexts["hw.link.family"].firstMatch
        let said = line.waitForExistence(timeout: 30) ? line.label : "-"
        sleep(2)
        let nameLeft = a.staticTexts.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.count { $0.isHittable }
        let playLeft = a.buttons.allElementsBoundByIndex.count { $0.isHittable && $0.label.localizedCaseInsensitiveContains("play") }
        let heartLeft = a.buttons
            .matching(NSPredicate(format: "label CONTAINS[c] 'favorite'"))
            .allElementsBoundByIndex
            .count { $0.isHittable }
        gshot("step-221-search-tab-after")
        print("HWTIME 221 said='\(said)' name=\(nameLeft) play=\(playLeft) heart=\(heartLeft)")
        step(
            221,
            unf && paged && fam && said == Self.familyLink && nameLeft == 0 && playLeft == 0 && heartLeft == 0,
            "Unfiltered \(unf); the channel's page open from Search \(paged); Family by the pill \(fam); Search tapped: line 29's sentence "
                + "\(said == Self.familyLink); the channel's name \(nameLeft), Play \(playLeft), the heart \(heartLeft) on the screen"
        )
    }

    /// Order EDV rerun 1: proposal 1's line 4. Unfiltered, a film rated R opened from Search and left there, Family by
    /// the pill, Search tapped: no title, no poster, no Play; step 25's sentence.
    func testE221Film() {
        let a = glaunch()
        let unf = unfiltered(a)
        let film = held("e221film") ?? "Hansel & Gretel: Witch Hunters"
        let paged = openPage(a, film)
        gshot("step-221-film-unfiltered")
        let fam = toFamily(a)
        tab(a, "Search")
        let line = a.staticTexts["hw.link.family"].firstMatch
        let said = line.waitForExistence(timeout: 30) ? line.label : "-"
        sleep(2)
        let titled = a.staticTexts
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Witch Hunters"))
            .allElementsBoundByIndex
            .count { $0.isHittable }
        let poster = a.images
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Witch Hunters"))
            .allElementsBoundByIndex
            .count { $0.isHittable }
        let play = a.buttons.allElementsBoundByIndex.count { $0.isHittable && $0.label.localizedCaseInsensitiveContains("play") }
        gshot("step-221-film-search-tab-after")
        print("HWTIME 221F said='\(said)' title=\(titled) poster=\(poster) play=\(play)")
        step(
            221,
            unf && paged && fam && said == "This one is not on the shelf in Family mode." && titled == 0 && poster == 0 && play == 0,
            "(the R film) Unfiltered \(unf); the film's page open from Search \(paged); Family by the pill \(fam); Search tapped: "
                + "step 25's sentence \(said == "This one is not on the shelf in Family mode."); its title \(titled), posters \(poster), Play \(play)"
        )
    }

    /// Order EDV rerun 1: proposal 2's line 4. Nothing connected, Watch opened, Media tapped: the band, no alert, no
    /// "server" anywhere, no Live TV row.
    func testE224NoServer() {
        let b = glaunch(["-hwUnreachable"])
        tab(b, "Home")
        let banner = b.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Can't reach the house."))
            .firstMatch
            .waitForExistence(timeout: 15)
        tab(b, "Media")
        sleep(4)
        let alerts = b.alerts.count
        let server = b.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'server'")).count
        let errorWord = b.staticTexts.matching(NSPredicate(format: "label ==[c] 'Error'")).count
        let bandOnMedia = b.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Can't reach the house.")).firstMatch.exists
        let noRow = liveRow(b, wait: 3) == nil
        gshot("step-224-media-no-server")
        print("HWTIME 224S alerts=\(alerts) server=\(server) error=\(errorWord) band=\(bandOnMedia) norow=\(noRow)")
        step(
            224,
            banner && bandOnMedia && alerts == 0 && server == 0 && errorWord == 0 && noRow,
            "(nothing connected, Media) the band on Home \(banner) and on Media \(bandOnMedia); alerts \(alerts); 'server' on the screen "
                + "\(server); 'Error' \(errorWord); no Live TV row \(noRow)"
        )
    }

    func testV211PlayNow() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        sleep(2)
        let g = grid(a)
        guard let line = g.line,
              let r = g.rows
                .first(where: { r in r.blocks.contains { $0.now && $0.frame.minX <= line.midX && $0.frame.maxX >= line.midX } }),
              let b = r.blocks.first(where: { $0.now && $0.frame.minX <= line.midX && $0.frame.maxX >= line.midX })
        else {
            step(211, false, "Unfiltered \(unf); no block the line crosses on the first screen")
            return
        }

        let p = playAt(a, spot(b, g))
        sleep(3)
        gshot("step-211")
        print("HWTIME 211 ok=\(p.ok) ms=\(p.ms) card_first=\(p.cardFirst)")
        closeAfterPlay(a)
        step(
            211,
            unf && p.ok && p.ms <= 30000 && !p.cardFirst,
            "Unfiltered \(unf); a block the line crosses tapped: the player up with no getting-ready line in \(p.ms) ms; a card first \(p.cardFirst)"
        )
    }

    func testV212Logo() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        sleep(2)
        let g = grid(a)
        guard let r = g.rows.first(where: \.listed) else {
            step(212, false, "Unfiltered \(unf); no listed row on the first screen")
            return
        }

        let p = playAt(a, CGPoint(x: r.cell.minX + 50, y: r.cell.midY))
        sleep(3)
        gshot("step-212")
        print("HWTIME 212 ok=\(p.ok) ms=\(p.ms)")
        closeAfterPlay(a)
        step(
            212,
            unf && p.ok && p.ms <= 30000 && !p.cardFirst,
            "Unfiltered \(unf); a channel's logo at the side tapped: the player up with no getting-ready line in \(p.ms) ms; a card first \(p.cardFirst)"
        )
    }

    func testV213Later() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        sleep(2)
        let g = grid(a)
        guard let r = g.rows.first(where: { r in r.blocks.contains { !$0.now && $0.frame.minX > g.left && $0.frame.maxX < g.right - 4 } }),
              let b = r.blocks.first(where: { !$0.now && $0.frame.minX > g.left && $0.frame.maxX < g.right - 4 })
        else {
            step(213, false, "Unfiltered \(unf); no later block seen whole on the first screen")
            return
        }

        let before = g.times.map(\.0) + g.rows.map(\.name)
        let p = spot(b, g)
        tapAt(a, p.x, p.y)
        let card = a.descendants(matching: .any).matching(identifier: "hw.grid.card.line").firstMatch
        let up = card.waitForExistence(timeout: 5)
        sleep(2)
        let lines = cardLines(a)
        let playing = playerOpen(a)
        // the card is its lines: a button anywhere over them, its own or not, is a button on the card
        let area = a.descendants(matching: .any)
            .matching(identifier: "hw.grid.card.line")
            .allElementsBoundByIndex
            .reduce(CGRect.null) { $0.union($1.frame) }.insetBy(dx: -24, dy: -24)
        // one snapshot: a button whose middle is over the card and is not the grid's own (the blocks and channels under it)
        var buttons = -1
        if up, let snap = try? a.snapshot() {
            var n = 0
            func walk(_ e: XCUIElementSnapshot) {
                if e.elementType == .button, e.frame.height > 0, !e.identifier.hasPrefix("hw.grid."),
                   area.contains(CGPoint(x: e.frame.midX, y: e.frame.midY))
                {
                    n += 1
                }
                e.children.forEach(walk)
            }
            walk(snap)
            buttons = n
        }
        gshot("step-213")
        let (_, rec) = words("card", Set(lines))
        // title, the episode's name where the listing has it, the channel's name, "<a time> to <a time>", "Not on yet."
        let shape = lines.count >= 4 && lines.last == Self.notOnYet && lines[lines.count - 3] == r.name
            && Self.spanRE.firstMatch(
                in: lines[lines.count - 2],
                range: NSRange(lines[lines.count - 2].startIndex..., in: lines[lines.count - 2])
            ) != nil
            && (lines.first == b.label || lines.dropFirst().first == b.label)
        // a tap outside it closes it with the grid as he left it
        tapAt(a, g.right - 40, g.top + 30)
        sleep(2)
        let closed = !card.exists
        let after = grid(a)
        let same = after.times.map(\.0) + after.rows.map(\.name) == before
        gshot("step-213-closed")
        step(
            213,
            unf && up && shape && !playing && buttons == 0 && rec == 0 && closed && same,
            "Unfiltered \(unf); a later block tapped: a card \(up) reading the title, the channel's name, a time to a time and Not on yet. exactly \(shape) "
                + "(\(lines.count) lines); something playing \(playing); buttons on the card \(buttons), Record or remind \(rec); a tap outside closed it \(closed), "
                + "the grid as he left it \(same)"
        )
    }

    func testV214NoGuide() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        guard let fixture = env["HW_FIXTURE"] else {
            step(214, false, "the walk recipe named no fixture")
            return
        }

        let all = allGridRows(a)
        let idx = all.firstIndex { $0.name == fixture }
        let r = findGridRow(a, fixture)
        let g = grid(a)
        gshot("step-214-row")
        let words = r?.noneLabel == Self.noGuide && (r?.blocks.isEmpty ?? false) && r?.tail == nil
        let span = r?.none.map { $0.width >= (g.right - g.left) * 0.8 } ?? false
        let among = idx.map { $0 > 0 && $0 < all.count - 1 } ?? false
        var p: (ok: Bool, ms: Int, cardFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        if let r {
            p = playAt(a, CGPoint(x: (g.left + g.right) / 2, y: r.cell.midY))
        }
        closeAfterPlay(a)
        // back on the grid if the not-answering line left it elsewhere
        if !gridOpen(a) {
            tab(a, "Media")
            _ = openGrid(a)
        }
        print(
            "HWTIME 214 grid_again=\(gridOpen(a)) real_rows=\(all.count { $0.none != nil && $0.name != fixture && !$0.name.hasPrefix("Walk ") })"
        )
        // a real channel with no listing, by its place: the picture moves (the fixture sits at an address that never answers)
        var real: (ok: Bool, ms: Int, cardFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        if let other = all.first(where: { $0.none != nil && $0.name != fixture && !$0.name.hasPrefix("Walk ") }), let o = findGridRow(
            a,
            other.name
        ) {
            real = playAt(a, CGPoint(x: (grid(a).left + grid(a).right) / 2, y: o.cell.midY))
            sleep(3)
            gshot("step-214-play")
            closeAfterPlay(a)
        }
        print("HWTIME 214 fixture_player=\(p.ok || p.notAnswering) real_ok=\(real.ok) real_ms=\(real.ms)")
        step(
            214,
            unf && words && span && among && (p.ok || p.notAnswering) && !p.cardFirst && real.ok && real.ms <= 30000,
            "Unfiltered \(unf); the row of the channel with no listing reads No guide for this channel yet. exactly with no block \(words), across the row \(span), "
                + "among other rows with its logo and name \(among); its tap brings the player up \(p.ok || p.notAnswering) (the not-answering line of its "
                + "documentation address \(p.notAnswering)); a real channel with no listing tapped: a picture in \(real.ms) ms (\(real.ok))"
        )
    }

    func testV215Short() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        let all = allGridRows(a)
        // the short listing, by its place: its one programme on now, nothing after it, and the tail of the row
        guard let s = all.first(where: { $0.tail != nil && $0.blocks.count == 1 && $0.blocks[0].now }) else {
            step(215, false, "Unfiltered \(unf); \(all.count) rows read, none whose listing ends with what is on now before the edge")
            return
        }
        guard let r = findGridRow(a, s.name), let t = r.tail else {
            step(215, false, "Unfiltered \(unf); the short listing's row not found again")
            return
        }

        gshot("step-215")
        let g = grid(a)
        // the words begin where the block ends: the 3-point gap between blocks plus the 18-point inset the blocks' own
        // titles have (the words' frame is their text, not the stretch; walk3 2026-11-25 read 21 points)
        let gap = t.minX - (r.blocks.last?.frame.maxX ?? -999)
        let joins = gap >= -2 && gap <= 30
        print("HWTIME 215 words_start_after_block_pt=\(Int(gap.rounded()))")
        let words = r.tailLabel == Self.nothingListed
        // to the grid's edge: swipe on until the times stop, the row's words still there
        for _ in 0 ..< 40 {
            let before = grid(a).times.map(\.0)
            swipeSide(a, later: true)
            if grid(a).times.map(\.0) == before {
                break
            }
        }
        let ge = grid(a)
        let atEdge = ge.rows.first { $0.name == s.name }
        // the words in sight at the edge: their start inside the grid's own area, not scrolled away
        let edgeOK = (atEdge?.tail.map { $0.minX >= ge.left - 2 && $0.minX < ge.right - 60 } ?? false)
            && atEdge?.tailLabel == Self.nothingListed && (atEdge?.blocks.isEmpty ?? false)
        gshot("step-215-edge")
        var opened = false
        if let row = atEdge {
            tapAt(a, (g.left + g.right) / 2, row.cell.midY)
            for _ in 0 ..< 10 {
                if playerOpen(a) || a.descendants(matching: .any)
                    .matching(identifier: "hw.grid.card.line")
                    .firstMatch
                    .exists || !gridOpen(a)
                {
                    opened = true
                }
                usleep(500_000)
            }
        }
        closeAfterPlay(a)
        step(
            215,
            unf && words && joins && edgeOK && !opened,
            "Unfiltered \(unf); the short listing's row by its place: Nothing listed yet. exactly \(words), from the end of its last block \(joins), "
                + "to the grid's edge \(edgeOK); a tap there played or opened something \(opened)"
        )
    }

    func testV216Series() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        guard let series = env["HW_SERIES"], let episode = env["HW_EPISODE"], !series.isEmpty, !episode.isEmpty else {
            step(216, false, "the walk recipe gave no series title or episode name")
            return
        }

        let all = allGridRows(a)
        let hits = all.filter { $0.blocks.first(where: \.now)?.label == episode }
        guard hits.count == 1, let s = hits.first, let r = findGridRow(a, s.name) else {
            gshot("step-216")
            step(
                216,
                false,
                "Unfiltered \(unf); \(all.count) rows read, rows whose block on now is the walk's episode \(hits.count), not 1"
            )
            return
        }

        let now = r.blocks.first(where: \.now)?.label
        // the next block can sit past the right edge (two hours on now, the sidebar open): move later until it is in
        // sight, the row read again by its name (walk9 2026-11-25)
        var next = r.blocks.first(where: { !$0.now })?.label
        var moved = 0
        while next == nil, moved < 4 {
            swipeSide(a, later: true)
            moved += 1
            next = grid(a).rows.first { $0.name == r.name }?.blocks.first(where: { !$0.now })?.label
        }
        gshot("step-216")
        if moved > 0 {
            print("HWTIME 216 moved later \(moved) times for the next block, seen \(next != nil)")
        }
        let elsewhere = all.count { $0.name != r.name && $0.blocks.contains { $0.label.contains(episode) } }
        let clean = !(now ?? "").contains(series) && !(next ?? "").contains(episode)
        step(
            216,
            unf && now == episode && next == series && clean && elsewhere == 0,
            "Unfiltered \(unf); the one-series row by its place: the block on now the episode's name the walk recipe gave \(now == episode), "
                + "the next block the series' title alone \(next == series), no name the listing does not hold \(clean); the episode on another row \(elsewhere)"
        )
    }

    func testV217Turn() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        guard let endS = held("turn_end").flatMap(TimeInterval.init) else {
            step(217, false, "the walk recipe gave no end for the turning channel")
            return
        }

        let end = Date(timeIntervalSince1970: endS)
        let all = allGridRows(a)
        // the turning channel, by its place: a walk row (an address of the walk's own) with a block on now and one after it
        guard let s = all.first(where: { $0.name.hasPrefix("Walk turn") }) ?? all
            .first(where: { $0.blocks.count >= 2 && $0.blocks[0].now && $0.name.hasPrefix("Walk ") }),
            let r = findGridRow(a, s.name), r.blocks.count >= 2
        else {
            step(217, false, "Unfiltered \(unf); the turning channel's row not found with two blocks")
            return
        }

        let nextName = r.blocks.first(where: { !$0.now })?.label ?? ""
        print("HWTIME 217 wait_s=\(Int(end.timeIntervalSinceNow))")
        var turnedAt: Date?
        while Date() < end.addingTimeInterval(120) {
            if Date() >= end, let row = grid(a).rows.first(where: { $0.name == s.name }), let b = row.blocks.first, b.now,
               b.label == nextName
            {
                turnedAt = Date()
                break
            }
            sleep(2)
        }
        gshot("step-217")
        let after = turnedAt.map { Int($0.timeIntervalSince(end)) } ?? -1
        var p: (ok: Bool, ms: Int, cardFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        let g = grid(a)
        if turnedAt != nil, let row = g.rows.first(where: { $0.name == s.name }), let b = row.blocks.first {
            p = playAt(a, spot(b, g))
        }
        closeAfterPlay(a)
        print("HWTIME 217 turned_after_s=\(after) played=\(p.ok || p.notAnswering) card=\(p.cardFirst)")
        step(
            217,
            unf && turnedAt != nil && after <= 60 && (p.ok || p.notAnswering) && !p.cardFirst,
            "Unfiltered \(unf); left open with no tap: the block after the ended programme read as on now \(after) s after the end; tapped, the player "
                + "came up for it \(p.ok || p.notAnswering) (a picture \(p.ok), the not-answering line of its documentation address \(p.notAnswering)), a card \(p.cardFirst)"
        )
    }

    /// Run in the background by the walk, which ends the short listing a minute ahead once "open" is printed and writes
    /// its end to the held folder (short_end).
    func testV218End() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        let all = allGridRows(a)
        guard let s = all.first(where: { $0.tail != nil && $0.blocks.count == 1 && $0.blocks[0].now }), findGridRow(a, s.name) != nil else {
            print("HWTIME 218 open=false")
            step(218, false, "Unfiltered \(unf); the short listing's row not found")
            return
        }

        print("HWTIME 218 open=true at=\(Date().timeIntervalSince1970)")
        var endS: TimeInterval?
        let t0 = Date()
        while endS == nil, Date().timeIntervalSince(t0) < 600 {
            endS = held("short_end").flatMap(TimeInterval.init)
            sleep(2)
        }
        guard let endS else {
            step(218, false, "Unfiltered \(unf); the walk recipe did not end the short listing")
            return
        }

        let end = Date(timeIntervalSince1970: endS)
        var at: Date?
        while Date() < end.addingTimeInterval(150) {
            if let row = grid(a).rows.first(where: { $0.name == s.name }), row.noneLabel == Self.noGuide, row.blocks.isEmpty {
                at = Date()
                break
            }
            sleep(2)
        }
        gshot("step-218")
        let after = at.map { Int($0.timeIntervalSince(end)) } ?? -1
        let g = grid(a)
        var p: (ok: Bool, ms: Int, cardFirst: Bool, notAnswering: Bool) = (false, -1, false, false)
        if let row = g.rows.first(where: { $0.name == s.name }) {
            p = playAt(a, CGPoint(x: (g.left + g.right) / 2, y: row.cell.midY))
        }
        closeAfterPlay(a)
        print("HWTIME 218 none_after_s=\(after)")
        step(
            218,
            unf && at != nil && after <= 60 && (p.ok || p.notAnswering),
            "Unfiltered \(unf); the short listing ended by the walk recipe: its row read No guide for this channel yet. with no block \(after) s after "
                + "the last programme's end; tapped, the player came up for it \(p.ok || p.notAnswering)"
        )
    }

    func testV219NoRecord() {
        let a = glaunch()
        let unf = unfiltered(a)
        _ = openGrid(a)
        sleep(2)
        var seen = Set(labels(a))
        swipeSide(a, later: true)
        seen.formUnion(labels(a))
        swipeSide(a, later: false)
        let (_, gr) = words("grid", seen)
        gshot("step-219-grid")
        let g = grid(a)
        guard let r = g.rows.first(where: \.listed), let b = r.blocks.first(where: \.now) else {
            step(219, false, "Unfiltered \(unf); no block on now")
            return
        }

        let p = playAt(a, spot(b, g))
        sleep(10)
        var menuSeen = Set(labels(a))
        var opened = false
        for _ in 0 ..< 4 {
            let menu = a.buttons["Menu"].firstMatch
            if !(menu.exists && menu.isHittable) {
                // one tap shows the controls; wait for them to come in (a second tap at once hid them, walk3 2026-11-25)
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                let shown = Date().addingTimeInterval(3)
                while Date() < shown, !(menu.exists && menu.isHittable) {
                    usleep(200_000)
                }
                // lying down the controls read as not hittable while they fade in: tap the Menu where it stands
                // (walk5 2026-11-25), and count it opened when new lines came up
                if menu.exists, !menu.isHittable, menu.frame.width > 0 {
                    let before = Set(labels(a))
                    menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    sleep(1)
                    let after = Set(labels(a))
                    if after.subtracting(before).count >= 2 {
                        menuSeen.formUnion(after)
                        opened = true
                        print("HWTIME 219 menu tapped where it stands; new lines \(after.subtracting(before).count)")
                        break
                    }
                }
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
        if !opened {
            let shown = a.buttons
                .allElementsBoundByIndex
                .prefix(30)
                .map(\.label)
                .filter { !$0.isEmpty && $0.count <= 14 && !$0.contains(" ") }
            print("HWTIME 219 menu not found; player buttons \(shown)")
        }
        gshot("step-219-player")
        let (_, mr) = words("player-menu", menuSeen)
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        sleep(1)
        closeAfterPlay(a)
        step(
            219,
            unf && gr == 0 && mr == 0 && opened && p.ok,
            "Unfiltered \(unf); Record or remind on the grid \(gr), the player and its menu \(mr) (menu opened \(opened), played \(p.ok))"
        )
    }

    /// Run in the background by the walk, which sets the trial slot's return a minute ahead once "open" is printed.
    func testV220Return() {
        let a = glaunch()
        let unf = unfiltered(a)
        let (drawn, _) = openGrid(a)
        sleep(2)
        let g = grid(a)
        var cardUp = false
        if let r = g.rows.first(where: { r in r.blocks.contains { !$0.now && $0.frame.minX > g.left } }),
           let b = r.blocks.first(where: { !$0.now && $0.frame.minX > g.left })
        {
            let p = spot(b, g)
            tapAt(a, p.x, p.y)
            cardUp = a.descendants(matching: .any).matching(identifier: "hw.grid.card.line").firstMatch.waitForExistence(timeout: 5)
        }
        print("HWTIME 220 open=\(drawn && cardUp) unfiltered=\(unf) at=\(Date().timeIntervalSince1970)")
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
        let cardLeft = a.descendants(matching: .any).matching(identifier: "hw.grid.card.line").count
        let leaks = gridLeaks(a, title)
        let alert = a.alerts.firstMatch.exists
        gshot("step-220")
        if alert {
            a.alerts.firstMatch.buttons.firstMatch.tap()
            sleep(1)
        }
        tab(a, "Home")
        let fam = waitPill(a, Self.family, 20)
        print("HWTIME 220 alert_over_line=\(alert) pill='\(pill(a).exists ? pill(a).label : "-")'")
        print("HWTIME 220 family-at=\(at) (\(at > 0))")
        step(
            220,
            unf && drawn && cardUp && said == Self.familyLink && cardLeft == 0 && leaks == 0 && fam,
            "Unfiltered \(unf), the grid open \(drawn) with a later block's card \(cardUp); with no tap the card and the grid closed to line 29's sentence "
                + "\(said == Self.familyLink); a card left \(cardLeft), programme titles or grid parts left \(leaks); the pill Family: up to PG \(fam)"
        )
    }

    func testV221Family() {
        let a = glaunch()
        let fam = toFamily(a)
        tab(a, "Media")
        sleep(2)
        let noRow = liveRow(a, wait: 5) == nil
        gshot("step-221-media")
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
        gshot("step-221-search")
        a.terminate()
        let b = glaunch()
        var leakOpen = 0
        for _ in 0 ..< 20 {
            leakOpen += gridLeaks(b, title)
            usleep(400_000)
        }
        gshot("step-221-open")
        step(
            221,
            fam && noRow && !title.isEmpty && said == "Nothing on the shelf for '\(title)'." && under == Self
                .familySearch && leakSearch == 0 && leakOpen == 0,
            "Family \(fam); no Live TV row \(noRow); search: the shelf line \(said.hasPrefix("Nothing on the shelf for '")), the Family line under it "
                + "\(under == Self.familySearch), the title in results \(leakSearch); on opening again, 20 reads in 8 s: a grid or a title \(leakOpen)"
        )
    }

    func testV222Pinned() {
        let a = glaunch()
        let fam = waitPill(a, Self.family, 20)
        tab(a, "Media")
        sleep(2)
        let noRow = liveRow(a, wait: 5) == nil
        let noGrid = !gridOpen(a)
        gshot("step-222-media")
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
        gshot("step-222-search")
        step(
            222,
            fam && noRow && noGrid && !title
                .isEmpty && said == "Nothing on the shelf for '\(title)'." && !under && !saysHidden && leak == 0,
            "the pinned stand-in on an iPad, pill Family \(fam); no Live TV row \(noRow), no grid \(noGrid); search: the shelf line "
                + "\(said.hasPrefix("Nothing on the shelf for '")), a line under it \(under), a line saying something is not shown \(saysHidden), the title in results \(leak)"
        )
    }

    func testV223Home() {
        let a = glaunch()
        let unf = unfiltered(a)
        tab(a, "Home")
        sleep(3)
        let title = held("programme")
        var leaks = 0
        var seen = Set<String>()
        for _ in 0 ..< 6 {
            leaks += gridLeaks(a, title)
            seen.formUnion(labels(a))
            a.swipeUp()
            sleep(1)
        }
        let onNowRow = seen
            .contains { $0.localizedCaseInsensitiveContains("on now") || $0 == "Live TV" || $0.localizedCaseInsensitiveContains("channels")
            }
        gshot("step-223")
        step(
            223,
            unf && title != nil && leaks == 0 && !onNowRow,
            "Unfiltered on the trial PIN \(unf); on the home, every row read: a programme's title or a part of the grid \(leaks), a row of what is on now \(onNowRow)"
        )
    }

    func testV224Unreachable() {
        let a = glaunch()
        let unf = unfiltered(a)
        let (drawn, _) = openGrid(a)
        a.terminate()
        let b = glaunch(["-hwUnreachable"])
        tab(b, "Home")
        let banner = b.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Can't reach the house."))
            .firstMatch
            .waitForExistence(timeout: 15)
        tab(b, "Media")
        sleep(2)
        let noRow = liveRow(b, wait: 5) == nil
        let title = held("programme")
        let leaks = gridLeaks(b, title)
        gshot("step-224")
        step(
            224,
            unf && drawn && banner && noRow && leaks == 0,
            "Unfiltered \(unf), the grid drawn first \(drawn); nothing connected: the line that the house cannot be reached \(banner), "
                + "no Live TV row \(noRow), a programme's title or a part of the grid drawn from what the iPad kept \(leaks)"
        )
    }
}
