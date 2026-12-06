//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthFilterTests.swift: the walk of order 2026-11-16-1943-CJJ (F11, words at play: script
// section 5d group J, steps 79, 83 to 85, 87, 88, 90 to 92) [via Engineer]. Ours, MPL-2.0. Run by tools/walk_cjj.sh.
// Every play is the house's test film, whose twelve planted words are harmless and its own (order CJI); the caption is
// read through its accessibility label. The mute itself is read from the app's own HWFILTER lines by the walk script.
//
//   HW_TFILM_ID   the test film's id (handed on stdin by the walk, never printed)
//   HW_FFILM_ID   the Family copy's id (steps 91 and 92)
//   HW_CAPTIONS   text | picture: the caption the play chooses (the Debug argument -hwFilterCaptions)
//   HW_SHOTS, HW_TAG, HW_SHOT_LINES (lines shot when their caption shows), HW_BURST (seconds after Play: a-b)
//

import XCTest

final class HearthFilterTests: XCTestCase {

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

    // MARK: the test film's lines (order CJI's truth.json: harmless words of its own)

    private static let lines: [(n: Int, word: String, text: String)] = [
        (1, "trombone", "Grandpa keeps his old trombone in the hall closet."),
        (2, "teacup", "Please hand me the teacup before we sit down."),
        (3, "tugboat", "We watched a little tugboat push the barge upriver."),
        (4, "porcupine", "A sleepy porcupine wandered across the road."),
        (5, "harmonica", "She played the harmonica by the campfire."),
        (6, "lantern", "Hang the lantern on the hook by the door."),
        (7, "blueberry", "He picked a blueberry from the bush and ate it."),
        (8, "cactus", "The cactus on the windowsill needs water."),
        (9, "walrus", "At the zoo the walrus barked at the children."),
        (10, "toboggan", "We rode the toboggan down the big hill."),
        (11, "snowshoe", "Her left snowshoe came loose in the drift."),
        (12, "pancake", "Dad flipped one more pancake and called us in."),
    ]

    private static let untilFive = "Unfiltered until 05:00"
    private static let notCleaned = "This film hasn't been cleaned yet. It plays whole for now."
    private static let hold = "This film isn't ready yet. Try again in a little while, or ask Mom or Dad."

    private var now: String {
        String(format: "%.3f", Date().timeIntervalSince1970)
    }

    private func shot(_ name: String) {
        let before = now // order CJR: the probe reads the film second off the shot against the time it was taken
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        print("HWSHOT \(name) at=\(now) before=\(before)")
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

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let a = XCUIApplication()
        a.launchArguments = args
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = pill(a).waitForExistence(timeout: 30)
        return a
    }

    private func openPage(_ a: XCUIApplication, _ key: String) -> XCUIElement? {
        guard let id = env[key], let url = URL(string: "hearthwatch://item/\(id)") else { return nil }

        a.open(url)
        let play = a.buttons["Play"].firstMatch
        guard play.waitForExistence(timeout: 30) else { return nil }

        sleep(2)
        return play
    }

