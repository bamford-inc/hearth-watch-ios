//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthOfflineTests.swift: USER-SCRIPT.md section 5f group Q, steps 166 to 173, and the floor of
// order 2026-11-21-0902-DAZ (offline films: a film put on the device and played with nothing connected) [via Engineer].
// Ours, MPL-2.0. Driven by tools/walk_daz.sh, one test a step, as the trial person `walk` Unfiltered on the trial PIN
// (HW_PIN, never printed: a shot shows dots), and for the control's absence (step 188's half, the order's pinned line)
// as the pinned stand-in. The films: A Trip to the Moon (found by search, "Tri") and the test film (HW_TFILM_ID, its id
// handed on stdin by the walk). Nothing connected is the Debug -hwUnreachable (step 7's stand-in); the walk's own cut
// of both house names (tools/throttle.sh cut) stands for airplane mode in the middle of a download (step 170).
// Lines the walk reads: HWSTEP <n> PASS|FAIL (...), HWTIME <n> ....
// Order DBB [via Engineer]: group R, steps 174 to 181, the timer and renew, and the order's two short clock lines
// (tools/walk_dbb.sh).
// Order DBD [via Engineer]: group S, steps 182 to 189, the list reached from Media, Family mode and the pinned
// stand-in (tools/walk_dbd.sh).
//

import ObjectiveC
import UIKit
import XCTest

final class HearthOfflineTests: XCTestCase {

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

    // MARK: words (the script's, section 4 lines 4, 34, 35, 39 and 40)

    private static let untilFive = "Unfiltered until 05:00"
    private static let trip = "A Trip to the Moon"
    private static let testFilm = "Hearth Watch test film"
    private static let gettingReadyLine =
        "The house is making a smaller copy, one film at a time. A long film can take an hour. It downloads by itself when it is ready."
    private static let pausedLine = "It goes on by itself when the house answers."

    // MARK: helpers

    private var now: String {
        String(format: "%.3f", Date().timeIntervalSince1970)
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func step(_ n: String, _ ok: Bool, _ detail: String) {
        print("HWSTEP \(n) \(ok ? "PASS" : "FAIL") (\(detail))")
    }

    private func pill(_ a: XCUIApplication) -> XCUIElement {
        a.buttons["hw.pill"].firstMatch
    }

    private func waitPill(_ a: XCUIApplication, _ words: String, _ seconds: TimeInterval) -> Bool {
        wait(seconds) { self.pill(a).exists && self.pill(a).label == words }
    }

    private func wait(_ seconds: TimeInterval, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if cond() {
                return true
            }
            usleep(200_000)
        }
        return cond()
    }

