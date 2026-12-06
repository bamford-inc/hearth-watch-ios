//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthLiveTests.swift: USER-SCRIPT.md section 5e, groups N and O, the steps of order
// 2026-11-18-1812-CPV (row 7 of the live TV plan, the sample in the app) [via Archiver]. Ours, MPL-2.0.
// Driven by tools/walk_cpv.sh, one test a step: 143 to 150 as the trial person Unfiltered on the trial PIN, 152, 153 and
// 156 in Family mode and back, 154 as the pinned stand-in. A channel is found by its place in the list, never by a name:
// a name read off the screen is held in the test's memory, or in the walk's held folder on the Mac (HW_HELD, removed
// by the walk's trap), and is never printed. The trial PIN arrives as HW_PIN (never printed: a shot shows dots); the
// first channel's id for the link (step 153) as HW_CHANNEL_ID; the made-up channel that never answers as HW_FIXTURE.
// Order CVW (tools/walk_cvw.sh): HW_AT_HOME=1 launches with the Debug -hwAtHome, HW_CHANNEL_PLACE plays the channel at
// that place of the whole list, HW_LINE_MS is step 149's figure (the script's, in ms).
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> ..., HWWORDS page=<p> texts=<n> forbidden=<n> record=<n>.
//

import ObjectiveC
import XCTest

final class HearthLiveTests: XCTestCase {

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

    // MARK: words

    private static let row = "Live TV"
    private static let family = "Family: up to PG"
    private static let untilFive = "Unfiltered until 05:00"
    private static let notAnswering = "This channel is not answering right now. The house checks every channel twice a day."
    private static let familyLink = "Live TV is not shown in Family mode."
    private static let familySearch = "Family mode is on. Some films are not shown."
    private static let chrome: Set<String> = ["Home", "Search", "Media", "Live TV", "Back", "Movies", "Shows", "Favorites"]

    // MARK: helpers

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func step(_ n: Int, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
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

    private func launch() -> XCUIApplication {
        let a = XCUIApplication()
        if env["HW_AT_HOME"] == "1" {
            a.launchArguments += ["-hwAtHome"] // order CVW: the play at home, walked from the build Mac (Debug only)
        }
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    /// Unfiltered on the trial PIN: the pill, Unfiltered, the pad. Nothing typed when the pill already says it.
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

    /// Family at Up to PG from the picker (going down asks nothing).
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

    private static let banned = try? NSRegularExpression(
        pattern: "\\b(jellyfin|swiftfin|servers?|tokens?|transcod\\w*|polic(y|ies)|tuners?|playlists?|iptv|m3u8?)\\b",
        options: [.caseInsensitive]
    )
    private static let record = try? NSRegularExpression(pattern: "\\brecord\\w*", options: [.caseInsensitive])

    private static func hits(_ re: NSRegularExpression?, _ seen: Set<String>) -> Int {
        seen.count(where: { t in re?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil })
    }

    /// The barred words and the word Record on one screen; prints a HWWORDS line (counts only, never a text).
    @discardableResult
    private func words(_ page: String, _ seen: Set<String>) -> (Int, Int) {
        let f = Self.hits(Self.banned, seen), r = Self.hits(Self.record, seen)
        print("HWWORDS page=\(page) texts=\(seen.count) forbidden=\(f) record=\(r)")
        return (f, r)
    }

    /// The Live TV row in Media: its element, and whether it sits under Movies and Shows.
    private func liveRow(_ a: XCUIApplication, wait: TimeInterval = 15) -> (XCUIElement?, Bool) {
        let row = a.descendants(matching: .any).matching(NSPredicate(format: "label == %@", Self.row)).firstMatch
        guard row.waitForExistence(timeout: wait) else { return (nil, false) }

        let above = ["Movies", "Shows"].compactMap { w -> CGFloat? in
            let e = a.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", w)).firstMatch
            return e.exists ? e.frame.minY : nil
        }
        return (row, above.count == 2 && above.allSatisfy { $0 < row.frame.minY })
    }

    /// One channel's name and place, from one snapshot of the screen (a list redrawing cannot fail the read).
    private struct Ch {
        let label: String
        let frame: CGRect
    }

    private func flat(_ a: XCUIApplication) -> (all: [XCUIElementSnapshot], screen: CGRect) {
        guard let snap = try? a.snapshot() else { return ([], .zero) }

        var all: [XCUIElementSnapshot] = []
        func walk(_ s: XCUIElementSnapshot) {
            all.append(s)
            s.children.forEach(walk)
        }
        walk(snap)
        return (all, snap.frame)
    }

    /// The content area: below the bar, above the tab bar, on the screen.
    private func content(_ all: [XCUIElementSnapshot], _ screen: CGRect) -> (CGFloat, CGFloat) {
        let barY = all.filter { $0.elementType == .navigationBar }.map(\.frame.maxY).max() ?? 100
        let tabY = all.filter { $0.elementType == .tabBar }.map(\.frame.minY).min() ?? screen.maxY
        return (barY, tabY)
    }

    /// The channels drawn, in their place on the screen (top to bottom, left to right): name texts only.
    private func channels(_ a: XCUIApplication) -> [Ch] {
        let (all, screen) = flat(a)
        let (barY, tabY) = content(all, screen)
        return all
            .filter { s in
                let f = s.frame
                return s.elementType == .staticText && !s.label.isEmpty && !Self.chrome.contains(s.label) && f.width > 0
                    && f.minY > barY && f.maxY < tabY && f.minX >= 0 && f.maxX <= screen.maxX
            }
            .map { Ch(label: $0.label, frame: $0.frame) }
            .sorted { abs($0.frame.minY - $1.frame.minY) < 8 ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY }
    }

    /// Pictures in the content area (a channel's logo, a poster).
    private func pictures(_ a: XCUIApplication) -> Int {
        let (all, screen) = flat(a)
        let (barY, tabY) = content(all, screen)
        return all.count(where: { $0.elementType == .image && $0.frame.width > 30 && $0.frame.minY > barY && $0.frame.maxY < tabY })
    }

    private func tapAt(_ a: XCUIApplication, _ c: Ch) {
        a.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: c.frame.midX, dy: c.frame.midY)).tap()
    }

