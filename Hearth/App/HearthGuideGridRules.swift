//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthGuideGridRules.swift: the guide's rules and words for the time grid on the iPad, plain enough for
// Hearth/Check to compile (order 2026-11-21-1902-DHC, row DHC of the guide plan; the owner 2026-11-21, ledger A0362 and A0363)
// [via Engineer]. Ours, MPL-2.0. USER-SCRIPT.md Job 10 items 4 to 6 and section 4 line 33. It reads the programmes as
// order DHA's list does (HearthGuideRule.kept, oneSeries, name, clock); no word here names a channel or a programme.
//

import Foundation

/// The script's words for the grid, letter for letter (USER-SCRIPT.md section 4, line 33).
enum HearthGridWords {
    /// From the end of a listing's last programme to the grid's edge.
    static let nothingListed = "Nothing listed yet."
    /// Under the lines of a later block's card.
    static let notOnYet = "Not on yet."
    /// Order EDV (step 210): a press and hold on a channel at the side, its one item.
    static let heartOn = "Heart this channel"
    static let heartOff = "Take the heart off"

    /// "7:30 PM to 9:15 PM", by the device's own clock.
    static func span(_ start: Date, _ end: Date, timeZone: TimeZone = .current) -> String {
        "\(HearthGuideRule.clock(start, timeZone: timeZone)) to \(HearthGuideRule.clock(end, timeZone: timeZone))"
    }
}

/// One block of a row: a programme still to end, drawn from `from` to `to` (its own times cut to the grid's window).
struct HearthGridBlock: Equatable {
    /// What the block reads: the title, or on a channel of one series the episode's name where the listing has it.
    let name: String
    let title: String
    let episode: String?
    let start: Date
    let end: Date
    let from: Date
    let to: Date
    /// The present time is inside it: a tap plays the channel.
    let onNow: Bool
}

/// What a row of the grid holds at `now`.
enum HearthGridRow: Equatable {
    /// No listing, or one run out, or nothing on now: the no-guide words across the whole row, and a tap plays.
    case noGuide
    /// The blocks still to end, first to last; `tail` is where "Nothing listed yet." begins when the listing ends
    /// before the grid's edge, nil when it reaches the edge.
    case blocks([HearthGridBlock], tail: Date?)
}

/// What a tap on a block does.
enum HearthGridTap: Equatable {
    case play
    case card
}

enum HearthGridRule {

    /// One time across the top each half hour (line 33).
    static let step: TimeInterval = 1800

    /// The grid reads the clock again this often while it is open (the present line moves; a programme that ends gives
    /// way to the next inside one minute, line 33).
    static let tickSeconds: TimeInterval = 15

    /// The grid asks the house again this often while it is open, so a listing the house changed or ended is drawn
    /// inside one minute (step 218: half a minute leaves the clock's tick room). An ask that fails keeps what the grid has.
    static let askAgainSeconds: TimeInterval = 30

    /// Points a minute of the grid: half an hour is 150 points (render guide-grid-1: three hours across on an iPad lying
    /// down, two standing up).
    static let pointsPerMinute: Double = 5

    /// The grid's first moment: the half hour of the device's clock that held the time when the grid opened. Nothing
    /// earlier can be reached (step 209).
    static func start(opened: Date, calendar: Calendar = .current) -> Date {
        var c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: opened)
        c.minute = (c.minute ?? 0) < 30 ? 0 : 30
        c.second = 0
        return calendar.date(from: c) ?? opened
    }

    /// The grid's last moment: twelve hours past the clock at opening (guide plan section 2, assumption 5).
    static func end(opened: Date) -> Date {
        opened.addingTimeInterval(HearthGuideRule.hoursAhead)
    }

    /// The times across the top, one each half hour from the start, none past the end.
    static func times(opened: Date, calendar: Calendar = .current) -> [Date] {
        let s = start(opened: opened, calendar: calendar), e = end(opened: opened)
        var out: [Date] = []
        var t = s
        while t <= e {
            out.append(t)
            t = t.addingTimeInterval(step)
        }
        return out
    }

    /// Where a moment stands across the grid, in points from its left edge.
    static func x(_ d: Date, opened: Date, calendar: Calendar = .current) -> Double {
        d.timeIntervalSince(start(opened: opened, calendar: calendar)) / 60 * pointsPerMinute
    }

    /// The grid's whole width in points, start to end.
    static func width(opened: Date, calendar: Calendar = .current) -> Double {
        x(end(opened: opened), opened: opened, calendar: calendar)
    }

    /// What a row reads at `now`, the grid having opened at `opened`. As the list: nothing on now (no listing, a listing
    /// run out, or a gap before a later programme) is the no-guide words; an ended programme is never drawn.
    static func row(_ programmes: [HearthGuideProgramme], now: Date, opened: Date, calendar: Calendar = .current) -> HearthGridRow {
        let kept = HearthGuideRule.kept(programmes, now: now)
        guard let on = kept.first, on.start <= now, !on.title.isEmpty else { return .noGuide }

        let s = start(opened: opened, calendar: calendar), e = end(opened: opened)
        let series = HearthGuideRule.oneSeries(kept)
        let shown = kept.filter { $0.start < e && !$0.title.isEmpty }
        let blocks = shown.map { p in
            HearthGridBlock(
                name: HearthGuideRule.name(p, oneSeries: series),
                title: p.title,
                episode: p.episode.flatMap { e in
                    let t = e.trimmingCharacters(in: .whitespacesAndNewlines)
                    return t.isEmpty ? nil : t
                },
                start: p.start,
                end: p.end,
                from: max(p.start, s),
                to: min(p.end, e),
                onNow: p.start <= now && now < p.end
            )
        }
        let last = shown.map(\.end).max() ?? now
        return .blocks(blocks, tail: last < e ? last : nil)
    }

    /// A block the present time is inside plays the channel; a later one opens its card and plays nothing.
    static func tap(_ b: HearthGridBlock, now: Date) -> HearthGridTap {
        b.start <= now && now < b.end ? .play : .card
    }

    /// The card of a later block, top to bottom: the title, the episode's name where the listing has it, the channel's
    /// name, the two times, and "Not on yet." (line 33). No button.
    static func card(_ b: HearthGridBlock, channel: String, timeZone: TimeZone = .current) -> [String] {
        var lines = [b.title]
        if let e = b.episode, e != b.title {
            lines.append(e)
        }
        lines.append(channel)
        lines.append(HearthGridWords.span(b.start, b.end, timeZone: timeZone))
        lines.append(HearthGridWords.notOnYet)
        return lines
    }

    /// The iPad has the grid and the iPhone the list, whichever way each is held (line 33).
    static func grid(pad: Bool) -> Bool {
        pad
    }
}
