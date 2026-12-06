//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthFilterRules.swift: the player's mute and the blank caption as pure rules (order
// 2026-11-16-1943-CJJ, F11) [via Engineer]. Ours, MPL-2.0. Foundation only, so Hearth/Check compiles it with no
// simulator. The app side (the ask, the observer, the caption, the lines, the events) is HearthFilter.swift.
//

import Foundation

/// One window of the house's answer, in film seconds.
struct FilterWindow: Equatable {
    let start: Double
    let end: Double
}

/// The track route's answer (`GET /media/filter/track/<id>`), the keys the player uses. Held in memory only.
struct FilterAnswer: Equatable {
    var state: String
    var on: Bool
    var muting: Bool
    var hold: Bool
    var mutes: [FilterWindow]
    var cues: [FilterWindow]
    var blank: [String]
    var padConvertedMs: Int
    var rev: String
    var againS: Int

    /// The answer `-hwFilterHold` draws (Debug only): a film not cleaned yet, on a screen that waits.
    static let holdFixture = FilterAnswer(
        state: "not_ready", on: true, muting: true, hold: true, mutes: [], cues: [], blank: [],
        padConvertedMs: 250, rev: "fixture", againS: 30
    )

    static func windows(_ any: Any?) -> [FilterWindow] {
        guard let list = any as? [Any] else { return [] }

        return list.compactMap { w in
            guard let p = w as? [Any], p.count == 2, let s = (p[0] as? NSNumber)?.doubleValue,
                  let e = (p[1] as? NSNumber)?.doubleValue, e > s
            else { return nil }

            return FilterWindow(start: s, end: e)
        }
        .sorted { $0.start < $1.start }
    }

    /// The whole answer, or nil when it is not one (an `unchanged` answer is not a whole answer).
    static func parse(_ o: [String: Any]) -> FilterAnswer? {
        guard let state = o["state"] as? String, ["ready", "not_ready", "off"].contains(state) else { return nil }

        return FilterAnswer(
            state: state,
            on: o["on"] as? Bool ?? false,
            muting: o["muting"] as? Bool ?? false,
            hold: o["hold"] as? Bool ?? false,
            mutes: windows(o["mutes"]),
            cues: windows(o["cues"]),
            blank: (o["blank"] as? [String] ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
            padConvertedMs: (o["pad_converted_ms"] as? NSNumber)?.intValue ?? 250,
            rev: o["rev"] as? String ?? "",
            againS: (o["again_s"] as? NSNumber)?.intValue ?? 30
        )
    }

    static func isUnchanged(_ o: [String: Any]) -> Bool {
        o["unchanged"] as? Bool == true
    }
}

/// What a film's page shows under Play.
enum FilterPageLine: Equatable {
    case none
    case notCleaned
    case hold
}

enum HearthFilterWords {
    /// Script section 4 line 18 (an adult's film not cleaned yet), under Play and five seconds in the player.
    static let notCleaned = "This film hasn't been cleaned yet. It plays whole for now."
    /// Script section 4 line 20 (a boy's film not cleaned yet), under a greyed Play.
    static let hold = "This film isn't ready yet. Try again in a little while, or ask Mom or Dad."
}

enum HearthFilterRule {
    /// Ask again on Play when the page's answer is older than this; ask with `?rev=` this often while a film plays.
    static let againSeconds: TimeInterval = 30
    /// The not-cleaned line shows this long when the film starts.
    static let lineSeconds: TimeInterval = 5
    /// A gap between two position events above this adds the 20 ms reader.
    static let gapLimitMs = 50
    static let readerMs = 20
    /// At most this many events in one post (the service's own 4 KB cap holds 41 full mute events).
    static let batch = 40

    /// The window in force at a position, from windows sorted by start: start inside, end outside.
    static func window(at pos: Double, in windows: [FilterWindow]) -> FilterWindow? {
        windows.first { pos >= $0.start && pos < $0.end }
    }

    /// Each window widened by the pad on each side when the stream is converted; as it is otherwise.
    static func widened(_ windows: [FilterWindow], padMs: Int, converted: Bool) -> [FilterWindow] {
        guard converted, padMs > 0 else { return windows }

        let p = Double(padMs) / 1000
        return windows.map { FilterWindow(start: max(0, $0.start - p), end: $0.end + p) }
    }

    /// The windows the player mutes: only a ready answer that mutes; none when the house says `off`.
    static func mutes(_ a: FilterAnswer?, converted: Bool) -> [FilterWindow] {
        guard let a, a.state == "ready", a.muting else { return [] }

        return widened(a.mutes, padMs: a.padConvertedMs, converted: converted)
    }

    /// The cues a picture caption is hidden for: only a ready answer that mutes.
    static func cues(_ a: FilterAnswer?) -> [FilterWindow] {
        guard let a, a.state == "ready", a.muting else { return [] }

        return a.cues
    }

    /// The entries blanked in a text caption: only a ready answer that mutes.
    static func blankEntries(_ a: FilterAnswer?) -> [String] {
        guard let a, a.state == "ready", a.muting else { return [] }

        return a.blank
    }