    /// Media, then Live TV; true with the channels' first screen drawn, and the ms from the tap.
    private func openLive(_ a: XCUIApplication) -> (Bool, Int) {
        tab(a, "Media")
        guard let row = liveRow(a).0 else { return (false, -1) }

        row.tap()
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 15 {
            if channels(a).count >= 6 {
                return (true, Int(Date().timeIntervalSince(t0) * 1000))
            }
            usleep(100_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000))
    }

    private func backToMedia(_ a: XCUIApplication) {
        for _ in 0 ..< 4 {
            let back = a.navigationBars.buttons.firstMatch
            guard back.exists, back.isHittable, !(a.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", Self.row))
                .firstMatch
                .exists && a.navigationBars["Media"].exists)
            else { break }

            back.tap()
            sleep(1)
        }
        tab(a, "Media")
    }

    /// The player is open while its close control or its picture is there.
    private func playerOpen(_ a: XCUIApplication) -> Bool {
        a.buttons["closePlayerButton"].exists || a.otherElements["videoPlayer"].exists
    }

    private func closePlayer(_ a: XCUIApplication) {
        for _ in 0 ..< 6 {
            if !playerOpen(a), a.buttons["Play"].exists {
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

    /// Order CVW: the channel at a place in the whole list (1 is the first), read down the list screen by screen; the
    /// names stay in the test's memory and are never printed. Nil when the list ends before the place.
    private func channelAt(_ a: XCUIApplication, _ place: Int) -> Ch? {
        var seen: [String] = []
        for _ in 0 ..< 10 {
            for c in channels(a) where !seen.contains(c.label) {
                seen.append(c.label)
                if seen.count == place {
                    return c
                }
            }
            a.swipeUp()
            sleep(1)
        }
        return nil
    }

    /// A channel's page by its place on the first screen (or its place in the whole list from HW_CHANNEL_PLACE, order
    /// CVW), then Play; the ms from the tap on the channel to a moving picture (the getting-ready line gone with the
    /// player open), or -1.
    private func playChannel(_ a: XCUIApplication, place: Int) -> (Bool, Int) {
        let list = channels(a)
        let wanted = Int(env["HW_CHANNEL_PLACE"] ?? "")
        var pick: Ch? = wanted.map { channelAt(a, $0) } ?? (list.count > place ? list[place] : nil)
        // order CVW: a name low on the screen sits under the floating tab bar: draw the list up a little and find it again
        if wanted != nil, let p = pick, p.frame.maxY > a.windows.firstMatch.frame.height * 0.6 {
            let w = a.windows.firstMatch
            w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.1, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            sleep(1)
            pick = channels(a).first { $0.label == p.label }
        }
        guard let pick else { return (false, -1) }

        tapAt(a, pick)
        let t0 = Date()
        let play = a.buttons["Play"].firstMatch
        guard play.waitForExistence(timeout: 20) else { return (false, -1) }

        play.tap()
        let line = a.descendants(matching: .any).matching(identifier: "hw.play.line").firstMatch
        sleep(2)
        while Date().timeIntervalSince(t0) < 60 {
            if playerOpen(a) || !a.buttons["Play"].exists, !line.exists {
                return (true, Int(Date().timeIntervalSince(t0) * 1000))
            }
            usleep(250_000)
        }
        return (false, Int(Date().timeIntervalSince(t0) * 1000))
    }

    // MARK: N. Find a channel and play it

    func testN143Row() {
        let a = launch()
        let unf = unfiltered(a)
        tab(a, "Media")
        let (row, under) = liveRow(a)
        sleep(1)
        shot("step-143")
        let (f, r) = words("media", Set(labels(a)))
        step(
            143,
            unf && row != nil && row?.label == Self.row && under,
            "Unfiltered \(unf); the row '\(row?.label ?? "-")' under Movies and Shows \(under); forbidden \(f), record \(r)"
        )
    }

    func testN144Channels() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, ms) = openLive(a)
        sleep(1)
        shot("step-144")
        let list = channels(a)
        let logos = pictures(a)
        let (f, r) = words("live-tv", Set(labels(a)))
        if let first = list.first {
            hold("name", first.label)
        }
        print("HWTIME 144 drawn=\(drawn) ms=\(ms) (from the tap on the row) names=\(list.count) pictures=\(logos)")
        // the logos are read from the shot: the screen reader does not report a channel's logo as a picture
        step(
            144,
            unf && drawn && ms <= 3000 && list.count >= 6,
            "Unfiltered \(unf); the first screen drawn in \(ms) ms with \(list.count) names (logos: the shot; \(logos) reported as pictures); "
                + "forbidden \(f), record \(r)"
        )
    }

    func testN145Search() {
        let a = launch()
        let unf = unfiltered(a)
        guard let name = held("name"), name.count >= 3 else {
            step(145, false, "Unfiltered \(unf); no channel held from step 144")
            return
        }

        tab(a, "Search")
        tab(a, "Search")
        let field = a.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10) else {
            step(145, false, "Unfiltered \(unf); no search field")
            return
        }

        field.tap()
        field.typeText(String(name.prefix(3)))
        let t0 = Date()
        let hit = a.staticTexts.matching(NSPredicate(format: "label == %@", name)).firstMatch
        let found = hit.waitForExistence(timeout: 5)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        sleep(1)
        shot("step-145")
        let (f, r) = words("search", Set(labels(a)))
        print("HWTIME 145 found=\(found) ms=\(ms) (from the third letter)")
        step(
            145,
            unf && found && ms <= 2000,
            "Unfiltered \(unf); the first channel of the list found by its first three letters in \(ms) ms; forbidden \(f), record \(r)"
        )
    }

