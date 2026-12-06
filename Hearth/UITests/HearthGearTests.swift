//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthGearTests.swift: what the control at the top right of the shelf draws (order
// 2026-11-16-1728-CIT) [via Engineer]. Ours, MPL-2.0. The test does not find the control by its label alone: it reads
// what is drawn. HearthGearRead takes the control's own screenshot and counts its pixels: the house ink of the gear
// (#1E2A22) must be there, and the person's picture (upstream's grey disc and the ember figure in it) must not; and the
// gear's own identifier `hw.gear` must be on screen. Steps 17 (HearthSwitchTests) and 29 (HearthHouseTests) read it too,
// so either step fails if a picture is drawn there again. Driven by tools/walk_cgl.sh part `gear` as the trial person
// `walk` on an admin-marked trial simulator.
// Lines the walk reads: HWSTEP gear PASS|FAIL (...), HWVALUE gear='...'.
//

import UIKit
import XCTest

struct HearthGearRead {

    var found = false
    var identified = false
    var label = "-"
    var size = "-"
    var area = 0
    var ink = 0
    var grey = 0
    var figure = 0

    var inkShare: Double {
        area > 0 ? Double(ink) / Double(area) : 0
    }

    var greyShare: Double {
        area > 0 ? Double(grey) / Double(area) : 0
    }

    var figureShare: Double {
        area > 0 ? Double(figure) / Double(area) : 0
    }

    /// The gear: the control is there, labelled Settings, its gear identified, ink drawn, and no picture inside it.
    var isGear: Bool {
        found && label == "Settings" && identified && inkShare >= 0.02 && greyShare < 0.08 && figureShare < 0.005
    }

    var summary: String {
        String(
            format: "control %@ label '%@' size %@; gear id %@; ink %.3f, grey disc %.3f, figure %.4f of %d px",
            found ? "found" : "missing", label, size, identified ? "yes" : "no", inkShare, greyShare, figureShare, area
        )
    }

    /// Reads the Settings control at the top right of the shelf.
    static func read(_ a: XCUIApplication) -> HearthGearRead {
        var r = HearthGearRead()
        let control = a.buttons["Settings"].firstMatch
        guard control.waitForExistence(timeout: 20) else { return r }

        sleep(1)
        r.found = true
        r.label = control.label
        r.size = "\(Int(control.frame.width))x\(Int(control.frame.height))"
        r.identified = control.identifier == "hw.gear" || a.descendants(matching: .any)["hw.gear"].firstMatch.exists
        guard let cg = control.screenshot().image.cgImage else { return r }

        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }

            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return r }

        r.area = w * h
        for i in stride(from: 0, to: px.count, by: 4) {
            let red = Int(px[i]), green = Int(px[i + 1]), blue = Int(px[i + 2])
            // the house ink, #1E2A22, and its near shades
            if abs(red - 0x1E) < 40 && abs(green - 0x2A) < 40 && abs(blue - 0x22) < 40 {
                r.ink += 1
            }
            // upstream's grey disc behind the person's figure: a flat light grey, darker than the bar's white
            if max(red, green, blue) - min(red, green, blue) < 6 && red >= 214 && red <= 226 {
                r.grey += 1
            }
            // the person's figure, drawn in the house accent's light shade (pink-ember, red well above blue)
            if red >= 170 && red - blue >= 45 && green > blue && red - green >= 25 {
                r.figure += 1
            }
        }
        return r
    }
}

final class HearthGearTests: XCTestCase {

    private var env: [String: String] {
        ProcessInfo.processInfo.environment
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["HW_SHOTS"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    func testGearOnShelf() {
        let a = XCUIApplication()
        a.launch()
        _ = a.tabBars.firstMatch.waitForExistence(timeout: 60)
        _ = a.buttons["Settings"].firstMatch.waitForExistence(timeout: 30)
        let g = HearthGearRead.read(a)
        print("HWVALUE gear='\(g.summary)'")
        shot("gear-shelf")
        let control = a.buttons["Settings"].firstMatch
        if control.exists {
            let crop = XCTAttachment(screenshot: control.screenshot())
            crop.lifetime = .keepAlways
            add(crop)
            if let dir = env["HW_SHOTS"] {
                try? control.screenshot()
                    .pngRepresentation
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent("gear-control.png"))
            }
        }
        print("HWSTEP gear \(g.isGear ? "PASS" : "FAIL") (\(g.summary))")
        XCTAssertTrue(g.isGear, g.summary)
    }
}
