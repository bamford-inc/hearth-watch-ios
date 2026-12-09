//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthAboutTests.swift: the About page, read (order 2026-12-03-2105-FZG) [via Ultra]. Ours, MPL-2.0.
// The gear, then About: the build number on the page equals the installed bundle's (HW_BUILD, read by the walk from
// the app the simulator holds), the source link reads the fork's address and is a link, and the page holds one notice
// per pin of Package.resolved (HW_PINS, counted by the walk from the fork) plus the build's four inside rows (MPVUI's own since build 38,
// order GCD; count by order GKB); one
// notice opens to its text, and StatefulMacro reads MIT with no row reading no licence file (order HGD). Driven by tools/walk_fzg.sh.
// Lines the walk reads: HWSTEP about PASS|FAIL (...), HWVALUE about.<key>='...', HWNOTICE <identifier>|<detail>.
//

import XCTest

final class HearthAboutTests: XCTestCase {

    private let env = ProcessInfo.processInfo.environment

    override func setUp() {
        continueAfterFailure = true
    }

    private func shot(_ name: String) {
        guard let dir = env["HW_SHOTS"] else { return }

        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func el(_ a: XCUIApplication, _ id: String) -> XCUIElement {
        a.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func value(_ key: String, _ v: String) {
        print("HWVALUE about.\(key)='\(v)'")
    }

    func testAboutPage() {
        let a = XCUIApplication()
        a.launch()
        var notes: [String] = []
        var ok = true
        func need(_ cond: Bool, _ what: String) {
            if !cond {
                ok = false
                notes.append(what)
            }
        }

        let gear = a.buttons["Settings"].firstMatch
        guard gear.waitForExistence(timeout: 90) else {
            shot("about-0-nogear")
            print("HWSTEP about FAIL (no gear on screen)")
            XCTFail("no gear")
            return
        }

        sleep(2)
        gear.tap()
        let row = a.buttons["hw.settings.about"].firstMatch
        var tries = 0
        while !(row.exists && row.isHittable) && tries < 8 {
            a.swipeUp()
            tries += 1
        }
        shot("about-1-settings")
        need(row.exists, "no About row under the gear")
        if row.exists {
            row.tap()
        }
        need(el(a, "hw.about.build").waitForExistence(timeout: 15), "the page did not open")
        sleep(1)
        shot("about-2-page")

        let build = el(a, "hw.about.build").label
        let version = el(a, "hw.about.version").label
        value("build", build)
        value("version", version)
        value("bundle", env["HW_BUILD"] ?? "-")
        need(env["HW_BUILD"] != nil && build == "Build \(env["HW_BUILD"] ?? "?")", "build line '\(build)'")
        need(env["HW_VERSION"] == nil || version == "Version \(env["HW_VERSION"] ?? "")", "version line '\(version)'")

        let builtOn = el(a, "hw.about.builton").label
        value("builton", builtOn)
        need(builtOn == "Built on Swiftfin. Plays with mpv and FFmpeg.", "built-on line")
        let sourceLine = el(a, "hw.about.sourceline").label
        value("sourceline", sourceLine)
        need(sourceLine == "The source of this build:", "source line")
        let link = a.links.matching(identifier: "hw.about.source").firstMatch
        let linkText = link.exists ? link.label : el(a, "hw.about.source").label
        value("link", linkText)
        value("link.type", link.exists ? "link" : "not a link")
        need(link.exists && linkText == "github.com/bamford-inc/hearth-watch-ios", "source link")

        let pkgs = a.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hw.about.pkg.'"))
        let inside = a.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hw.about.inside.'"))
        let pkgCount = pkgs.count
        let insideCount = inside.count
        value("packages", String(pkgCount))
        value("inside", String(insideCount))
        value("pins", env["HW_PINS"] ?? "-")
        for i in 0 ..< pkgCount {
            let e = pkgs.element(boundBy: i)
            print("HWNOTICE \(e.identifier)|\(e.label)")
        }
        for i in 0 ..< insideCount {
            let e = inside.element(boundBy: i)
            print("HWNOTICE \(e.identifier)|\(e.label)")
        }
        need(String(pkgCount) == (env["HW_PINS"] ?? "?"), "\(pkgCount) package notices for \(env["HW_PINS"] ?? "?") pins")
        need(insideCount == 4, "\(insideCount) inside rows")
        need(!el(a, "hw.about.missing").exists, "the notices are missing")

        // StatefulMacro is pinned to a revision that holds its MIT licence (order HGD, build 46): its row reads MIT, and
        // no row on the page reads that a pin has no licence file
        let sm = el(a, "hw.about.pkg.statefulmacro")
        value("statefulmacro", sm.exists ? sm.label : "-")
        need(sm.exists && sm.label.contains("MIT"), "StatefulMacro's row")
        var noLicence = 0
        for i in 0 ..< pkgCount where pkgs.element(boundBy: i).label.contains("No licence file at this pin") {
            noLicence += 1
        }
        value("nolicence", String(noLicence))
        need(noLicence == 0, "\(noLicence) rows read no licence file")
        // one shot with StatefulMacro's row on screen, then back to the top as found
        var up = 0
        while sm.exists && !sm.isHittable && up < 12 {
            a.swipeUp()
            up += 1
        }
        sleep(1)
        shot("about-5-statefulmacro")
        for _ in 0 ..< up {
            a.swipeDown()
        }

        // the notices on screen, then one opened to its text
        a.scrollViews.firstMatch.swipeUp()
        sleep(1)
        shot("about-3-notices")
        let first = pkgs.element(boundBy: 0)
        var opened = false
        if first.exists {
            var t = 0
            while !first.isHittable && t < 6 {
                a.swipeDown()
                t += 1
            }
            first.tap()
            opened = el(a, "hw.notice.text").waitForExistence(timeout: 10)
            let text = el(a, "hw.notice.text").label
            value("notice.name", el(a, "hw.notice.name").label)
            value("notice.licence", el(a, "hw.notice.licence").label)
            let more = a.descendants(matching: .any).matching(identifier: "hw.notice.more")
            var chars = text.count
            for i in 0 ..< more.count {
                chars += more.element(boundBy: i).label.count
            }
            value("notice.paragraphs", String(1 + more.count))
            value("notice.textchars", String(chars))
            need(opened && !text.isEmpty && more.count >= 1 && chars > 200, "the first notice's text")
            sleep(1)
            shot("about-4-notice")
        } else {
            need(false, "no first notice")
        }

        print("HWSTEP about \(ok ? "PASS" : "FAIL") (\(ok ? "build, link, \(pkgCount) notices" : notes.joined(separator: "; ")))")
        XCTAssertTrue(ok, notes.joined(separator: "; "))
    }
}