    func testN146Play() {
        let a = launch()
        let unf = unfiltered(a)
        let (drawn, _) = openLive(a)
        let (moved, ms) = drawn ? playChannel(a, place: 0) : (false, -1)
        let home = env["HW_AT_HOME"] == "1"
        let where_ = home ? "at home (-hwAtHome: the at-home wait, the bytes through the public name)" : "away from home"
        print("HWTIME 146 moved=\(moved) ms=\(ms) (from the tap on the channel; \(where_))")
        print("HWNET start at=\(Date().timeIntervalSince1970)")
        sleep(8)
        shot("step-146")
        let (f, r) = words("player", Set(labels(a)))
        let hold = Int(env["HW_PLAY_SECONDS"] ?? "") ?? 40
        sleep(UInt32(max(0, hold - 8)))
        let still = playerOpen(a) || !a.buttons["Play"].exists
        print("HWNET stop at=\(Date().timeIntervalSince1970)")
        closePlayer(a)
        step(
            146,
            unf && moved && still,
            "Unfiltered \(unf); a moving picture \(ms) ms after the tap on the channel, \(where_); "
                + "still playing at \(hold) s \(still); forbidden \(f), record \(r)"
        )
    }

    func testN147Shelf() {
        let a = launch()
        let unf = unfiltered(a)
        guard let name = held("name") else {
            step(147, false, "no channel held")
            return
        }

        tab(a, "Home")
        sleep(3)
        var seen = Set(labels(a))
        for _ in 0 ..< 6 {
            a.swipeUp()
            usleep(600_000)
            seen.formUnion(labels(a))
        }
        let onShelf = seen.contains(name)
        let continueRow = seen.contains("Continue watching")
        for _ in 0 ..< 6 {
            a.swipeDown()
        }
        shot("step-147")
        words("home", seen)
        _ = openLive(a)
        let list = channels(a)
        let place = list.firstIndex { $0.label == name }
        var resume = -1
        if let place {
            tapAt(a, list[place])
            _ = a.buttons["Play"].firstMatch.waitForExistence(timeout: 20)
            sleep(2)
            let page = Set(labels(a))
            resume = page.count(where: { $0.localizedCaseInsensitiveContains("resume") })
            shot("step-147-page")
            words("channel", page)
        }
        step(
            147,
            unf && !onShelf && resume == 0,
            "Unfiltered \(unf); the channel played in step 146 on a row of the shelf \(onShelf) (Continue watching drawn \(continueRow)); "
                + "its page found \(place != nil), Resume on it \(resume)"
        )
    }