    private func closePlayer(_ a: XCUIApplication) {
        // before the film's end: the player is closed while it plays, as a person closes it
        for _ in 0 ..< 6 {
            // back on the film's page: stop (a tap there could start the film again)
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

    // MARK: the trial person Unfiltered (the test film sits above every Family level)

    func testJ0Unfiltered() {
        let a = launch()
        if waitPill(a, Self.untilFive, 10) {
            step(0, true, "already '\(Self.untilFive)'")
            return
        }
        guard let pin = env["HW_PIN"], pin.count == 4 else {
            step(0, false, "no trial PIN handed to the test")
            return
        }

        pill(a).tap()
        let row = a.buttons.matching(NSPredicate(format: "identifier == 'hw.picker.row' AND label == 'Unfiltered'")).firstMatch
        guard row.waitForExistence(timeout: 10) else {
            step(0, false, "the picker did not open")
            return
        }

        row.tap()
        _ = a.buttons["hw.pad.1"].waitForExistence(timeout: 10)
        for d in pin {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
        }
        step(0, waitPill(a, Self.untilFive, 20), "pill '\(pill(a).label)' through the trial pad")
    }

    // MARK: one whole play of the test film (steps 79, 83 to 85, 87, 88, 90)

    func testJPlay() {
        let captions = env["HW_CAPTIONS"] ?? "text"
        // HW_ARGS: more launch arguments, space-separated (order CJR's probe: -hwForceConverted <bits per second>)
        let more = (env["HW_ARGS"] ?? "").split(separator: " ").map(String.init)
        let a = launch(["-hwFilterCaptions", captions] + more)
        let tag = env["HW_TAG"] ?? "play"
        guard let play = openPage(a, "HW_TFILM_ID") else {
            step(0, false, "\(tag): the test film's page did not open")
            return
        }

        let shootLines = Set((env["HW_SHOT_LINES"] ?? "").split(separator: ",").compactMap { Int($0) })
        let burst = (env["HW_BURST"] ?? "").split(separator: "-").compactMap { Double($0) }
        print("HWTIME \(tag) play-tap at=\(now)")
        let t0 = Date()
        play.tap()

        let tails = Self.lines.map { l in String(l.text[l.text.range(of: l.word)!.upperBound...]) }
        let pred = NSPredicate(format: tails.map { _ in "label ENDSWITH %@" }.joined(separator: " OR "), argumentArray: tails)
        var seen: [Int: String] = [:]
        var lastBurst = Date.distantPast
        while Date().timeIntervalSince(t0) < (Double(env["HW_SECONDS"] ?? "") ?? 176) {
            let since = Date().timeIntervalSince(t0)
            if burst.count == 2, since >= burst[0], since <= burst[1], Date().timeIntervalSince(lastBurst) >= 1.5 {
                lastBurst = Date()
                shot("\(tag)-burst-\(Int(since * 10))")
            }
            // one snapshot taken with try?: a caption may go between a query and a read, which must not stop the test
            if let snap = try? a.descendants(matching: .any).matching(pred).firstMatch.snapshot() {
                let label = snap.label
                if let i = tails.firstIndex(where: { label.hasSuffix($0) }) {

                    let n = Self.lines[i].n
                    if seen[n] == nil {
                        seen[n] = label
                        print("HWCAPSEEN line=\(n) at=\(now)")
                        if shootLines.contains(n) {
                            shot("\(tag)-line-\(n)")
                        }
                    }
                }
            }
            usleep(150_000)
        }
        for l in Self.lines {
            guard let label = seen[l.n] else {
                print("HWCAP \(tag) line=\(l.n) seen=false")
                continue
            }

            let blanked = l.text.replacing(l.word, with: String(repeating: " ", count: l.word.count))
            print(
                "HWCAP \(tag) line=\(l.n) seen=true whole=\(label == l.text) blank=\(label == blanked) "
                    + "letters-of-word=\(label.lowercased().contains(l.word)) same-length=\(label.count == l.text.count)"
            )
        }
        closePlayer(a)
    }

    // MARK: step 91, a Family film not cleaned yet, an adult's page

    func testJ91NotCleaned() {
        let a = launch()
        guard let play = openPage(a, "HW_FFILM_ID") else {
            step(91, false, "the Family copy's page did not open")
            return
        }

        let line = a.staticTexts["hw.filter.line"].firstMatch
        let shown = line.waitForExistence(timeout: 20) ? line.label : "-"
        let enabled = play.isEnabled
        shot("step-91")
        play.tap()
        let inPlayer = a.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'hw.play.line' AND label == %@", Self.notCleaned))
            .firstMatch
            .waitForExistence(timeout: 15)
        if inPlayer {
            shot("step-91-player")
        }
        sleep(12)
        let playing = a.buttons["closePlayerButton"].exists || a.otherElements["videoPlayer"].exists || !a.buttons["Play"].exists
        closePlayer(a)
        step(
            91,
            shown == Self.notCleaned && enabled && inPlayer && playing,
            "under Play '\(shown)'; Play enabled \(enabled); the player's five second line \(inPlayer); played \(playing)"
        )
    }

    // MARK: step 92, a boy's profile (the pinned stand-in, or -hwFilterHold)

    func testJ92Hold() {
        let a = launch(env["HW_FIXTURE"] == "1" ? ["-hwFilterHold"] : [])
        guard let play = openPage(a, env["HW_FIXTURE"] == "1" ? "HW_TFILM_ID" : "HW_FFILM_ID") else {
            step(92, false, "the film's page did not open")
            return
        }

        let line = a.staticTexts["hw.filter.line"].firstMatch
        let shown = line.waitForExistence(timeout: 20) ? line.label : "-"
        sleep(1)
        let enabled = play.isEnabled
        shot("step-92")
        step(92, shown == Self.hold && !enabled, "under Play '\(shown)'; Play enabled \(enabled)")
    }

    // MARK: the player's Filters, steps 80, 81, 82, 86, 89 and 93 (order 2026-11-16-1943-CJP) [via Ultra]

    //   HW_OPEN_AFTER  seconds after Play before the menu is opened; HW_AFTER_DONE  seconds the film plays on after Done

    private static let pTop = "A change starts now and holds for every film you watch."
    private static let pFoot = "Clean to, Words and Reset: the gear in Hearth Watch, then House, then Filters."
    private static let lessOut = "Taking less out of a film asks for the house PIN."
    private static let keys = ["language", "violence", "gore", "sexual", "nudity", "drugs"]
    private static let names = ["Language", "Violence", "Gore", "Sexual content", "Nudity", "Drugs"]

    private func el(_ a: XCUIApplication, _ id: String) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func label(_ a: XCUIApplication, _ id: String) -> String {
        let e = el(a, id)
        return e.exists ? e.label : "-"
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

    private func rows(_ a: XCUIApplication) -> [String] {
        Self.keys.map { label(a, "hw.filters.pos.\($0)") }
    }

    /// The six rows' names top to bottom, by where each is drawn.
    private func order(_ a: XCUIApplication) -> [String] {
        Self.keys
            .compactMap { k -> (CGFloat, String)? in
                let e = el(a, "hw.filters.name.\(k)")
                return e.exists ? (e.frame.minY, e.label) : nil
            }
            .sorted { $0.0 < $1.0 }
            .map(\.1)
    }

    /// The gear, then House, then Filters (the page of order CJO).
    private func openFiltersPage(_ a: XCUIApplication) -> Bool {
        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 20) else { return false }

        gear.tap()
        let house = a.buttons["hw.settings.house"].firstMatch
        guard house.waitForExistence(timeout: 15) else { return false }

        house.tap()
        let row = el(a, "hw.house.filters")
        guard row.waitForExistence(timeout: 20) else { return false }

        row.tap()
        return el(a, "hw.filters.row.drugs").waitForExistence(timeout: 20) && wait(10) { !rows(a).contains("-") }
    }

    /// The player's own menu (its controls shown by a tap when hidden), opened; true when it opened.
    private func openMenu(_ a: XCUIApplication) -> Bool {
        for _ in 0 ..< 4 {
            let menu = a.buttons["Menu"].firstMatch
            if !(menu.exists && menu.isHittable) {
                a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                _ = menu.waitForExistence(timeout: 3)
            }
            if menu.exists, menu.isHittable {
                menu.tap()
                sleep(1)
                return true
            }
        }
        return false
    }

    /// The labels of the menu's entries as drawn (the menu open).
    private func menuLabels(_ a: XCUIApplication) -> [String] {
        let items = a.collectionViews.firstMatch.exists ? a.collectionViews.firstMatch.buttons : a.buttons
        return items.allElementsBoundByIndex.prefix(40).filter(\.exists).map(\.label).filter { !$0.isEmpty }
    }

    /// The menu, then Filters: true when the six rows are drawn under the line.
    private func openPlayerFilters(_ a: XCUIApplication) -> Bool {
        for _ in 0 ..< 3 {
            guard openMenu(a) else { continue }

            let f = a.buttons["Filters"].firstMatch
            if f.waitForExistence(timeout: 5) {
                print("HWTIME filters-tap at=\(now)")
                f.tap()
                return el(a, "hw.pfilters.done").waitForExistence(timeout: 15)
                    && el(a, "hw.filters.row.drugs").waitForExistence(timeout: 15) && wait(10) { !rows(a).contains("-") }
            }
            print("HWVALUE menu='\(menuLabels(a).joined(separator: "|"))'")
            a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
            sleep(1)
        }
        return false
    }

    private func playTestFilm(_ a: XCUIApplication, _ tag: String) -> Bool {
        guard let play = openPage(a, "HW_TFILM_ID") else { return false }

        print("HWTIME \(tag) play-tap at=\(now)")
        play.tap()
        sleep(UInt32(env["HW_OPEN_AFTER"] ?? "") ?? 14)
        return true
    }

    private func doneAndPlayOn(_ a: XCUIApplication, _ tag: String) -> Bool {
        print("HWTIME \(tag) done-tap at=\(now)")
        el(a, "hw.pfilters.done").tap()
        let gone = wait(10) { !el(a, "hw.pfilters.done").exists }
        sleep(3)
        return gone
    }

    func testJ80to82() {
        // the Filters page's rows first, by the gear; then the test film from the start, the row as the page left it
        var a = launch()
        let page = openFiltersPage(a) ? rows(a) : []
        print("HWVALUE page-rows='\(page.joined(separator: ","))'")
        a.terminate()
        a = launch(["-hwFilterCaptions", "text"])
        guard playTestFilm(a, "j80") else {
            step(80, false, "the test film's page did not open")
            return
        }
        guard openPlayerFilters(a) else {
            shot("step-80-fail")
            step(80, false, "no Filters in the player's menu, or its rows did not draw")
            closePlayer(a)
            return
        }

        let top = label(a, "hw.pfilters.top")
        let foot = label(a, "hw.pfilters.foot")
        let drawn = order(a)
        let player = rows(a)
        let topY = el(a, "hw.pfilters.top").frame.maxY
        let under = el(a, "hw.filters.name.language").frame.minY > topY
        let done = el(a, "hw.pfilters.done").label
        shot("step-80")
        sleep(4) // the picture not moving: the app's own lines (open, and still 3 s later) are compared by the walk
        shot("step-80-still")
        step(
            80,
            top == Self.pTop && under && drawn == Self.names && player == page && player.count == 6 && done == "Done" && foot == Self.pFoot,
            "top '\(top)'; rows under it \(under); order \(drawn); player \(player); page \(page); button '\(done)'; foot '\(foot)'"
        )

        // step 81: Language to Some, no pad
        el(a, "hw.filters.row.language").tap()
        _ = el(a, "hw.filters.choice.1").waitForExistence(timeout: 10)
        let some = label(a, "hw.filters.choice.name.1")
        el(a, "hw.filters.choice.1").tap()
        let pad = wait(4) { el(a, "hw.pad.dots").exists }
        let reads = wait(10) { label(a, "hw.filters.pos.language") == "Some" && !el(a, "hw.filters.choice.1").exists }
        sleep(1)
        shot("step-81")
        step(
            81,
            some == "Some" && reads && !pad,
            "tapped '\(some)'; the row reads '\(label(a, "hw.filters.pos.language"))'; a pad shown \(pad)"
        )

        // step 82: Done, and the film goes on (the two positions are the app's own lines, read by the walk)
        let gone = doneAndPlayOn(a, "j82")
        shot("step-82")
        print("HWVALUE j82 rows-closed=\(gone)")
        sleep(UInt32(env["HW_AFTER_DONE"] ?? "") ?? 48)
        closePlayer(a)
    }

    func testJ86() {
        let a = launch()
        guard openFiltersPage(a) else {
            step(86, false, "the Filters page did not open")
            return
        }

        let r = rows(a)
        shot("step-86")
        step(86, r == ["Some", "Off", "Off", "Off", "Off", "Off"], "rows by the gear \(r)")
    }

    func testJ89() {
        let a = launch(["-hwFilterCaptions", "text"])
        guard playTestFilm(a, "j89") else {
            step(89, false, "the test film's page did not open")
            return
        }
        guard openPlayerFilters(a), let pin = env["HW_PIN"], pin.count == 4 else {
            shot("step-89-fail")
            step(89, false, "no Filters in the player's menu, or no trial PIN handed to the test")
            closePlayer(a)
            return
        }

        let before = label(a, "hw.filters.pos.language")
        el(a, "hw.filters.row.language").tap()
        _ = el(a, "hw.filters.choice.0").waitForExistence(timeout: 10)
        let off = label(a, "hw.filters.choice.name.0")
        el(a, "hw.filters.choice.0").tap()
        let pad = wait(10) { el(a, "hw.pad.dots").exists }
        sleep(1)
        let line = label(a, "hw.filters.padline")
        let behind = label(a, "hw.filters.pos.language")
        shot("step-89-pad")
        for d in pin {
            a.buttons["hw.pad.\(d)"].firstMatch.tap()
            usleep(150_000)
        }
        let reads = wait(15) { label(a, "hw.filters.pos.language") == "Off" && !el(a, "hw.pad.dots").exists }
        sleep(1)
        shot("step-89")
        step(
            89,
            before == "Strict" && off == "Off" && pad && line == Self.lessOut && behind == "Strict" && reads,
            "before '\(before)'; tapped '\(off)'; the pad \(pad) with '\(line)'; the row behind '\(behind)'; after the PIN '\(label(a, "hw.filters.pos.language"))'"
        )
        let gone = doneAndPlayOn(a, "j89")
        print("HWVALUE j89 rows-closed=\(gone)")
        sleep(UInt32(env["HW_AFTER_DONE"] ?? "") ?? 24)
        closePlayer(a)
    }

    func testJ93() {
        // a device bound to the pinned stand-in: a Family film by search ("Tri", A Trip to the Moon), playing
        let a = launch()
        let tab = a.tabBars.buttons["Search"].firstMatch
        guard tab.waitForExistence(timeout: 15) else {
            step(93, false, "no Search")
            return
        }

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
        field.tap()
        field.typeText("Tri")
        let hit = a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Trip to the Moon'")).firstMatch
        guard hit.waitForExistence(timeout: 20) else {
            shot("step-93-fail")
            step(93, false, "the Family film was not found")
            return
        }

        hit.tap()
        let play = a.buttons["Play"].firstMatch
        guard play.waitForExistence(timeout: 20), play.isEnabled else {
            shot("step-93-fail")
            step(93, false, "no Play on the film's page")
            return
        }

        play.tap()
        sleep(10)
        let playing = a.buttons["closePlayerButton"].exists || !a.buttons["Play"].exists
        guard openMenu(a) else {
            shot("step-93-fail")
            step(93, false, "the player's menu did not open")
            closePlayer(a)
            return
        }

        let labels = menuLabels(a)
        let filters = a.buttons["Filters"].exists || a.staticTexts["Filters"].exists
        let marked = a.buttons["Should have been skipped"].exists || a.staticTexts["Should have been skipped"].exists
        shot("step-93")
        step(
            93,
            playing && !labels.isEmpty && !filters && !marked,
            "a film playing \(playing); the menu holds \(labels.count) entries; Filters \(filters); Should have been skipped \(marked)"
        )
        print("HWVALUE j93 menu='\(labels.joined(separator: "|"))'")
        a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        sleep(1)
        closePlayer(a)
    }

    // MARK: order GCD: one film of a shelf kind under the LGPL engine (the trial person Unfiltered)

    /// HW_KFILM_ID: the film's id; HW_CAPTIONS: text, picture or none; HW_VERSION: the version's title on the film's
    /// page, when the kind is not the film's first version; HW_TAG: the kind's tag; HW_SECONDS: how long it plays.
    func testGKind() {
        let tag = env["HW_TAG"] ?? "kind"
        let a = launch(["-hwFilterCaptions", env["HW_CAPTIONS"] ?? "text"])
        guard let play = openPage(a, "HW_KFILM_ID") else {
            step(0, false, "\(tag): the film's page did not open")
            return
        }

        if let version = env["HW_VERSION"], !version.isEmpty {
            var chosen = false
            let menu = a.buttons["Playback"].firstMatch
            if menu.waitForExistence(timeout: 10) {
                menu.tap()
                // the menu's Version row reads "Version, <the version's title>"; its items read "<n> <name>"
                let v = a.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Version'")).firstMatch
                if v.waitForExistence(timeout: 5) {
                    v.tap()
                    let item = a.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", version + " ")).firstMatch
                    if item.waitForExistence(timeout: 5) {
                        item.tap()
                        chosen = true
                    }
                }
            }
            sleep(2)
            print("HWKIND \(tag) version=\(version) chosen=\(chosen)")
            shot("\(tag)-version")
        }

        print("HWTIME \(tag) play-tap at=\(now)")
        play.tap()
        let seconds = Double(env["HW_SECONDS"] ?? "") ?? 60
        let t0 = Date()
        var shots = 0
        while Date().timeIntervalSince(t0) < seconds {
            let since = Date().timeIntervalSince(t0)
            if shots < 3, since >= [20.0, 35.0, 50.0][shots] {
                shot("\(tag)-\(Int(since))s")
                shots += 1
            }
            usleep(500_000)
        }
        print("HWKIND \(tag) player-open=\(a.buttons["closePlayerButton"].exists || a.otherElements["videoPlayer"].exists)")
        closePlayer(a)
    }
}