    private func launch(_ args: [String] = [], shelf: Bool = true) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        if shelf {
            _ = pill(a).waitForExistence(timeout: 30)
        }
        return a
    }

    private func control(_ a: XCUIApplication) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: "hw.offline.control").firstMatch
    }

    private func text(_ a: XCUIApplication, _ id: String) -> String? {
        let e = a.staticTexts[id].firstMatch
        return e.exists ? e.label : nil
    }

    /// A Trip to the Moon's page, from search ("Tri").
    private func openTrip(_ a: XCUIApplication) -> Bool {
        let tab = a.tabBars.buttons["Search"].firstMatch
        guard tab.waitForExistence(timeout: 10) else { return false }

        tab.tap()
        let field = a.searchFields.firstMatch
        guard field.waitForExistence(timeout: 5) else { return false }

        field.tap()
        field.typeText("Tri")
        let hit = a.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", Self.trip)).firstMatch
        guard hit.waitForExistence(timeout: 10) else { return false }

        hit.tap()
        return a.buttons["Play"].firstMatch.waitForExistence(timeout: 30)
    }

    /// The test film's page, by its link.
    private func openTestFilm(_ a: XCUIApplication) -> Bool {
        guard let id = env["HW_TFILM_ID"], id.count == 32, let url = URL(string: "hearthwatch://item/\(id)") else { return false }

        a.open(url)
        guard a.buttons["Play"].firstMatch.waitForExistence(timeout: 30) else { return false }

        sleep(1)
        return true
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
        print("HWTIME player-closed=\(!a.buttons["closePlayerButton"].exists) at=\(now)")
    }

    private func percent(_ label: String) -> Int? {
        guard let r = label.range(of: "[0-9]+(?=%$)", options: .regularExpression) else { return nil }

        return Int(label[r])
    }

    // MARK: the trial person Unfiltered (the test film sits above every Family level)

    func testQ0Unfiltered() {
        let a = launch()
        if waitPill(a, Self.untilFive, 10) {
            step("0", true, "already '\(Self.untilFive)'")
            return
        }
        guard let pin = env["HW_PIN"], pin.count == 4 else {
            step("0", false, "no trial PIN handed to the test")
            return
        }

        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
        guard row.waitForExistence(timeout: 10) else {
            step("0", false, "the picker did not open")
            return
        }

        row.tap()
        _ = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
        for d in pin {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
        }
        step("0", waitPill(a, Self.untilFive, 20), "pill '\(pill(a).label)' through the trial pad")
    }

    // MARK: step 166, the control and the three lengths

    func testQ166Lengths() {
        let a = launch()
        guard openTrip(a) else {
            shot("step-166")
            step("166", false, "A Trip to the Moon's page did not open")
            return
        }

        let c = control(a)
        let first = c.waitForExistence(timeout: 10) ? c.label : "-"
        c.tap()
        let rows = a.buttons.matching(identifier: "hw.offline.length")
        _ = rows.firstMatch.waitForExistence(timeout: 5)
        let labels = rows.allElementsBoundByIndex.map(\.label)
        let ticked = rows.allElementsBoundByIndex.filter { ($0.value as? String) == "ticked" }.map(\.label)
        let size = text(a, "hw.offline.size") ?? "-"
        let go = a.buttons["hw.offline.go"].firstMatch
        let goLabel = go.exists ? go.label : "-"
        shot("step-166")
        // close the lengths with nothing picked: nothing starts
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        sleep(2)
        if go.exists {
            a.swipeDown()
            sleep(2)
        }
        let after = c.exists ? c.label : "-"
        shot("step-166-after")
        let ok = first == "Download" && labels == ["2 days", "7 days", "30 days"] && ticked == ["7 days"]
            && size.hasPrefix("About ") && size.hasSuffix(" GB") && goLabel == "Download" && after == "Download"
        step("166", ok, "control '\(first)', lengths \(labels), tick \(ticked), size '\(size)', button '\(goLabel)', after '\(after)'")
    }

    // MARK: step 167, the full device

    func testQ167Full() {
        let a = launch(["-hwOfflineFull"])
        guard openTrip(a) else {
            step("167", false, "A Trip to the Moon's page did not open")
            return
        }

        control(a).tap()
        let go = a.buttons["hw.offline.go"].firstMatch
        guard go.waitForExistence(timeout: 5) else {
            step("167", false, "no button Download")
            return
        }

        go.tap()
        let line = a.staticTexts["hw.offline.noroom"].firstMatch
        _ = line.waitForExistence(timeout: 5)
        let words = line.exists ? line.label : "-"
        let pattern = "^Not enough room\\. This film needs about [0-9]+\\.[0-9] GB and [0-9]+\\.[0-9] GB is free\\.$"
        let shape = words.range(of: pattern, options: .regularExpression) != nil
        let after = control(a).label
        shot("step-167")
        step("167", shape && after == "Download", "'\(words)', control '\(after)'")
    }

    // MARK: step 168, getting it ready, and again after the app is closed and opened

    func testQ168GettingReady() {
        let slow = ["-hwOfflineSlow", env["HW_SLOW"] ?? "180"]
        var a = launch(slow)
        guard openTestFilm(a) else {
            step("168", false, "the test film's page did not open")
            return
        }

        control(a).tap()
        let go = a.buttons["hw.offline.go"].firstMatch
        guard go.waitForExistence(timeout: 5) else {
            step("168", false, "no button Download")
            return
        }

        go.tap()
        let t0 = Date()
        let up = wait(2) { self.control(a).label == "Getting it ready" && self.text(a, "hw.offline.line") == Self.gettingReadyLine }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("HWTIME 168 ready-words ms=\(ms) at=\(now)")
        shot("step-168")
        a.terminate()
        a = launch(slow)
        guard openTestFilm(a) else {
            step("168", false, "the page did not open again")
            return
        }

        let again = wait(5) { self.control(a).label == "Getting it ready" && self.text(a, "hw.offline.line") == Self.gettingReadyLine }
        shot("step-168-again")
        step("168", up && again, "words up in \(ms) ms; on opening again: '\(control(a).label)'")
    }

    // MARK: steps 169 and 170, downloading, paused while nothing is connected, going on, downloaded

    func testQ169to170Download() {
        let a = launch(["-hwOfflineSlow", env["HW_SLOW"] ?? "180"])
        guard openTestFilm(a) else {
            step("169", false, "the test film's page did not open")
            return
        }

        var seen: [Int] = []
        var fell = false
        var pausedAt: Int?
        var pausedLine = false
        var wentOn = false
        var done = false
        var shots: Set<String> = []
        let limit = Double(env["HW_DOWNLOAD_SECONDS"] ?? "") ?? 900
        let t0 = Date()
        while Date().timeIntervalSince(t0) < limit {
            let label = control(a).exists ? control(a).label : "-"
            if label.hasPrefix("Downloading: "), let n = percent(label) {
                if let last = seen.last, n < last {
                    fell = true
                }
                seen.append(n)
                if pausedAt != nil {
                    wentOn = true
                }
                if !shots.contains("169"), seen.count >= 3 {
                    shots.insert("169")
                    shot("step-169")
                    print("HWTIME 169 downloading=\(n) at=\(now)")
                }
                if wentOn, !shots.contains("170-on") {
                    shots.insert("170-on")
                    shot("step-170-going-on")
                    print("HWTIME 170 going-on=\(n) at=\(now)")
                }
            } else if label.hasPrefix("Paused at "), let n = percent(label) {
                if let last = seen.last, n < last {
                    fell = true
                }
                seen.append(n)
                pausedAt = pausedAt ?? n
                pausedLine = pausedLine || text(a, "hw.offline.line") == Self.pausedLine
                if !shots.contains("170-paused") {
                    shots.insert("170-paused")
                    shot("step-170-paused")
                    print("HWTIME 170 paused=\(n) at=\(now)")
                }
            } else if label == "Downloaded" {
                done = true
                break
            }
            usleep(500_000)
        }
        let left = text(a, "hw.offline.left") ?? "-"
        shot("step-170-downloaded")
        print("HWTIME 170 downloaded=\(done) left='\(left)' at=\(now)")
        let rose = (seen.max() ?? 0) > (seen.min() ?? 0)
        step("169", seen.count >= 3 && rose && !fell, "\(seen.count) readings, \(seen.min() ?? -1)% to \(seen.max() ?? -1)%, fell=\(fell)")
        step(
            "170",
            pausedAt != nil && pausedLine && wentOn && done && left == "7 days left" && !fell,
            "paused at \(pausedAt ?? -1)% (line \(pausedLine)), went on \(wentOn), downloaded \(done), '\(left)'"
        )
    }

    // MARK: step 171, nothing connected: line 4 and the second line

    func testQ171Unreachable() {
        let a = launch(["-hwUnreachable"], shelf: false)
        let line = a.staticTexts["hw.unreachable"].firstMatch
        _ = line.waitForExistence(timeout: 30)
        let first = line.exists ? line.label : "-"
        let except = a.buttons["hw.offline.except"].firstMatch
        _ = except.waitForExistence(timeout: 10)
        let second = except.exists ? except.label : "-"
        shot("step-171")
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let firstOK = first.hasPrefix("Can't reach the house. This is the shelf as of ")
            && first.hasSuffix(". Nothing plays until the house answers.")
        let secondOK = second == "Except what is on this \(device): 1 film."
        // a film that is not on the device: the first kept poster that is not the test film
        var greyed = false
        var other = "-"
        let posters = a.buttons.matching(identifier: "hw.kept.poster").allElementsBoundByIndex
        if let p = posters.first(where: { !$0.label.localizedCaseInsensitiveContains(Self.testFilm) }) {
            other = p.label
            p.tap()
            let play = a.buttons["Play"].firstMatch
            if play.waitForExistence(timeout: 15) {
                greyed = !play.isEnabled
                shot("step-171-other-page")
            }
            a.navigationBars.buttons.firstMatch.tap()
            sleep(2)
        }
        _ = except.waitForExistence(timeout: 10)
        except.tap()
        let list = a.navigationBars["Downloads"].firstMatch.waitForExistence(timeout: 10)
        let row = a.buttons["hw.offline.row"].firstMatch.waitForExistence(timeout: 5)
        shot("step-171-list")
        step(
            "171",
            firstOK && secondOK && greyed && list && row,
            "line 4 \(firstOK), second line '\(second)', Play greyed on another film's page \(greyed) ('\(other.prefix(24))'), the list \(list && row)"
        )
    }

    /// Nothing connected: line 4's second line, the list, the test film's row, its page.
    private func offlinePage(_ a: XCUIApplication) -> Bool {
        let except = a.buttons["hw.offline.except"].firstMatch
        guard except.waitForExistence(timeout: 30) else { return false }

        except.tap()
        let row = a.buttons["hw.offline.row"].firstMatch
        guard row.waitForExistence(timeout: 10) else { return false }

        row.tap()
        return a.buttons["Play"].firstMatch.waitForExistence(timeout: 15)
    }

    // MARK: step 172, the test film plays with nothing connected, its strongest words quiet

    func testQ172PlayOffline() {
        let a = launch(["-hwUnreachable"], shelf: false)
        guard offlinePage(a) else {
            shot("step-172")
            step("172", false, "the test film's page did not open with nothing connected")
            return
        }

        let play = a.buttons["Play"].firstMatch
        let enabled = play.isEnabled
        shot("step-172-page")
        print("HWTIME 172 play-tap at=\(now)")
        play.tap()
        let seconds = Double(env["HW_SECONDS"] ?? "") ?? 176
        sleep(4)
        shot("step-172-playing")
        let t0 = Date()
        while Date().timeIntervalSince(t0) < seconds - 4 {
            usleep(500_000)
        }
        closePlayer(a)
        step(
            "172",
            enabled,
            "Play on the page was \(enabled ? "on" : "greyed"); the picture and the quiets are read from the app's own lines"
        )
    }

    // MARK: step 173, the place kept and told to the house

    func testQ173Place() {
        var a = launch(["-hwUnreachable"], shelf: false)
        guard offlinePage(a) else {
            step("173", false, "the test film's page did not open with nothing connected")
            return
        }

        a.buttons["Play"].firstMatch.tap()
        sleep(UInt32(env["HW_STOP_AFTER"] ?? "") ?? 62)
        closePlayer(a)
        a.terminate()
        // the house answers again: Watch opened with nothing cut
        a = launch()
        let t0 = Date()
        print("HWTIME 173 opened at=\(now)")
        // the test film's poster under the row "Continue watching" (step 12's reading of the row)
        var there = false
        var row = false
        while Date().timeIntervalSince(t0) < 45 {
            if let head = a.staticTexts.allElementsBoundByIndex.first(where: { $0.label == "Continue watching" }) {
                row = true
                there = a.buttons.allElementsBoundByIndex.contains {
                    $0.frame.minY > head.frame.maxY && $0.frame.minY < head.frame.maxY + 400
                        && $0.label.localizedCaseInsensitiveContains(Self.testFilm)
                }
                if there {
                    break
                }
            }
            usleep(500_000)
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("HWTIME 173 continue-watching=\(there) row=\(row) ms=\(ms) at=\(now)")
        shot("step-173-shelf")
        guard openTestFilm(a) else {
            step("173", false, "the test film's page did not open")
            return
        }

        let label = (a.buttons["Play"].firstMatch.value as? String) ?? a.buttons["Play"].firstMatch.label
        print("HWTIME 173 play-label='\(label)' at=\(now)")
        shot("step-173-page")
        step("173", there && ms <= 30000 && label.hasPrefix("Resume from "), "in Continue watching \(there) after \(ms) ms; '\(label)'")
    }

    // MARK: the floor: a film past its end never plays and leaves the device at the next open

    func testQFloor() {
        let a = launch(["-hwUnreachable", "-hwOfflineEndPast"], shelf: false)
        let line = a.staticTexts["hw.unreachable"].firstMatch
        _ = line.waitForExistence(timeout: 30)
        sleep(3)
        let except = a.buttons["hw.offline.except"].firstMatch.exists
        shot("floor-unreachable")
        step(
            "floor",
            line.exists && !except,
            "line 4 \(line.exists); the second line \(except ? "SHOWN" : "gone"): the film past its end is not offered"
        )
    }

    // MARK: the pinned stand-in: no control on a film's page

    func testQPinned() {
        let a = launch()
        guard openTrip(a) else {
            shot("pinned")
            step("pinned", false, "A Trip to the Moon's page did not open")
            return
        }

        sleep(3)
        let c = control(a).exists
        let words = a.staticTexts
            .allElementsBoundByIndex
            .map(\.label)
            .filter { $0.localizedCaseInsensitiveContains("download") }
        shot("pinned")
        step("pinned", !c && words.isEmpty, "control \(c ? "SHOWN" : "none"), words naming a download: \(words.count)")
    }

    // MARK: the walk's end: every film off the trial device through its own control (the house told)

    func testQZRemoveAll() {
        let a = launch()
        var n = 0
        if openTestFilm(a), control(a).waitForExistence(timeout: 10), control(a).label != "Download" {
            control(a).tap()
            let choice = a.buttons["hw.offline.choice"].firstMatch
            if choice.waitForExistence(timeout: 5) {
                choice.tap()
                n += 1
            }
            sleep(2)
        }
        let after = control(a).exists ? control(a).label : "-"
        shot("removed")
        step("remove", after == "Download", "taken off: \(n); the control reads '\(after)'")
    }

    // MARK: - group R, the timer and renew (order 2026-11-21-0902-DBB) [via Engineer]

    //
    // Driven by tools/walk_dbb.sh, one test a step. The walk sets the end of the film downloaded last with the Debug
    // short clock (`-hwOfflineShortClock at=<epoch>`, HW_END), or counts a day as a minute (`minute`); the clock set back
    // is `-hwOfflineClockBack <seconds>`. Until the list's row in Media (order DBD) the list is opened by the Debug
    // `-hwOfflineList` at the first shelf. The family copy (step 180) is opened by its link (HW_FAMILY_ID on stdin).

    private static let ranOutLine = "Time ran out. The download was removed."
    private static let goneLine = "No longer on the house's shelf. It can't be renewed."

    private var endArg: [String] {
        guard let e = env["HW_END"], Double(e) != nil else { return [] }

        return ["-hwOfflineShortClock", "at=" + e]
    }

    private var endEpoch: Double {
        Double(env["HW_END"] ?? "") ?? 0
    }

    private func openFamily(_ a: XCUIApplication) -> Bool {
        guard let id = env["HW_FAMILY_ID"], id.count == 32, let url = URL(string: "hearthwatch://item/\(id)") else { return false }

        a.open(url)
        guard a.buttons["Play"].firstMatch.waitForExistence(timeout: 30) else { return false }

        sleep(1)
        return true
    }

    /// The list, opened by the walk's Debug aid at the first shelf.
    private func list(_ args: [String], shelf: Bool = true) -> XCUIApplication {
        let a = launch(args + ["-hwOfflineList"], shelf: shelf)
        _ = wait(40) {
            a.navigationBars["Downloads"].exists || a.staticTexts["hw.offline.total"].exists || a.staticTexts["hw.offline.empty"].exists
        }
        sleep(2)
        return a
    }

    private func row(_ a: XCUIApplication, _ title: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "identifier == 'hw.offline.row' AND label CONTAINS %@", title)).firstMatch
    }

    private func ranOutRow(_ a: XCUIApplication, _ title: String) -> XCUIElement {
        a.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'hw.offline.ranout' AND label CONTAINS %@", title))
            .firstMatch
    }

    /// The film's own words in the list: its row's label less its title (its size, its time left, the gone line).
    private func rowWords(_ a: XCUIApplication, _ title: String) -> String {
        let r = row(a, title)
        return r.exists ? r.label : "-"
    }

    /// "Renew" on the film's row: the one inside the row's frame.
    private func rowRenew(_ a: XCUIApplication, _ title: String) -> XCUIElement? {
        let r = row(a, title)
        guard r.exists else { return nil }

        return a.buttons
            .matching(identifier: "hw.offline.renew")
            .allElementsBoundByIndex
            .first { $0.frame.midY > r.frame.minY && $0.frame.midY < r.frame.maxY + 30 }
    }

    private func total(_ a: XCUIApplication) -> String {
        text(a, "hw.offline.total") ?? "-"
    }

    /// Back out of the list or a page: the bar's back button, or, where line 4's banner covers the bar, the tab
    /// bar (another tab, then Home).
    private func back(_ a: XCUIApplication) {
        let b = a.navigationBars.buttons.firstMatch
        if b.exists, b.isHittable {
            b.tap()
        } else {
            // the list is left by the tab bar: another tab, then Home again
            a.tabBars.buttons["Media"].firstMatch.tap()
            sleep(2)
            a.tabBars.buttons["Home"].firstMatch.tap()
        }
        sleep(2)
    }

    /// Download on the open page with the length named; waits for "Downloaded".
    private func download(_ a: XCUIApplication, _ length: String, _ tag: String) -> Bool {
        let c = control(a)
        guard c.waitForExistence(timeout: 10) else { return false }

        if c.label == "Downloaded" {
            print("HWTIME \(tag) already-downloaded at=\(now)")
            return true
        }
        c.tap()
        let pick = a.buttons.matching(NSPredicate(format: "identifier == 'hw.offline.length' AND label == %@", length)).firstMatch
        guard pick.waitForExistence(timeout: 5) else { return false }

        pick.tap()
        a.buttons["hw.offline.go"].firstMatch.tap()
        print("HWTIME \(tag) asked days='\(length)' at=\(now)")
        let limit = Double(env["HW_WAIT"] ?? "") ?? 1500
        let ok = wait(limit) { self.control(a).label == "Downloaded" }
        print("HWTIME \(tag) downloaded=\(ok) at=\(now)")
        return ok
    }

    /// Whole hours to the end, a part of an hour an hour (line 36).
    private func hoursTo(_ end: Double) -> Int {
        Int(((end - Date().timeIntervalSince1970) / 3600).rounded(.up))
    }

    private func clock(_ end: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        f.amSymbol = "AM"
        f.pmSymbol = "PM"
        return f.string(from: Date(timeIntervalSince1970: end))
    }

    /// The walk's helper: a film downloaded with the length named (HW_FILM trip|test|family, HW_DAYS).
    func testRDownload() {
        let a = launch()
        let film = env["HW_FILM"] ?? "test"
        let opened = film == "trip" ? openTrip(a) : film == "family" ? openFamily(a) : openTestFilm(a)
        guard opened else {
            step("dl-\(film)", false, "the page did not open")
            return
        }

        let ok = download(a, env["HW_DAYS"] ?? "7 days", "dl-\(film)")
        let left = text(a, "hw.offline.left") ?? "-"
        shot("dl-\(film)")
        step("dl-\(film)", ok, "'\(control(a).label)', '\(left)'")
    }

    // MARK: step 174: 30 days, on the page and the row

    func testR174ThirtyDays() {
        var a = launch()
        guard openTrip(a) else {
            shot("step-174")
            step("174", false, "A Trip to the Moon's page did not open")
            return
        }

        let ok = download(a, "30 days", "174")
        let page = text(a, "hw.offline.left") ?? "-"
        shot("step-174-page")
        a.terminate()
        a = list([])
        let words = rowWords(a, Self.trip)
        shot("step-174-list")
        step("174", ok && page == "30 days left" && words.contains("30 days left"), "page '\(page)'; row '\(words)'")
    }

    // MARK: step 175: n hours left, ending on tomorrow's date

    func testR175Hours() {
        var a = launch(endArg)
        guard openTestFilm(a) else {
            step("175", false, "the test film's page did not open")
            return
        }

        sleep(2)
        let page = text(a, "hw.offline.left") ?? "-"
        let n = hoursTo(endEpoch)
        shot("step-175-page")
        a.terminate()
        a = list(endArg)
        let words = rowWords(a, Self.testFilm)
        shot("step-175-list")
        let want = n == 1 ? "1 hour left" : "\(n) hours left"
        print("HWTIME 175 end=\(Int(endEpoch)) want='\(want)' page='\(page)' at=\(now)")
        step(
            "175",
            page == want && words.contains(want),
            "end in \(Int(endEpoch - Date().timeIntervalSince1970)) s; page '\(page)'; row '\(words)'"
        )
    }

    // MARK: step 176: Leaves today at, to the minute

    func testR176Today() {
        var a = launch(endArg)
        guard openTestFilm(a) else {
            step("176", false, "the test film's page did not open")
            return
        }

        sleep(2)
        let page = text(a, "hw.offline.left") ?? "-"
        shot("step-176-page")
        a.terminate()
        a = list(endArg)
        let words = rowWords(a, Self.testFilm)
        shot("step-176-list")
        let want = "Leaves today at " + clock(endEpoch)
        step("176", page == want && words.contains(want), "want '\(want)'; page '\(page)'; row '\(words)'")
    }

    // MARK: step 177: the time runs out with the list open

    func testR177RunOut() {
        var a = list(endArg)
        let before = total(a)
        let had = row(a, Self.testFilm).exists
        shot("step-177-before")
        print("HWTIME 177 before total='\(before)' row=\(had) end=\(Int(endEpoch)) at=\(now)")
        let seen = wait(max(endEpoch - Date().timeIntervalSince1970, 0) + 60) { self.ranOutRow(a, Self.testFilm).exists }
        let late = Date().timeIntervalSince1970 - endEpoch
        let after = total(a)
        let line = ranOutRow(a, Self.testFilm).exists ? ranOutRow(a, Self.testFilm).label : "-"
        let rowGone = !row(a, Self.testFilm).exists
        shot("step-177-ranout")
        print("HWTIME 177 ranout=\(seen) late_s=\(Int(late)) total='\(after)' at=\(now)")
        back(a)
        a.terminate()
        a = list([])
        let again = ranOutRow(a, Self.testFilm).exists
        shot("step-177-reopened")
        a.terminate()
        a = launch()
        let page = openTestFilm(a) ? control(a).label : "-"
        shot("step-177-page")
        step(
            "177",
            had && seen && late <= 30 && rowGone && line.contains(Self.ranOutLine) && after != before && !again && page == "Download",
            "row before \(had); line after \(Int(late)) s: '\(line)'; total '\(before)' then '\(after)'; reopened line \(again ? "SHOWN" : "gone"); page '\(page)'"
        )
    }

    // MARK: step 178: playing at its end, it plays to its end

    func testR178PlaysOn() {
        let a = launch(endArg)
        guard openTestFilm(a) else {
            step("178", false, "the test film's page did not open")
            return
        }

        let play = a.buttons["Play"].firstMatch
        let playLabel = (play.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? play.label
        print("HWTIME 178 play-tap end=\(Int(endEpoch)) label='\(playLabel)' at=\(now)")
        play.tap()
        let seconds = Double(env["HW_SECONDS"] ?? "") ?? 182
        let t0 = Date()
        var overLine = false
        var shotEnd = false
        var upPastEnd = false
        while Date().timeIntervalSince(t0) < seconds {
            if a.staticTexts["hw.offline.toast"].exists || a.staticTexts[Self.ranOutLine].exists {
                overLine = true
            }
            if !shotEnd, Date().timeIntervalSince1970 > endEpoch + 5 {
                shot("step-178-past-end")
                shotEnd = true
                upPastEnd = a.buttons["closePlayerButton"].exists || !a.buttons["Play"].exists
                print("HWTIME 178 past-end player=\(upPastEnd) at=\(now)")
            }
            // the player closes by itself at the film's end
            if shotEnd, a.buttons["Play"].exists, !a.buttons["closePlayerButton"].exists {
                print("HWTIME 178 player-closed-by-itself at=\(now)")
                break
            }
            usleep(1_000_000)
        }
        let playerUp = upPastEnd
        closePlayer(a)
        sleep(3)
        let page = control(a).exists ? control(a).label : "-"
        shot("step-178-page")
        a.terminate()
        let l = list([])
        let inList = row(l, Self.testFilm).exists
        shot("step-178-list")
        step(
            "178",
            !overLine && playerUp && page == "Download" && !inList,
            "Play read '\(playLabel)'; the player up 5 s past the timer's end \(playerUp); a line over it \(overLine); page '\(page)'; in the list \(inList)"
        )
    }

    // MARK: step 179: Renew, one tap

    func testR179Renew() {
        var a = list(endArg)
        // Renew shows once the house answers (line 38)
        _ = wait(60) { self.rowRenew(a, Self.testFilm) != nil }
        let before = rowWords(a, Self.testFilm)
        guard let renew = rowRenew(a, Self.testFilm) else {
            shot("step-179")
            step("179", false, "no Renew on the row; row '\(before)'")
            return
        }

        shot("step-179-before")
        renew.tap()
        print("HWTIME 179 renew-tap at=\(now)")
        var toast = "-"
        _ = wait(10) {
            toast = self.text(a, "hw.offline.toast") ?? "-"
            return toast == "Renewed. 7 days left."
        }
        let asked = a.alerts.firstMatch.exists || a.sheets.firstMatch.exists
        sleep(1)
        let after = rowWords(a, Self.testFilm)
        shot("step-179-after")
        a.terminate()
        a = launch()
        let page = openTestFilm(a) ? (text(a, "hw.offline.left") ?? "-") : "-"
        shot("step-179-page")
        step(
            "179",
            before.contains("hours left") && toast == "Renewed. 7 days left." && !asked && after
                .contains("7 days left") && page == "7 days left",
            "row before '\(before)'; '\(toast)'; asked \(asked); row after '\(after)'; page '\(page)'"
        )
    }

    // MARK: step 180: gone from the house's shelf

    func testR180Gone() {
        let a = list([])
        let title = Self.testFilm + " (family)"
        _ = wait(30) { self.rowWords(a, title).contains(Self.goneLine) }
        let words = rowWords(a, title)
        let renew = rowRenew(a, title) != nil
        shot("step-180-list")
        let r = row(a, title)
        guard r.exists else {
            step("180", false, "no row for the family copy")
            return
        }

        r.tap()
        let play = a.buttons["Play"].firstMatch
        _ = play.waitForExistence(timeout: 20)
        let gonePage = text(a, "hw.offline.gone") ?? "-"
        let enabled = play.isEnabled
        shot("step-180-page")
        play.tap()
        print("HWTIME 180 play-tap at=\(now)")
        sleep(10)
        shot("step-180-playing")
        let playing = a.buttons["closePlayerButton"].exists || !a.buttons["Play"].exists
        closePlayer(a)
        step(
            "180",
            words.contains(Self.goneLine) && !renew && gonePage == Self.goneLine && enabled && playing,
            "row '\(words)'; Renew on it \(renew); page '\(gonePage)'; Play \(enabled ? "on" : "greyed"); playing \(playing)"
        )
    }

    // MARK: step 181: the clock set back buys no time

    func testR181ClockBack() {
        var a = list(endArg + ["-hwUnreachable"], shelf: false)
        let first = rowWords(a, Self.testFilm)
        shot("step-181-before")
        print("HWTIME 181 before='\(first)' at=\(now)")
        a.terminate()
        let back = env["HW_BACK"] ?? "86400"
        a = list(endArg + ["-hwUnreachable", "-hwOfflineClockBack", back], shelf: false)
        let second = rowWords(a, Self.testFilm)
        shot("step-181-set-back")
        print("HWTIME 181 set-back='\(second)' at=\(now)")
        var most = second
        let gone = wait(max(endEpoch - Date().timeIntervalSince1970, 0) + 60) {
            let w = self.rowWords(a, Self.testFilm)
            if w != "-" {
                most = w
            }
            return self.ranOutRow(a, Self.testFilm).exists && !self.row(a, Self.testFilm).exists
        }
        let late = Date().timeIntervalSince1970 - endEpoch
        shot("step-181-removed")
        let leftOf: (String) -> String = { w in
            w.components(separatedBy: ", ").first { $0.hasSuffix(" left") || $0.hasPrefix("Leaves today at ") } ?? w
        }
        step(
            "181",
            first != "-" && leftOf(second) == leftOf(first) && gone && late <= 30,
            "before '\(leftOf(first))'; set back '\(leftOf(second))'; last read '\(leftOf(most))'; removed \(gone) \(Int(late)) s after its end"
        )
    }

    // MARK: the order's lines: the short clock, a minute a day

    /// A 2 day film left alone on its page with the app open: its time left in line 36's words to its end, then gone.
    func testRMinuteCountdown() {
        let a = launch(["-hwOfflineShortClock", "minute"])
        guard openTestFilm(a), download(a, "2 days", "minute") else {
            shot("minute")
            step("minute", false, "the test film did not come down")
            return
        }

        let t0 = Date()
        var seen: [String] = []
        var last = ""
        var kinds: Set<String> = []
        while Date().timeIntervalSince(t0) < 200 {
            let c = control(a).exists ? control(a).label : "-"
            let w = text(a, "hw.offline.left") ?? "-"
            if c == "Download" {
                break
            }
            if w != last, w != "-" {
                seen.append(w)
                print("HWTIME minute left='\(w)' s=\(Int(Date().timeIntervalSince(t0))) at=\(now)")
                last = w
                let kind = w.hasSuffix("days left") ? "days" : w.hasSuffix("hours left") ? "hours" : "today"
                if !kinds.contains(kind) {
                    kinds.insert(kind)
                    shot("minute-\(kind)")
                }
            }
            usleep(250_000)
        }
        let s = Date().timeIntervalSince(t0)
        let after = control(a).exists ? control(a).label : "-"
        shot("minute-gone")
        print("HWTIME minute gone s=\(Int(s)) control='\(after)' at=\(now)")
        // line 36's order: days, then hours (a film ending just before midnight has almost none), then "Leaves today at"
        let phase: (String)
            -> Int = {
                $0.hasSuffix("days left") ? 0 : $0.hasSuffix("hours left") || $0 == "1 hour left" ? 1 : $0
                    .hasPrefix("Leaves today at ") ? 2 : 9
            }
        let phases = seen.map(phase)
        step(
            "minute",
            seen.first == "2 days left" && seen.count >= 2 && !phases.contains(9) && phases == phases.sorted()
                && after == "Download" && s <= 150,
            "\(seen.count) readings: \(seen.joined(separator: " > ")); '\(after)' \(Int(s)) s after Downloaded"
        )
    }

    /// Part one of the app closed across the end: a 2 day film on the short clock, then the app is closed.
    func testRClosedA() {
        let a = launch(["-hwOfflineShortClock", "minute"])
        let ok = openTestFilm(a) && download(a, "2 days", "closed")
        shot("closed-downloaded")
        step("closed-a", ok, "'\(control(a).label)' '\(text(a, "hw.offline.left") ?? "-")'; the app is closed now")
    }

    /// Part two: opened past the end with both house names cut off: the film is gone, and line 37's line shows once.
    func testRClosedB() {
        var a = list(["-hwOfflineShortClock", "minute"], shelf: false)
        let line = ranOutRow(a, Self.testFilm).exists ? ranOutRow(a, Self.testFilm).label : "-"
        let film = row(a, Self.testFilm).exists
        shot("closed-opened")
        back(a)
        XCUIDevice.shared.press(.home) // Watch closed, as a person closes it
        sleep(3)
        a.terminate()
        a = list(["-hwOfflineShortClock", "minute"], shelf: false)
        let again = ranOutRow(a, Self.testFilm).exists
        shot("closed-reopened")
        step(
            "closed-b",
            line.contains(Self.ranOutLine) && !film && !again,
            "line '\(line)'; the film's row \(film ? "SHOWN" : "gone"); the line on reopening \(again ? "SHOWN" : "gone")"
        )
    }

    /// The walk's end: every film off the trial device through its own control (the house told), each page opened from
    /// the list (a film gone from the house's shelf has no page by its link).
    func testRZRemoveAll() {
        let a = list([])
        var n = 0
        // order DBD: the row's own "Remove download" first (a film gone from the shelf too), then the page's control
        for _ in 0 ..< 5 {
            let rm = a.buttons.matching(identifier: "hw.offline.remove").firstMatch
            guard rm.exists else { break }

            rm.tap()
            n += 1
            sleep(2)
        }
        for _ in 0 ..< 5 {
            let r = a.buttons.matching(identifier: "hw.offline.row").firstMatch
            guard r.exists else { break }

            r.tap()
            guard control(a).waitForExistence(timeout: 15) else { break }

            if control(a).label != "Download" {
                control(a).tap()
                let choice = a.buttons["hw.offline.choice"].firstMatch
                if choice.waitForExistence(timeout: 5) {
                    choice.tap()
                    n += 1
                }
                sleep(2)
            }
            back(a)
            sleep(2)
        }
        let left = a.buttons.matching(identifier: "hw.offline.row").count
        shot("removed")
        step("remove", left == 0, "taken off: \(n); rows left: \(left)")
    }

    // MARK: - group S, the list, Family mode and the pinned stand-in (order 2026-11-21-0902-DBD) [via Engineer]

    //
    // Driven by tools/walk_dbd.sh, one test a step, as the trial person `walk` Unfiltered on the trial PIN and, for
    // steps 188 and 189, as the pinned stand-in on "CGJ Second". The list is reached the way the script says: Media,
    // then the row "Downloads" (no Debug aid). Nothing connected is the Debug -hwUnreachable (step 7's stand-in).

    private static let family = "Family: up to PG"
    private static let emptyLine = "Nothing downloaded. Download a film from its page."

    /// Media, then the row "Downloads"; true when the list is open.
    private func openDownloads(_ a: XCUIApplication) -> Bool {
        let media = a.tabBars.buttons["Media"].firstMatch
        guard media.waitForExistence(timeout: 10) else { return false }

        media.tap()
        let r = mediaRow(a, "Downloads")
        guard r.waitForExistence(timeout: 15) else { return false }

        r.tap()
        return wait(15) {
            a.staticTexts["hw.offline.total"].exists || a.staticTexts["hw.offline.empty"].exists
        }
    }

    private func mediaRow(_ a: XCUIApplication, _ name: String) -> XCUIElement {
        a.buttons.matching(NSPredicate(format: "label ==[c] %@", name)).firstMatch
    }

    /// The rows of Media in reading order (top to bottom, then left to right), by their labels.
    private func mediaOrder(_ a: XCUIApplication) -> [String] {
        let names = ["Favorites", "Movies", "Shows", "Live TV", "Downloads"]
        return names
            .compactMap { n -> (String, CGRect)? in
                let e = mediaRow(a, n)
                return e.exists ? (n, e.frame) : nil
            }
            .sorted { $0.1.minY == $1.1.minY ? $0.1.minX < $1.1.minX : $0.1.minY < $1.1.minY }
            .map(\.0)
    }

    /// Every text on screen naming the test film (its title), counted.
    private func testFilmNamed(_ a: XCUIApplication) -> Int {
        a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", Self.testFilm)).count
    }

    /// "<n> GB" in a line, in tenths.
    private func tenths(_ s: String) -> Int? {
        guard let r = s.range(of: "[0-9]+[.][0-9](?= GB)", options: .regularExpression) else { return nil }

        let p = s[r].split(separator: ".")
        return Int(p[0]).flatMap { w in Int(p[1]).map { w * 10 + $0 } }
    }

    /// The time left on a row in seconds at most (days and hours read up; "Leaves today" as less than a day).
    private func leftSeconds(_ s: String) -> Double? {
        if let r = s.range(of: "[0-9]+(?= days? left)", options: .regularExpression), let n = Double(s[r]) {
            return n * 86400
        }
        if let r = s.range(of: "[0-9]+(?= hours? left)", options: .regularExpression), let n = Double(s[r]) {
            return n * 3600
        }
        return s.contains("Leaves today at") ? 86400 - 1 : nil
    }

    private func toFamily(_ a: XCUIApplication) -> Bool {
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

    private func rowRemove(_ a: XCUIApplication, _ title: String) -> XCUIElement? {
        let r = row(a, title)
        guard r.exists else { return nil }

        return a.buttons
            .matching(identifier: "hw.offline.remove")
            .allElementsBoundByIndex
            .first { $0.frame.midY > r.frame.minY && $0.frame.midY < r.frame.maxY + 30 }
    }

    // MARK: step 182: Media, then Downloads: one row a film under "2 films, <n> GB"

    func testS182List() {
        let a = launch()
        guard openDownloads(a) else {
            shot("step-182")
            step("182", false, "Media's row 'Downloads' did not open the list (Media: \(mediaOrder(a)))")
            return
        }

        _ = wait(10) { self.row(a, Self.trip).exists && self.row(a, Self.testFilm).exists }
        let t = total(a)
        let trip = rowWords(a, Self.trip)
        let test = rowWords(a, Self.testFilm)
        let sum = (tenths(trip) ?? -100) + (tenths(test) ?? -100)
        print("HWTIME 182 trip='\(trip)' test='\(test)' total='\(t)' at=\(now)")
        shot("step-182-list")
        back(a)
        let order = mediaOrder(a)
        shot("step-182-media")
        let after = order.firstIndex(of: "Downloads").map { i in
            ["Movies", "Shows", "Live TV"].allSatisfy { (order.firstIndex(of: $0) ?? -1) < i }
        } ?? false
        step(
            "182",
            t.hasPrefix("2 films, ") && tenths(t) == sum && trip.contains("left") && test.contains("left") && after,
            "Media \(order); total '\(t)'; rows '\(trip)' and '\(test)'; the rows' sizes added \(sum) tenths"
        )
    }

    // MARK: step 183: Up to PG: one row, A Trip to the Moon

    func testS183Family() {
        let a = launch()
        guard toFamily(a) else {
            shot("step-183")
            step("183", false, "the pill did not read '\(Self.family)' ('\(pill(a).label)')")
            return
        }

        let shelfNamed = testFilmNamed(a)
        shot("step-183-shelf")
        var seen = 0
        guard openDownloads(a) else {
            shot("step-183")
            step("183", false, "the list did not open")
            return
        }

        // every 0.2 s for 12 s: the test film's title, and the house's answer bringing A Trip to the Moon
        let end = Date().addingTimeInterval(12)
        var tripAt: Double?
        let start = Date()
        while Date() < end {
            seen += testFilmNamed(a)
            if tripAt == nil, row(a, Self.trip).exists {
                tripAt = Date().timeIntervalSince(start)
            }
            usleep(200_000)
        }
        let t = total(a)
        let trip = rowWords(a, Self.trip)
        let lines = a.staticTexts.allElementsBoundByIndex.map(\.label)
        shot("step-183-list")
        // no Play by the test film's link
        let linkPlay: Bool
        if let id = env["HW_TFILM_ID"], id.count == 32, let url = URL(string: "hearthwatch://item/\(id)") {
            a.open(url)
            sleep(8)
            linkPlay = a.buttons["Play"].exists
            seen += testFilmNamed(a)
            shot("step-183-link")
        } else {
            linkPlay = true
        }
        step(
            "183",
            shelfNamed == 0 && seen == 0 && trip != "-" && t == "1 film, " + (tenths(trip).map { "\($0 / 10).\($0 % 10) GB" } ?? "?")
                && !linkPlay,
            "total '\(t)'; row '\(trip)' (in \(tripAt.map { String(format: "%.1f", $0) } ?? "-") s); the test film named on the shelf \(shelfNamed), in the list \(seen); Play by its link \(linkPlay ? "SHOWN" : "none"); lines \(lines)"
        )
    }

    // MARK: step 184: Family, nothing connected: the second line counts 1, the list as in step 183

    func testS184Offline() {
        let a = XCUIApplication()
        a.launchArguments = ["-hwUnreachable"]
        a.launch()
        var seen = 0
        let line = a.staticTexts["hw.unreachable"].firstMatch
        let end = Date().addingTimeInterval(30)
        while Date() < end, !(line.exists && a.buttons["hw.offline.except"].exists) {
            seen += testFilmNamed(a)
            usleep(200_000)
        }
        sleep(2)
        seen += testFilmNamed(a)
        let except = a.buttons["hw.offline.except"].firstMatch
        let words = except.exists ? except.label : "-"
        shot("step-184-home")
        guard except.exists else {
            step("184", false, "line 4 \(line.exists); no second line")
            return
        }

        except.tap()
        _ = wait(10) { a.staticTexts["hw.offline.total"].exists }
        for _ in 0 ..< 15 {
            seen += testFilmNamed(a)
            usleep(200_000)
        }
        let t = total(a)
        let trip = rowWords(a, Self.trip)
        shot("step-184-list")
        step(
            "184",
            line.exists && words == "Except what is on this iPhone: 1 film." && t.hasPrefix("1 film, ") && trip != "-" && seen == 0,
            "second line '\(words)'; total '\(t)'; row '\(trip)'; the test film named \(seen) times"
        )
    }

    // MARK: step 185: back to Unfiltered on the trial PIN: the test film's row is back

    func testS185Unfiltered() {
        let a = launch()
        if !waitPill(a, Self.untilFive, 5) {
            guard let pin = env["HW_PIN"], pin.count == 4 else {
                step("185", false, "no trial PIN handed to the test")
                return
            }

            pill(a).tap()
            let r = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
            guard r.waitForExistence(timeout: 10) else {
                step("185", false, "the picker did not open")
                return
            }

            r.tap()
            _ = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
            for d in pin {
                a.buttons["hw.pad.\(d)"].firstMatch.tap()
            }
        }
        guard waitPill(a, Self.untilFive, 20), openDownloads(a) else {
            shot("step-185")
            step("185", false, "pill '\(pill(a).label)'; the list did not open")
            return
        }

        _ = wait(10) { self.row(a, Self.testFilm).exists }
        let t = total(a)
        let test = rowWords(a, Self.testFilm)
        let before = Double(env["HW_LEFT_BEFORE"] ?? "") ?? 0
        let left = leftSeconds(test) ?? .infinity
        shot("step-185")
        step(
            "185",
            t.hasPrefix("2 films, ") && test != "-" && left <= before,
            "total '\(t)'; row '\(test)'; time left at most \(Int(left)) s, before step 183 \(Int(before)) s"
        )
    }

    /// The walk's reading before step 183: the test film's time left on its row, in seconds at most.
    func testSLeftBefore() {
        let a = launch()
        guard openDownloads(a) else {
            step("left", false, "the list did not open")
            return
        }

        _ = wait(10) { self.row(a, Self.testFilm).exists }
        let w = rowWords(a, Self.testFilm)
        print("HWTIME left-before seconds=\(Int(leftSeconds(w) ?? 0)) words='\(w)'")
        step("left", leftSeconds(w) != nil, "'\(w)'")
    }

    // MARK: step 186: "Remove download" on A Trip to the Moon's row

    func testS186Remove() {
        var a = launch()
        guard openDownloads(a), wait(10, { self.row(a, Self.trip).exists }), let rm = rowRemove(a, Self.trip) else {
            shot("step-186")
            step("186", false, "the list or the row's Remove download was not there")
            return
        }

        let size = tenths(rowWords(a, Self.trip))
        rm.tap()
        let t0 = Date()
        let toast = a.staticTexts["hw.offline.toast"].firstMatch
        _ = toast.waitForExistence(timeout: 2)
        let words = toast.exists ? toast.label : "-"
        let asked = a.sheets.count + a.alerts.count
        shot("step-186-toast")
        _ = wait(8) { !toast.exists }
        let shownFor = Date().timeIntervalSince(t0)
        let t = total(a)
        let rowGone = !row(a, Self.trip).exists
        shot("step-186-list")
        a.terminate()
        a = launch()
        let page = openTrip(a) && control(a).waitForExistence(timeout: 10) ? control(a).label : "-"
        shot("step-186-page")
        step(
            "186",
            words == "Removed. " + (size.map { "\($0 / 10).\($0 % 10) GB" } ?? "?") + " freed." && asked == 0 && rowGone
                && t.hasPrefix("1 film, ") && shownFor > 2.5 && shownFor < 5 && page == "Download",
            "line '\(words)' for \(String(format: "%.1f", shownFor)) s; questions \(asked); row \(rowGone ? "gone" : "SHOWN"); total '\(t)'; the page's control '\(page)'"
        )
    }

    // MARK: step 187: the last film off: "Nothing downloaded. Download a film from its page."

    func testS187Last() {
        let a = launch()
        guard openDownloads(a), wait(10, { self.row(a, Self.testFilm).exists }), let rm = rowRemove(a, Self.testFilm) else {
            shot("step-187")
            step("187", false, "the list or the row's Remove download was not there")
            return
        }

        rm.tap()
        let empty = a.staticTexts["hw.offline.empty"].firstMatch
        _ = empty.waitForExistence(timeout: 5)
        let words = empty.exists ? empty.label : "-"
        let t = a.staticTexts["hw.offline.total"].exists
        shot("step-187-list")
        back(a)
        let rowStill = mediaRow(a, "Downloads").waitForExistence(timeout: 10)
        shot("step-187-media")
        step(
            "187",
            words == Self.emptyLine && !t && rowStill,
            "'\(words)'; total \(t ? "SHOWN" : "none"); the row 'Downloads' in Media \(rowStill ? "there" : "GONE")"
        )
    }

    // MARK: steps 188 and 189: the pinned stand-in: no Download, no Downloads; the house refuses its ask

    private func pinnedScreens(_ a: XCUIApplication, _ n: String) -> (ok: Bool, detail: String) {
        guard openTrip(a) else { return (false, "A Trip to the Moon's page did not open") }

        sleep(3)
        let c = control(a).exists
        let pageWords = a.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.localizedCaseInsensitiveContains("download") }
        shot("step-\(n)-page")
        let media = a.tabBars.buttons["Media"].firstMatch
        media.tap()
        _ = mediaRow(a, "Movies").waitForExistence(timeout: 15)
        sleep(2)
        let row = mediaRow(a, "Downloads").exists
        let mediaWords = a.descendants(matching: .any)
            .allElementsBoundByIndex
            .map(\.label)
            .filter { $0.localizedCaseInsensitiveContains("download") }
        shot("step-\(n)-media")
        return (
            !c && pageWords.isEmpty && !row && mediaWords.isEmpty,
            "page: control \(c ? "SHOWN" : "none"), words naming a download \(pageWords.count); Media \(mediaOrder(a)), row 'Downloads' \(row ? "SHOWN" : "none"), words naming a download \(mediaWords.count)"
        )
    }

    func testS188Pinned() {
        let a = launch()
        let r = pinnedScreens(a, "188")
        step("188", r.ok, r.detail)
    }

    func testS189PinnedAsk() {
        let a = launch(["-hwOfflineAskPinned"])
        let r = pinnedScreens(a, "189")
        step("189", r.ok, r.detail + " (the house's answer to the ask is read from the app's log by the walk)")
    }
}