    /// The mute the filter holds: `ours` is true only while the filter itself muted the player.
    struct Mute: Equatable {
        var ours = false
        var window: FilterWindow?
    }

    enum MuteAction: Equatable {
        /// Mute the player: a window began at this position.
        case on(FilterWindow)
        /// Unmute the player: the filter's window ended (or the position left it).
        case off(FilterWindow)
        /// Mute again: the viewer unmuted inside the filter's window.
        case hold
    }

    /// One reading of the position. By the position only, so a drag into or out of a window is right at once.
    /// A mute the viewer set himself (the player muted when a window begins) is kept: the filter neither claims
    /// nor lifts it.
    static func step(_ m: inout Mute, pos: Double, windows: [FilterWindow], playerMuted: Bool) -> [MuteAction] {
        let w = window(at: pos, in: windows)
        switch (w, m.ours) {
        case let (w?, true):
            if m.window != w, let old = m.window {
                m.window = w
                return [.off(old), .on(w)]
            }
            return playerMuted ? [] : [.hold]

        case let (w?, false):
            if playerMuted {
                return []
            }
            m = Mute(ours: true, window: w)
            return [.on(w)]

        case (nil, true):
            let old = m.window ?? FilterWindow(start: pos, end: pos)
            m = Mute()
            return [.off(old)]

        case (nil, false):
            return []
        }
    }

    /// Whether the player is muted for the filter after these actions (on and hold mute; off unmutes).
    static func muted(after actions: [MuteAction], was: Bool) -> Bool {
        var m = was
        for a in actions {
            switch a {
            case .on, .hold:
                m = true
            case .off:
                m = false
            }
        }
        return m
    }

    /// Each entry found as a whole word, case ignored, replaced by blank space of the same length.
    /// Returns the caption and how many places were blanked. A word inside a longer word is left.
    static func blank(_ text: String, entries: [String]) -> (String, Int) {
        guard !text.isEmpty, !entries.isEmpty else { return (text, 0) }

        var out = text as NSString
        var n = 0
        // longest first, so a spaced entry is blanked whole before a shorter one inside it
        for e in entries.sorted(by: { $0.count > $1.count }) {
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: e) + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }

            let found = re.matches(in: out as String, range: NSRange(location: 0, length: out.length))
            for r in found.reversed() {
                out = out.replacingCharacters(in: r.range, with: String(repeating: " ", count: r.range.length)) as NSString
                n += 1
            }
        }
        return (out as String, n)
    }

    /// Whether a picture caption is hidden at this position (inside a cue of the answer).
    static func captionHidden(at pos: Double, cues: [FilterWindow]) -> Bool {
        window(at: pos, in: cues) != nil
    }

    /// The line under Play. `status` is the track route's answer code (0 when it did not answer).
    /// `filterOn` is the switch's `filter` (true when it says nothing).
    static func pageLine(_ a: FilterAnswer?, status: Int, pinned: Bool, filterOn: Bool = true) -> FilterPageLine {
        guard filterOn else { return .none }
        guard status == 200, let a else { return pinned ? .hold : .none }

        if a.state == "off" {
            return .none
        }
        if a.hold {
            return .hold
        }
        if a.state == "not_ready", a.on {
            return pinned ? .hold : .notCleaned
        }
        return .none
    }

    static func text(_ line: FilterPageLine) -> String? {
        switch line {
        case .none:
            nil
        case .notCleaned:
            HearthFilterWords.notCleaned
        case .hold:
            HearthFilterWords.hold
        }
    }

    /// Play works unless the screen waits.
    static func playAllowed(_ line: FilterPageLine) -> Bool {
        line != .hold
    }

    /// Ask again when there is no answer or it is older than 30 seconds.
    static func askAgain(age: TimeInterval?) -> Bool {
        guard let age else { return true }

        return age > againSeconds
    }

    /// The observer runs on the default engine only.
    static func observerStarts(engine: String) -> Bool {
        engine == "mpv"
    }

    /// The other screen: nothing shows the mute holds there, so it is not offered while any row is on.
    static func airPlayOffered(on: Bool) -> Bool {
        !on
    }

    /// The 20 ms reader is added when the measured gap between two position events is over 50 ms.
    static func addReader(gapMs: Int) -> Bool {
        gapMs > gapLimitMs
    }

    /// Ranges of at most `batch` events, in order.
    static func batches(_ count: Int) -> [Range<Int>] {
        stride(from: 0, to: count, by: batch).map { $0 ..< min($0 + batch, count) }
    }

    /// While the filter mutes and a picture caption of a language is on, the text caption of that language when the
    /// film has one (index), else nil (keep what is chosen).
    static func preferText(muting: Bool, selectedIsText: Bool?, selectedLanguage: String?, texts: [(Int, String?)]) -> Int? {
        guard muting, selectedIsText == false else { return nil }

        return texts.first { $0.1 == selectedLanguage }?.0
    }

    /// The median gap in ms between position event times (seconds), or nil with fewer than two.
    static func medianGapMs(_ times: [Double]) -> Int? {
        guard times.count > 1 else { return nil }

        let gaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }.sorted()
        return Int(gaps[gaps.count / 2].rounded())
    }
}