    func testN148Heart() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openLive(a)
        let firstScreen = Set(channels(a).map(\.label))
        for _ in 0 ..< 3 {
            a.swipeUp()
            sleep(1)
        }
        let below = channels(a).filter { !firstScreen.contains($0.label) }
        guard let pick = below.last else {
            step(148, false, "Unfiltered \(unf); no channel below the first screen")
            return
        }

        let name = pick.label
        tapAt(a, pick)
        let heart = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'favorite'")).firstMatch
        guard heart.waitForExistence(timeout: 20) else {
            shot("step-148-page")
            step(148, false, "Unfiltered \(unf); no heart on the channel's page")
            return
        }

        heart.tap()
        sleep(2)
        // the name of the channel actually hearted: its page's title in the bar
        let title = a.navigationBars.staticTexts.firstMatch
        let tapped = title.exists ? title.label : name
        print("HWTIME 148 the tapped place is the hearted page \(tapped == name)")
        let hearted = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'remove from favorite'")).firstMatch.exists
        backToMedia(a)
        _ = openLive(a)
        var isFirst = false
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 10, !isFirst {
            // a name, not the heart mark on a poster (a small text of its own)
            isFirst = channels(a).first { $0.frame.width > 60 }?.label == tapped
            usleep(250_000)
        }
        shot("step-148")
        // put it back: the heart off, so the house is left as found
        if let again = channels(a).first(where: { $0.label == tapped }) {
            tapAt(a, again)
        }
        let off = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'remove from favorite'")).firstMatch
        var unhearted = false
        if off.waitForExistence(timeout: 20) {
            off.tap()
            sleep(2)
            unhearted = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'add to favorite'")).firstMatch.exists
        }
        print("HWTIME 148 hearted=\(hearted) first=\(isFirst) heart-off-after=\(unhearted)")
        step(
            148,
            unf && hearted && isFirst,
            "Unfiltered \(unf); a channel below the first screen hearted \(hearted); first on opening Live TV again \(isFirst); "
                + "its heart taken off after \(unhearted)"
        )
    }

    func testN149NotAnswering() {
        let a = launch()
        let unf = unfiltered(a)
        let fixture = env["HW_FIXTURE"] ?? "-"
        _ = openLive(a)
        var stopped: Ch?
        for _ in 0 ..< 6 {
            stopped = channels(a).first { $0.label == fixture }
            if stopped != nil {
                break
            }
            a.swipeUp()
            sleep(1)
        }
        guard let stopped else {
            step(149, false, "Unfiltered \(unf); the walk's stopped channel not in the list")
            return
        }

        let listBefore = channels(a).count
        tapAt(a, stopped)
        let play = a.buttons["Play"].firstMatch
        guard play.waitForExistence(timeout: 20) else {
            step(149, false, "Unfiltered \(unf); the stopped channel's page did not open")
            return
        }

        play.tap()
        let t0 = Date()
        let line = a.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'hw.play.line' AND label == %@", Self.notAnswering))
            .firstMatch
        let limit = Int(env["HW_LINE_MS"] ?? "") ?? 15000 // order CVW: the script's figure for this play, in ms
        let said = line.waitForExistence(timeout: TimeInterval(limit / 1000 + 15))
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        shot("step-149")
        let alert = a.alerts.firstMatch.exists
        let (f, r) = words("not-answering", Set(labels(a)))
        var closed = false
        let t1 = Date()
        while Date().timeIntervalSince(t1) < 15 {
            if !playerOpen(a), a.buttons["Play"].exists || !channels(a).isEmpty {
                closed = true
                break
            }
            usleep(250_000)
        }
        sleep(1)
        let back = a.navigationBars.buttons.firstMatch
        if a.buttons["Play"].exists, back.exists {
            back.tap()
            sleep(2)
        }
        let listAfter = channels(a).count
        shot("step-149-after")
        print("HWTIME 149 said=\(said) ms=\(ms) (from the tap on Play) closed=\(closed) alert=\(alert)")
        step(
            149,
            unf && said && ms <= limit && closed && !alert && listAfter > 0,
            "Unfiltered \(unf); the line in \(ms) ms of the tap (the script's figure \(limit) ms); the player closed by itself \(closed); upstream's alert \(alert); "
                +
                "the list of channels there after \(listAfter > 0) (\(listBefore) then \(listAfter) names drawn); forbidden \(f), record \(r)"
        )
    }

    func testN150NoRecord() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openLive(a)
        let list = channels(a)
        guard list.count > 1 else {
            step(150, false, "Unfiltered \(unf); no channels")
            return
        }

        tapAt(a, list[1])
        let play = a.buttons["Play"].firstMatch
        _ = play.waitForExistence(timeout: 20)
        sleep(2)
        var pageSeen = Set(labels(a))
        a.swipeUp()
        sleep(1)
        pageSeen.formUnion(labels(a))
        a.swipeDown()
        sleep(1)
        shot("step-150-page")
        let (pf, pr) = words("channel", pageSeen)
        let playAgain = a.buttons["Play"].firstMatch
        if playAgain.waitForExistence(timeout: 10) {
            playAgain.tap()
        }
        let tp = Date()
        while Date().timeIntervalSince(tp) < 40, !(playerOpen(a) || !a.buttons["Play"].exists) {
            usleep(250_000)
        }
        sleep(15)
        var menuSeen = Set<String>()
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
        shot("step-150-player")
        let (mf, mr) = words("player-menu", menuSeen)
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        sleep(1)
        closePlayer(a)
        step(
            150,
            unf && pr == 0 && mr == 0 && opened,
            "Unfiltered \(unf); Record on the channel's page \(pr), in the player and its menu \(mr) (menu opened \(opened)); "
                + "forbidden \(pf) and \(mf)"
        )
    }

    // MARK: O. Family mode and the pinned profiles

    func testO152Family() {
        let a = launch()
        let unf = unfiltered(a)
        _ = openLive(a)
        let names = Set(channels(a).map(\.label))
        backToMedia(a)
        let fam = toFamily(a)
        tab(a, "Media")
        sleep(2)
        let gone = liveRow(a, wait: 5).0 == nil
        shot("step-152-media")
        words("media-family", Set(labels(a)))
        a.terminate()
        let b = XCUIApplication()
        b.launch()
        var flashes = 0
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 8 {
            if !names.isDisjoint(with: Set(labels(b))) {
                flashes += 1
            }
            usleep(50000)
        }
        shot("step-152-reopen")
        print("HWTIME 152 names-held=\(names.count) reads-with-a-channel=\(flashes)")
        step(
            152,
            unf && fam && gone && flashes == 0 && !names.isEmpty,
            "from Unfiltered \(unf) to Family \(fam); no Live TV row with no restart \(gone); opened again, reads of the screen "
                + "for 8 s with a channel's name: \(flashes) (names of the first screen held: \(names.count))"
        )
    }

    func testO153FamilySearchLink() {
        let a = launch()
        let fam = waitPill(a, Self.family, 20) || toFamily(a)
        guard let name = held("name") else {
            step(153, false, "no channel held")
            return
        }

        tab(a, "Search")
        tab(a, "Search")
        var said = "-", under = "-", leaks = -1
        let field = a.searchFields.firstMatch
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText(name)
            let nothing = a.staticTexts["hw.search.nothing"].firstMatch
            if nothing.waitForExistence(timeout: 15) {
                sleep(2)
                said = nothing.label
                under = a.staticTexts["hw.search.family"].firstMatch.exists ? a.staticTexts["hw.search.family"].firstMatch.label : "-"
            }
            leaks = texts(a, "label == %@", name).count
        }
        shot("step-153-search")
        let (sf, _) = words("search-family", Set(labels(a)))
        let searchOK = said == "Nothing on the shelf for '\(name)'." && under == Self.familySearch && leaks == 0

        guard let id = env["HW_CHANNEL_ID"], !id.isEmpty, let url = URL(string: "hearthwatch://item/\(id)") else {
            step(153, false, "no channel id handed to the test")
            return
        }

        a.open(url)
        let sentence = a.staticTexts["hw.link.family"].firstMatch
        let shown = sentence.waitForExistence(timeout: 20)
        sleep(2)
        let named = texts(a, "label CONTAINS %@", name).count
        let pics = pictures(a)
        let playShown = a.buttons["Play"].exists
        shot("step-153-link")
        let (lf, _) = words("link-family", Set(labels(a)))
        step(
            153,
            fam && searchOK && shown && sentence.label == Self.familyLink && named == 0 && pics == 0 && !playShown,
            "Family \(fam); search: the shelf line \(said.hasPrefix("Nothing on the shelf for '")) and under it the Family line "
                + "\(under == Self.familySearch), the name elsewhere \(leaks); by the link '\(shown ? sentence.label : "-")', its name \(named), "
                + "pictures \(pics), Play \(playShown); forbidden \(sf) and \(lf)"
        )
    }

    func testO154Pinned() {
        let a = launch()
        let fam = waitPill(a, Self.family, 20)
        tab(a, "Media")
        sleep(2)
        let noRow = liveRow(a, wait: 5).0 == nil
        shot("step-154-media")
        words("media-pinned", Set(labels(a)))
        guard let name = held("name") else {
            step(154, false, "no channel held")
            return
        }

        tab(a, "Search")
        tab(a, "Search")
        var said = "-", under = false, leaks = -1
        let field = a.searchFields.firstMatch
        if field.waitForExistence(timeout: 10) {
            field.tap()
            field.typeText(name)
            let nothing = a.staticTexts["hw.search.nothing"].firstMatch
            if nothing.waitForExistence(timeout: 15) {
                sleep(2)
                said = nothing.label
                under = a.staticTexts["hw.search.family"].firstMatch.exists
            }
            leaks = texts(a, "label == %@", name).count
        }
        let lines = Set(labels(a))
        let saysHidden = lines
            .contains { $0.localizedCaseInsensitiveContains("not shown") || $0.contains("Live TV") || $0.contains("Family mode") }
        shot("step-154-search")
        let (f, _) = words("search-pinned", lines)
        step(
            154,
            fam && noRow && said == "Nothing on the shelf for '\(name)'." && !under && leaks == 0 && !saysHidden,
            "the pinned stand-in, pill Family \(fam); no Live TV row \(noRow); search: the shelf line \(said.hasPrefix("Nothing on the shelf for '")), "
                +
                "a line under it \(under), the name elsewhere \(leaks), a line saying something is not shown \(saysHidden); forbidden \(f)"
        )
    }

    func testO156Back() {
        let a = launch()
        let wasFamily = waitPill(a, Self.family, 20)
        tab(a, "Media")
        sleep(1)
        let goneBefore = liveRow(a, wait: 3).0 == nil
        let unf = unfiltered(a)
        tab(a, "Media")
        let (row, under) = liveRow(a, wait: 20)
        sleep(1)
        shot("step-156")
        words("media-back", Set(labels(a)))
        step(
            156,
            wasFamily && goneBefore && unf && row != nil && under,
            "Family at the start \(wasFamily), no row then \(goneBefore); Unfiltered on the trial PIN \(unf); the row 'Live TV' back under "
                + "Movies and Shows with no restart \(row != nil && under)"
        )
    }
}