// MARK: - order 2026-11-22-0639-DKB [via Engineer]: walk DJY's steps 172 and 173 as the script's person

extension HearthOfflineTests {

    private func dkbEl(_ a: XCUIApplication, _ id: String) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func dkbTitle() -> String {
        (env["HW_FILM"] ?? "test") == "trip" ? "A Trip to the Moon" : "Hearth Watch test film"
    }

    /// Step 172's move, the house answering: gear, House, Filters, Language to the choice named (HW_CHOICE, Some), the
    /// app closed straight after the row reads it.
    func testDKBMove() {
        let a = launch(env["HW_STALE"] == "1" ? ["-hwOfflineStaleFilter"] : [])
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 20) else { step("172", false, "no gear")
            return
        }

        gear.tap()
        guard dkbEl(a, "hw.settings.house").waitForExistence(timeout: 15) else { step("172", false, "no House")
            return
        }

        dkbEl(a, "hw.settings.house").tap()
        guard dkbEl(a, "hw.house.filters").waitForExistence(timeout: 20) else { step("172", false, "no Filters")
            return
        }

        dkbEl(a, "hw.house.filters").tap()
        guard dkbEl(a, "hw.filters.row.language").waitForExistence(timeout: 20) else { step("172", false, "page")
            return
        }

        let want = env["HW_CHOICE"] ?? "Some"
        dkbEl(a, "hw.filters.row.language").tap()
        _ = wait(10) { self.dkbEl(a, "hw.filters.sheet.title").exists }
        sleep(1)
        for i in 0 ..< 5 where dkbEl(a, "hw.filters.choice.name.\(i)").label == want {
            dkbEl(a, "hw.filters.choice.\(i)").tap()
            break
        }
        let t0 = Date()
        let moved = wait(10) { self.dkbEl(a, "hw.filters.pos.language").label == want }
        print("HWTIME 172 moved=\(moved) to='\(want)' ms=\(Int(Date().timeIntervalSince(t0) * 1000)) at=\(now)")
        shot("step-172-moved")
        a.terminate()
        print("HWTIME 172 closed at=\(now)")
        step("172-move", moved, "Language read '\(want)' and the app was closed at once")
    }

    /// With nothing connected: the list, then the film named (HW_FILM) by its row, Play for HW_SECONDS. The rows' and
    /// the page's dated line are read on the way (HWTIME cleaned).
    func testDKBPlayOffline() {
        let a = launch(["-hwUnreachable"], shelf: false)
        let except = a.buttons["hw.offline.except"].firstMatch
        guard except.waitForExistence(timeout: 30) else { step("172", false, "no second line")
            return
        }

        except.tap()
        let r = row(a, dkbTitle())
        guard r.waitForExistence(timeout: 10) else { step("172", false, "no row")
            return
        }

        let rowLines = a.descendants(matching: .any).matching(identifier: "hw.offline.row.cleaned").allElementsBoundByIndex.map(\.label)
        print("HWTIME cleaned-rows=\(rowLines.count) row-label='\(r.label)' lines='\(rowLines.joined(separator: " | "))'")
        shot("step-172-list-\(env["HW_TAG"] ?? "a")")
        r.tap()
        let play = a.buttons["Play"].firstMatch
        guard play.waitForExistence(timeout: 15) else { step("172", false, "the page did not open")
            return
        }

        let pageLine = dkbEl(a, "hw.offline.cleaned")
        print("HWTIME cleaned-page=\(pageLine.exists) '\(pageLine.exists ? pageLine.label : "")'")
        shot("step-172-page-\(env["HW_TAG"] ?? "a")")
        guard (env["HW_SECONDS"] ?? "") != "0" else { return }

        print("HWTIME 172 play-tap at=\(now)")
        play.tap()
        sleep(4)
        shot("step-172-playing-\(env["HW_TAG"] ?? "a")")
        let seconds = Double(env["HW_SECONDS"] ?? "") ?? 60
        let t0 = Date()
        while Date().timeIntervalSince(t0) < seconds - 4 {
            usleep(500_000)
        }
        closePlayer(a)
        step("172", true, "played from the device; the quiets are read from the app's own lines")
    }

    /// Step 173 for the film named (HW_FILM): stopped after HW_STOP_AFTER s with nothing connected, then Watch opened
    /// with the house answering: Continue watching, then the film's page.
    func testDKBPlace() {
        var a = launch(["-hwUnreachable"], shelf: false)
        let except = a.buttons["hw.offline.except"].firstMatch
        guard except.waitForExistence(timeout: 30) else { step("173", false, "no second line")
            return
        }

        except.tap()
        let r = row(a, dkbTitle())
        guard r.waitForExistence(timeout: 10) else { step("173", false, "no row")
            return
        }

        r.tap()
        guard a.buttons["Play"].firstMatch.waitForExistence(timeout: 15) else { step("173", false, "no page")
            return
        }

        a.buttons["Play"].firstMatch.tap()
        sleep(UInt32(env["HW_STOP_AFTER"] ?? "") ?? 36)
        closePlayer(a)
        print("HWTIME 173 stopped at=\(now)")
        shot("step-173-stopped-\(env["HW_FILM"] ?? "test")")
        a.terminate()
        a = launch()
        let t0 = Date()
        print("HWTIME 173 opened at=\(now)")
        var there = false
        var bar = false
        while Date().timeIntervalSince(t0) < 45 {
            if let head = a.staticTexts.allElementsBoundByIndex.first(where: { $0.label == "Continue watching" }) {
                let hit = a.buttons.allElementsBoundByIndex.first {
                    $0.frame.minY > head.frame.maxY && $0.frame.minY < head.frame.maxY + 400
                        && $0.label.localizedCaseInsensitiveContains(self.dkbTitle())
                }
                if let hit {
                    there = true
                    bar = hit.descendants(matching: .progressIndicator).count > 0
                    break
                }
            }
            usleep(500_000)
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        print("HWTIME 173 continue-watching=\(there) bar=\(bar) ms=\(ms) at=\(now)")
        shot("step-173-shelf-\(env["HW_FILM"] ?? "test")")
        let opened = (env["HW_FILM"] ?? "test") == "trip" ? openTrip(a) : openTestFilm(a)
        guard opened else { step("173", false, "the film's page did not open")
            return
        }

        let label = (a.buttons["Play"].firstMatch.value as? String) ?? a.buttons["Play"].firstMatch.label
        print("HWTIME 173 play-label='\(label)' at=\(now)")
        shot("step-173-page-\(env["HW_FILM"] ?? "test")")
        step("173", there && ms <= 30000 && label.hasPrefix("Resume from "), "in Continue watching \(there) after \(ms) ms; '\(label)'")
    }
}
