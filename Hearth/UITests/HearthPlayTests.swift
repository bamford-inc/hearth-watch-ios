//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthPlayTests.swift: walk steps 10 to 16 of USER-SCRIPT.md section 5c, group B play, and the first
// hour's one-minute play (order 2026-11-15-1914-CGJ, W7) [via Ultra]. Ours, MPL-2.0. Driven by tools/walk_cgj.sh as the
// trial person `walk` on admin-marked trial simulators at the office (away from the house). Lines the walk reads: HWSTEP,
// HWTIME. The app's own counters are its Debug HWPLAY log lines, read by the walk from the simulator's log.
// Order IBK [via Engineer]: testIBKPictures, the shelf, a series and the scrub bar shot for build 48's pictures.
//

import ObjectiveC
import XCTest

final class HearthPlayTests: XCTestCase {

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
        continueAfterFailure = false
        _ = Self.skipQuiescence
    }

    // MARK: helpers

    private var film: String {
        env["HW_FILM"] ?? "A Trip to the Moon"
    }

    private static let ready = "Getting it ready."
    private static let slow = "Slow signal. Lowering the picture to keep it playing."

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

    private func openFilm(_ a: XCUIApplication) -> XCUIElement {
        let poster = livePoster(a)
        XCTAssertTrue(poster.waitForExistence(timeout: 30), "no poster of \(film) on the shelf")
        poster.tap()
        let play = a.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 30), "the film's page did not open")
        sleep(2)
        return play
    }

    private func line(_ a: XCUIApplication) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: "hw.play.line").firstMatch
    }

    /// Waits for the getting-ready line to go (the picture moved); ms from `t0`, or nil.
    private func waitMoved(_ a: XCUIApplication, from t0: Date, timeout: TimeInterval = 90) -> Int? {
        // one query, never a label read on an element that may have gone (the line can go between two reads)
        let l = a.descendants(matching: .any)
            .matching(NSPredicate(
                format: "identifier == 'hw.play.line' AND (label == %@ OR label BEGINSWITH 'Still getting it ready')", Self.ready
            ))
            .firstMatch
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if !l.exists {
                return Int(Date().timeIntervalSince(t0) * 1000)
            }
            usleep(200_000)
        }
        return nil
    }

    private func showControls(_ a: XCUIApplication) {
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
    }

    /// Pause, then close the player, like a person: a tap on hidden controls only shows them, so each is tapped
    /// until it took (Pause becomes Play; the player gives way to the film's page).
    private func pauseAndClose(_ a: XCUIApplication) {
        for _ in 0 ..< 5 {
            let pause = a.buttons["pause.fill"]
            guard pause.exists else { break }

            pause.tap()
            sleep(1)
        }
        for _ in 0 ..< 6 {
            let close = a.buttons["closePlayerButton"]
            guard close.exists else { break }

            close.tap()
            sleep(2)
        }
        print("HWTIME player-closed=\(!a.buttons["closePlayerButton"].exists)")
        sleep(2)
    }

    private func back(_ a: XCUIApplication) {
        let b = a.navigationBars.buttons.element(boundBy: 0)
        if b.exists {
            b.tap()
        }
        sleep(1)
    }

    // MARK: the first hour (before anything is built)

    /// The app as it stands: one minute of the film, away, on the simulator.
    func testB0FirstHourOneMinute() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        openFilm(a).tap()
        sleep(10)
        shot("first-hour-10s")
        sleep(50)
        shot("first-hour-60s")
        showControls(a)
        let texts = a.staticTexts.allElementsBoundByIndex.map(\.label).filter {
            $0.range(of: "^-?[0-9]{1,2}:[0-9]{2}(:[0-9]{2})?$", options: .regularExpression) != nil
        }
        print("HWTIME first-hour times=\(texts.joined(separator: ","))")
        shot("first-hour-controls")
        pauseAndClose(a)
    }

    /// A look at the player's controls (how the walk finds Pause and Close).
    func testZPlayerTree() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        openFilm(a).tap()
        sleep(8)
        print("HWTIME tree-before \(a.buttons.allElementsBoundByIndex.map { "\($0.label)|\($0.identifier)|\($0.isHittable)" })")
        showControls(a)
        print("HWTIME tree-after \(a.buttons.allElementsBoundByIndex.map { "\($0.label)|\($0.identifier)|\($0.isHittable)" })")
        print("HWTIME tree-other \(a.otherElements.allElementsBoundByIndex.prefix(30).map { "\($0.label)|\($0.identifier)" })")
        shot("tree")
    }

    // MARK: order IBK: pictures asked with the person's token (build 48) [via Engineer]

    /// The home shelf, a film series (its tile on the home) and the player's scrub bar held mid-drag, each shot. The walk
    /// reads the door's log for the run's picture requests; the simulator's screen is shot from the Mac during the hold.
    func testIBKPictures() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        sleep(8)
        print("HWTIME ibk shelf images=\(a.images.count)")
        shot("ibk-shelf")
        a.swipeUp()
        sleep(4)
        shot("ibk-shelf-down")
        a.swipeDown()
        sleep(1)

        // a film series' tile on the home's rows (order CLC): its label names its films
        let series = a.staticTexts.matching(NSPredicate(format: "label ENDSWITH[c] ' films'")).firstMatch
        if series.waitForExistence(timeout: 15) {
            series.tap()
            sleep(8)
            print("HWTIME ibk series images=\(a.images.count)")
            shot("ibk-series")
            a.swipeUp()
            sleep(4)
            shot("ibk-series-down")
            back(a)
            sleep(2)
        } else {
            print("HWTIME ibk series none-found")
        }

        openFilm(a).tap()
        let t0 = Date()
        _ = waitMoved(a, from: t0)
        sleep(6)
        showControls(a)
        let slider = a.sliders.firstMatch
        print("HWTIME ibk slider=\(slider.exists) sliders=\(a.sliders.count)")
        let from: XCUICoordinate
        let to: XCUICoordinate
        if slider.exists {
            from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            to = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        } else {
            let w = a.windows.firstMatch
            from = w.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.88))
            to = w.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.88))
        }
        // the Mac's watcher (ibk_scrubshots.sh) shoots the screen while the bar is held
        if let dir = env["HW_SHOTS"] {
            try? Data("go".utf8).write(to: URL(fileURLWithPath: dir).appendingPathComponent("ibk-scrub-go"))
        }
        print("HWTIME ibk scrub-hold-start \(Int(Date().timeIntervalSince1970))")
        from.press(forDuration: 0.4, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 8)
        print("HWTIME ibk scrub-hold-end \(Int(Date().timeIntervalSince1970))")
        shot("ibk-scrub-after")
        pauseAndClose(a)
        print("HWSTEP IBK PASS")
    }

    // MARK: step 10

    func testB10GettingReady() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let t0 = Date()
        play.tap()
        let l = a.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'hw.play.line' AND label == %@", Self.ready))
            .firstMatch
        var upMs: Int?
        while Date().timeIntervalSince(t0) < 5 {
            if l.exists {
                upMs = Int(Date().timeIntervalSince(t0) * 1000)
                break
            }
            usleep(100_000)
        }
        if upMs != nil {
            usleep(600_000) // past the line's fade-in
            shot("step-10")
        }
        let movedMs = waitMoved(a, from: t0)
        sleep(2)
        shot("step-10-moved")
        print("HWTIME step=10 line-up-ms=\(upMs ?? -1) gone-ms=\(movedMs ?? -1)")
        XCTAssertNotNil(upMs, "the getting-ready line did not show")
        XCTAssertLessThanOrEqual(upMs ?? 99999, 2000, "the line was not up within 2 s of the tap")
        XCTAssertNotNil(movedMs, "the line did not go")
        pauseAndClose(a)
        print("HWSTEP 10 PASS")
    }

    // MARK: steps 11 and 12

    private func continueRowFirst(_ a: XCUIApplication) -> (Bool, Bool, String) {
        // the rows' headers in order, top to bottom
        let heads = a.staticTexts
            .allElementsBoundByIndex
            .filter { ["Continue watching", "Recently Added", "Latest Movies", "Latest Shows", "Next Up"].contains($0.label) }
            .sorted { $0.frame.minY < $1.frame.minY }
        let firstRow = heads.first?.label == "Continue watching"
        // the first poster under that header
        var filmFirst = false
        var left = "-"
        if let head = heads.first, firstRow {
            let below = a.buttons
                .allElementsBoundByIndex
                .filter { $0.frame.minY > head.frame.maxY && $0.frame.minY < head.frame.maxY + 400 && !$0.label.isEmpty }
                .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            if let p = below.first {
                filmFirst = p.label.localizedCaseInsensitiveContains(film)
                // the card's own time left ("4m"), drawn on the card
                let f = p.frame
                left = a.staticTexts
                    .allElementsBoundByIndex
                    .first {
                        f.insetBy(dx: -4, dy: -4).contains($0.frame) && $0.label
                            .range(of: "^[0-9]+ ?(h|m|min)", options: .regularExpression) != nil
                    }?.label ?? p.label
            }
        }
        return (firstRow, filmFirst, left)
    }

    func testB11TwoMinutesPauseClose() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let t0 = Date()
        play.tap()
        XCTAssertNotNil(waitMoved(a, from: t0), "the picture did not move")
        sleep(120)
        pauseAndClose(a)
        back(a)
        sleep(3)
        a.swipeDown()
        sleep(4)
        let (firstRow, filmFirst, left) = continueRowFirst(a)
        shot("step-11")
        print("HWTIME step=11 continue-first=\(firstRow) film-first=\(filmFirst) card='\(left)'")
        XCTAssertTrue(firstRow && filmFirst, "the film is not first in Continue watching")
        print("HWSTEP 11 PASS")
    }

    func testB12ReopenContinueFirst() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        sleep(4)
        let (firstRow, filmFirst, left) = continueRowFirst(a)
        shot("step-12")
        let card = a.buttons
            .matching(NSPredicate(format: "label CONTAINS[c] %@", film))
            .allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }
            .first
        card?.tap()
        let opened = a.buttons["Play"].waitForExistence(timeout: 20)
        sleep(1)
        shot("step-12-page")
        let timeLeft = left.range(of: "[0-9]+ ?(h|m|min)", options: .regularExpression) != nil
        print("HWTIME step=12 continue-first=\(firstRow) film-first=\(filmFirst) time-left=\(timeLeft) card='\(left)' page=\(opened)")
        XCTAssertTrue(firstRow && filmFirst, "Continue watching is not first with the film first")
        XCTAssertTrue(timeLeft, "no time left on the card")
        XCTAssertTrue(opened, "a tap did not open the film's page")
        print("HWSTEP 12 PASS")
    }

    // MARK: step 13 (the second device)

    func testB13SecondDeviceResume() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let label = play.value as? String ?? ""
        let shown = a.staticTexts.allElementsBoundByIndex.map(\.label).first { $0.hasPrefix("Resume from ") } ?? label
        shot("step-13")
        print("HWTIME step=13 button='\(shown)'")
        XCTAssertTrue(shown.hasPrefix("Resume from "), "the button does not read Resume from")
    }

    // MARK: step 14, and the opening half of step 159 (order DFL: no line on opening Watch)

    /// Watches the opening from the launch for 15 s (the old line came about 7 s in and stood 3 s): no away line at any
    /// read, the shelf drawn, a shot inside the first three seconds after the launch returned.
    private func openingWithoutAwayLine(step: String) {
        let a = XCUIApplication()
        let t0 = Date()
        a.launch()
        let launched = Date()
        let launchMs = Int(launched.timeIntervalSince(t0) * 1000)
        let line = any(a, "identifier == 'hw.away' OR label CONTAINS[c] 'smaller picture' OR label BEGINSWITH[c] 'Away from home'")
        var lineMs: Int?
        var shelfMs: Int?
        var shotMs: Int?
        var reads = 0
        var late = false
        while Date().timeIntervalSince(launched) < 15 {
            let ms = Int(Date().timeIntervalSince(launched) * 1000)
            reads += 1
            if lineMs == nil, line.exists {
                lineMs = ms
            }
            if shelfMs == nil, a.tabBars.firstMatch.exists,
               livePoster(a).exists || any(a, "identifier == 'hw.kept.poster' OR identifier == 'hw.kept.tile'").exists
            {
                shelfMs = ms
                if ms < 2500, !line.exists {
                    shot("step-\(step)")
                    shotMs = Int(Date().timeIntervalSince(launched) * 1000)
                }
            }
            if !late, ms >= 7500 {
                shot("step-\(step)-late")
                late = true
            }
            usleep(100_000)
        }
        print(
            "HWTIME step=\(step) launch-ms=\(launchMs) shelf-ms=\(shelfMs ?? -1) shot-ms=\(shotMs ?? -1) away-line-ms=\(lineMs ?? -1) reads=\(reads) watched-s=15"
        )
        XCTAssertNil(lineMs, "a line about being away showed")
        XCTAssertNotNil(shelfMs, "the shelf did not draw")
        XCTAssertNotNil(shotMs, "no shot of the drawn shelf inside the first three seconds")
        XCTAssertLessThan(shotMs ?? 99999, 3000, "the shot is not inside the first three seconds")
        print("HWSTEP \(step) PASS")
    }

    func testB14NoAwayLine() {
        openingWithoutAwayLine(step: "14")
    }

    func testP159OpeningNoAwayLine() {
        openingWithoutAwayLine(step: "159-open")
    }

    /// Order DFT: Unfiltered on the trial PIN (HearthLiveTests' way) for a film above Family's level; nothing is typed
    /// without HW_PIN or when the pill already reads Unfiltered.
    private func unfilteredIfAsked(_ a: XCUIApplication) {
        guard let pin = env["HW_PIN"], pin.count == 4 else { return }

        let pill = a.buttons["hw.pill"].firstMatch
        guard pill.waitForExistence(timeout: 30) else {
            print("HWTIME unfiltered=false (no pill)")
            return
        }

        if !pill.label.hasPrefix("Unfiltered") {
            pill.tap()
            let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
            if row.waitForExistence(timeout: 10) {
                row.tap()
                if a.buttons["hw.pad.1"].waitForExistence(timeout: 10) {
                    for d in pin {
                        a.buttons["hw.pad.\(d)"].firstMatch.tap()
                    }
                }
            }
            let end = Date().addingTimeInterval(20)
            while Date() < end, !(pill.exists && pill.label.hasPrefix("Unfiltered")) {
                usleep(250_000)
            }
        }
        print("HWTIME unfiltered=\(pill.exists && pill.label.hasPrefix("Unfiltered"))")
    }

    // MARK: step 15

    func testB15TenMinutesAway() {
        let a = XCUIApplication()
        a.launch()
        unfilteredIfAsked(a) // order DFT: the highest-rate film sits above Family's level
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let t0 = Date()
        // the film may already hold a place: ten minutes from its start, by upstream's own "Play From beginning"
        play.press(forDuration: 1.5)
        let fromStart = a.buttons["Play From beginning"]
        if fromStart.waitForExistence(timeout: 4) {
            fromStart.tap()
        } else if play.exists {
            play.tap()
        }
        XCTAssertNotNil(waitMoved(a, from: t0), "the picture did not move")
        let l = line(a)
        var lines = 0
        let start = Date()
        while Date().timeIntervalSince(start) < Double(env["HW_MINUTES"].flatMap(Double.init) ?? 10) * 60 + 5 {
            if l.exists {
                lines += 1
            }
            sleep(5)
            if Int(Date().timeIntervalSince(start)) % 120 < 5 {
                shot("step-15-\(Int(Date().timeIntervalSince(start)) / 60)m")
            }
        }
        shot("step-15")
        pauseAndClose(a)
        print("HWTIME step=15 seconds=\(Int(Date().timeIntervalSince(start))) slow-lines-seen=\(lines)")
    }

    // MARK: step 16 (the walk script limits the connection from the Mac)

    func testB16SlowSignal() {
        let a = XCUIApplication()
        a.launch()
        XCTAssertTrue(waitForLiveShelf(a), "the shelf did not draw")
        let play = openFilm(a)
        let t0 = Date()
        play.tap()
        let l = line(a)
        var slowMs: Int?
        while Date().timeIntervalSince(t0) < 240 {
            if l.exists, l.label == Self.slow {
                slowMs = Int(Date().timeIntervalSince(t0) * 1000)
                usleep(600_000) // past the line's fade-in
                shot("step-16")
                break
            }
            usleep(250_000)
        }
        var goneMs: Int?
        let seen = Date()
        while slowMs != nil, Date().timeIntervalSince(seen) < 60 {
            if !l.exists || l.label != Self.slow {
                goneMs = Int(Date().timeIntervalSince(seen) * 1000)
                break
            }
            usleep(250_000)
        }
        sleep(20)
        shot("step-16-going-on")
        let floor = l.exists && l.label.hasPrefix("The signal is too slow")
        print("HWTIME step=16 slow-line-ms=\(slowMs ?? -1) slow-gone-after-ms=\(goneMs ?? -1) floor=\(floor)")
        XCTAssertNotNil(slowMs, "the slow-signal line did not show")
        pauseAndClose(a)
    }
}
