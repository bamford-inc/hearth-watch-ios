//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthAboutRules.swift: the About page's words and the notices it reads (order 2026-12-03-2105-FZG)
// [via Ultra]. Ours, MPL-2.0. Foundation only, so the rules check compiles it. The notices are not typed here: the
// build phase "Write Hearth Notices" (Hearth/Notices/make_notices.py) writes HearthNotices.json into the app from the
// packages the build resolves, and the page reads that file. The page names no person and no address but the fork's.
//

import Foundation

struct HearthNotice: Decodable, Hashable, Identifiable {
    let id: String
    let kind: String
    let name: String
    let version: String
    let revision: String
    let licence: String
    let file: String
    let text: String
}

struct HearthNotices: Decodable {
    let pins: Int
    let notices: [HearthNotice]
}

enum HearthAboutWords {
    static let about = "About"
    static let appName = "Hearth Watch"
    static let builtOn = "Built on Swiftfin. Plays with mpv and FFmpeg."
    static let sourceLine = "The source of this build:"
    static let sourceText = "github.com/bamford-inc/hearth-watch-ios"
    static let sourceURL = "https://github.com/bamford-inc/hearth-watch-ios"
    static let notices = "Notices"
    static let insideHead = "Inside the build"
    static let missing = "The notices are missing from this build."

    static func version(_ v: String) -> String {
        "Version \(v)"
    }

    static func build(_ b: String) -> String {
        "Build \(b)"
    }

    /// The quiet line under a notice's name: its licence, and its version where it has one.
    static func detail(_ n: HearthNotice) -> String {
        n.version.isEmpty ? n.licence : "\(n.licence), \(n.version)"
    }
}

enum HearthAboutRule {

    static let resource = "HearthNotices"

    static func parse(_ data: Data?) -> HearthNotices? {
        guard let data, let n = try? JSONDecoder().decode(HearthNotices.self, from: data) else { return nil }

        return n
    }

    static func packages(_ n: HearthNotices) -> [HearthNotice] {
        n.notices.filter { $0.kind == "package" }
    }

    static func inside(_ n: HearthNotices) -> [HearthNotice] {
        n.notices.filter { $0.kind == "inside" }
    }

    /// The file is whole only when it holds one package notice per resolved pin, none of them blank.
    static func whole(_ n: HearthNotices) -> Bool {
        let p = packages(n)
        return n.pins > 0 && p.count == n.pins && Set(p.map(\.id)).count == p.count
            && !n.notices.contains { $0.text.isEmpty || $0.licence.isEmpty }
    }

    /// The identifier a walk counts by: one per notice, packages and the build's inside rows apart.
    static func identifier(_ n: HearthNotice) -> String {
        n.kind == "package" ? "hw.about.pkg.\(n.name)" : "hw.about.\(n.id)"
    }

    /// The paragraphs of a notice's text, so a long text is laid out in pieces.
    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { reflow($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.isEmpty }
    }

    /// A licence file's hard wraps joined, so the words fill the screen's width. A line stays its own where it or the
    /// line before it is a list item, an indent, a copyright line or a rule of dashes or equals signs.
    static func reflow(_ paragraph: String) -> String {
        var out = ""
        var last = ""
        for line in paragraph.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if out.isEmpty {
                out = line
            } else if t.isEmpty || keepsItsLine(line) || endsItsLine(last) {
                out += "\n" + line
            } else {
                out += " " + t
            }
            last = line
        }
        return out
    }

    /// A copyright line, a rule or an indented line is never joined to the line after it.
    private static func endsItsLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || line.first == " " || line.first == "\t" || t.hasPrefix("Copyright")
            || t.hasPrefix("===") || t.hasPrefix("---")
    }

    private static func keepsItsLine(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let c = t.first else { return true }

        if line.first == " " || line.first == "\t" {
            return true
        }
        if "-*=(\u{2022}#".contains(c) || t.hasPrefix("Copyright") {
            return true
        }
        if let dot = t.firstIndex(of: "."), t.distance(from: t.startIndex, to: dot) <= 2,
           t[t.startIndex ..< dot].allSatisfy({ $0.isNumber || $0.isLetter }), dot != t.startIndex
        {
            return true
        }
        return false
    }
}
