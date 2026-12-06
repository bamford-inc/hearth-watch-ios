//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthGuideRules.swift: the guide's words and rules for the list on the phone, plain enough for Hearth/Check
// to compile (order 2026-11-21-1902-DHA, row DHA of the guide plan; the owner 2026-11-21, ledger A0362 and A0363) [via Archiver].
// Ours, MPL-2.0. USER-SCRIPT.md Job 10 and section 4 line 33. What stands in a line between "Now: " and ", until" is the
// listing's own; no word here names a channel or a programme.
//

import Foundation

/// The script's words for the guide, letter for letter (USER-SCRIPT.md section 4, line 33).
enum HearthGuideWords {
    /// A channel with no listing, or one whose listing has run out: where what is on would be.
    static let noGuide = "No guide for this channel yet."
    /// The list, when nothing follows what is on now.
    static let nothingNext = "Next: nothing listed yet."

    static func now(_ title: String, until: String) -> String {
        "Now: \(title), until \(until)"
    }

    static func next(_ title: String, at: String) -> String {
        "Next: \(title), \(at)"
    }
}

/// One programme of a channel's listing, as the house answers it. Held in memory only, never kept on the device.
struct HearthGuideProgramme: Equatable {
    /// The listing's title (a series' title for an episode).
    let title: String
    /// The episode's name, where the listing has it.
    let episode: String?
    let start: Date
    let end: Date
}

/// What a row reads under the channel's name.
enum HearthGuideLines: Equatable {
    case noGuide
    case lines(now: String, next: String)

    /// The words, top to bottom.
    var texts: [String] {
        switch self {
        case .noGuide:
            [HearthGuideWords.noGuide]
        case let .lines(now, next):
            [now, next]
        }
    }
}

enum HearthGuideRule {

    /// How far ahead the house is asked (guide plan section 2, assumption 5: twelve hours at most; the same ask serves
    /// the iPad's grid, order DHC).
    static let hoursAhead: TimeInterval = 12 * 3600

    /// The list reads the clock again this often while it is open (line 33: the Now line follows inside one minute).
    static let tickSeconds: TimeInterval = 15

    /// The most programmes asked in one ask for one page of channels (50 channels, 12 hours).
    static let askLimit = 3000

    /// "7:30 PM", by the device's own clock (line 33).
    static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "h:mm a"
        f.amSymbol = "AM"
        f.pmSymbol = "PM"
        return f.string(from: date)
    }

    /// The programmes still to end at `now`, first to last. An ended programme is never shown (line 33: an old listing
    /// is never shown in its place).
    static func kept(_ programmes: [HearthGuideProgramme], now: Date) -> [HearthGuideProgramme] {
        programmes
            .filter { $0.end > now && $0.end > $0.start }
            .sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
    }

    /// A channel of one series: two programmes or more still to end, every one carrying the one title.
    static func oneSeries(_ kept: [HearthGuideProgramme]) -> Bool {
        kept.count >= 2 && Set(kept.map(\.title)).count == 1
    }

    /// The name a line reads: on a channel of one series the episode's name where the listing has it and the series'
    /// title where it has not; elsewhere the programme's title. Nothing is made up to fill one.
    static func name(_ p: HearthGuideProgramme, oneSeries: Bool) -> String {
        if oneSeries, let e = p.episode?.trimmingCharacters(in: .whitespacesAndNewlines), !e.isEmpty {
            return e
        }
        return p.title
    }

    /// What a row reads at `now`. With nothing on now (no listing, or one run out) the no-guide words; with something
    /// on now and nothing after it, "Next: nothing listed yet."
    static func lines(_ programmes: [HearthGuideProgramme], now: Date, timeZone: TimeZone = .current) -> HearthGuideLines {
        let kept = kept(programmes, now: now)
        guard let on = kept.first, on.start <= now, !on.title.isEmpty else { return .noGuide }

        let series = oneSeries(kept)
        let nowLine = HearthGuideWords.now(name(on, oneSeries: series), until: clock(on.end, timeZone: timeZone))
        guard kept.count > 1 else { return .lines(now: nowLine, next: HearthGuideWords.nothingNext) }

        let next = kept[1]
        return .lines(now: nowLine, next: HearthGuideWords.next(name(next, oneSeries: series), at: clock(next.start, timeZone: timeZone)))
    }

    /// The guide is drawn only for a person the house says is Unfiltered, never on a pinned profile; with no answer yet
    /// nothing is drawn (script section 4 line 29: in Family mode there is no Live TV).
    static func shown(family: Bool?, pinned: Bool?) -> Bool {
        family == false && pinned != true
    }
}

/// Order DHA: the house's own record words are on no screen of the guide or the player (script section 4, line 33).
enum HearthGuideRecord {
    /// Upstream's Record buttons under the player's information, for a live channel the listing says can be recorded.
    static let shown = false
}
