//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthStopRules.swift: a stop time, its rules (order 2026-11-22-1240-DQC) [via Alfred seat]. Ours, MPL-2.0.
// Foundation only, so Hearth/Check compiles it: the script's words (USER-SCRIPT.md section 4, lines 43 to 48 and 54),
// the four lengths and the time each comes to, which lines a sheet lists, earlier or later, the pill's second part, the
// house's clock against the device's, the time left. The screens and the call: HearthStop.swift.
//

import Foundation

/// The script's words, letter for letter.
enum HearthStopWords {
    /// Line 44: the head of the sheet's part with none standing.
    static let head = "Stop time"
    static let pick = "Pick a time"
    static let set = "Set"
    /// Line 45: the sixth line, and the sentence under the lines.
    static let none = "No stop time"
    static let rule = "Earlier asks nothing. Later, or no stop time, asks the house PIN."
    /// Line 44: Unfiltered, and before a house PIN exists.
    static let levelFirst = "Pick a level first. A stop time is for Family mode."
    /// Line 48: a pinned profile's two sentences.
    static let takeOff = "To take one off again, ask Mom or Dad."
    static let more = "For more time, ask Mom or Dad."
    /// Line 54: the house out of reach, an adult's phone and a pinned profile.
    static let staysToo = "The stop time stays as it is too."
    static let pinnedOut = "Can't change the stop time right now. Ask Mom or Dad."

    /// Line 43 and 45: "Stops at 8:30 PM"; once the time has come, "Stopped at 8:30 PM".
    static func stops(_ clock: String) -> String {
        "Stops at \(clock)"
    }

    static func stopped(_ clock: String) -> String {
        "Stopped at \(clock)"
    }
}

/// One line of the sheet's stop part.
struct HearthStopLine: Equatable, Hashable {
    enum Kind: Equatable, Hashable {
        case length(Int)
        case pick
        case none
    }

    let kind: Kind
    let words: String
}

enum HearthStopRule {

    /// Line 44, in this order: the four lengths, in minutes, and their words.
    static let lengths: [(minutes: Int, words: String)] = [
        (30, "30 minutes"),
        (60, "1 hour"),
        (90, "1 hour 30 minutes"),
        (120, "2 hours"),
    ]

    /// "8:30 PM": the clock of a moment, in the device's time zone (the house's own words read the same in the house's zone).
    static func clock(_ at: TimeInterval, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: at))
        let h = c.hour ?? 0
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, c.minute ?? 0, h < 12 ? "AM" : "PM")
    }

    /// The first 05:00 after `now` (the house's next_five): exactly 05:00 is the next day's.
    static func nextFive(_ now: TimeInterval, timeZone: TimeZone = .current) -> TimeInterval {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let d = Date(timeIntervalSince1970: now)
        var c = cal.dateComponents([.year, .month, .day], from: d)
        c.hour = 5
        c.minute = 0
        c.second = 0
        guard var five = cal.date(from: c) else { return now + 86400 }

        if five.timeIntervalSince1970 <= now {
            five = cal.date(byAdding: .day, value: 1, to: five) ?? five.addingTimeInterval(86400)
        }
        return five.timeIntervalSince1970
    }

    /// The moment a length comes to, counted from now on the house's clock, to the whole second.
    static func at(minutes: Int, houseNow: TimeInterval) -> TimeInterval {
        (houseNow + TimeInterval(minutes * 60)).rounded(.down)
    }

    /// What stands, as the house said it: the moment, and whether it has come (the house's word, or the house's clock).
    struct Standing: Equatable {
        let at: TimeInterval
        let ends: TimeInterval?

        func stopped(houseNow: TimeInterval) -> Bool {
            houseNow >= at
        }

        /// Its 05:00 has come: it reads as none, before the house's pass has run.
        func ended(houseNow: TimeInterval) -> Bool {
            guard let ends else { return false }

            return houseNow >= ends
        }
    }

    /// The standing one, or nil: none, in Unfiltered, or ended at its 05:00.
    static func standing(family: Bool, stopAt: Int?, stopEnds: Int?, houseNow: TimeInterval) -> Standing? {
        guard family, let stopAt else { return nil }

        let s = Standing(at: TimeInterval(stopAt), ends: stopEnds.map(TimeInterval.init))
        return s.ended(houseNow: houseNow) ? nil : s
    }

    /// Line 43: the pill's second part, or nil when nothing shows with it.
    static func pillPart(_ s: Standing?, houseNow: TimeInterval, timeZone: TimeZone = .current) -> String? {
        guard let s else { return nil }

        let c = clock(s.at, timeZone: timeZone)
        return s.stopped(houseNow: houseNow) ? HearthStopWords.stopped(c) : HearthStopWords.stops(c)
    }

    /// The head of the stop part: line 44's "Stop time" with none standing, line 45's "Stops at" or "Stopped at".
    static func head(_ s: Standing?, houseNow: TimeInterval, timeZone: TimeZone = .current) -> String {
        pillPart(s, houseNow: houseNow, timeZone: timeZone) ?? HearthStopWords.head
    }

    /// Which lines the stop part lists. Line 44 with none standing; line 45 on an adult's own profile with one standing;
    /// line 48 on a pinned profile. Unfiltered (and before a house PIN) lists none. A length past the next 05:00 is not
    /// listed; on a pinned profile with one standing, only what ends before it, and "Pick a time" while a minute is left.
    static func lines(
        family: Bool,
        pinned: Bool,
        standing s: Standing?,
        houseNow: TimeInterval,
        timeZone: TimeZone = .current
    ) -> [HearthStopLine] {
        guard family else { return [] }

        let five = nextFive(houseNow, timeZone: timeZone)
        if pinned, let s, s.stopped(houseNow: houseNow) {
            return []
        }
        var out: [HearthStopLine] = []
        for l in lengths {
            let a = at(minutes: l.minutes, houseNow: houseNow)
            guard a <= five else { continue }

            if pinned, let s, a >= s.at {
                continue
            }
            out.append(HearthStopLine(kind: .length(l.minutes), words: l.words))
        }
        if !pinned || s == nil || (s!.at - houseNow) >= 120 {
            out.append(HearthStopLine(kind: .pick, words: HearthStopWords.pick))
        }
        if !pinned, s != nil {
            out.append(HearthStopLine(kind: .none, words: HearthStopWords.none))
        }
        return out
    }

    /// The sentence under the lines, or nil.
    static func under(family: Bool, pinned: Bool, standing s: Standing?) -> String? {
        guard family else { return HearthStopWords.levelFirst }

        if pinned {
            return s == nil ? HearthStopWords.takeOff : HearthStopWords.more
        }
        return s == nil ? nil : HearthStopWords.rule
    }

    /// "Pick a time"'s clock: from the next whole minute to the next 05:00, or on a pinned profile with one standing, to a
    /// minute before it. Nil when no minute is left to pick.
    static func pickRange(
        pinned: Bool,
        standing s: Standing?,
        houseNow: TimeInterval,
        timeZone: TimeZone = .current
    ) -> ClosedRange<TimeInterval>? {
        let first = (houseNow / 60).rounded(.down) * 60 + 60
        var last = nextFive(houseNow, timeZone: timeZone)
        if pinned, let s {
            last = min(last, ((s.at / 60).rounded(.up) - 1) * 60)
        }
        return first <= last ? first ... last : nil
    }

    /// A picked clock time to the whole minute it shows.
    static func picked(_ t: TimeInterval) -> TimeInterval {
        (t / 60).rounded(.down) * 60
    }

    enum Move: Equatable {
        /// None standing: one tap, nothing asked.
        case set
        /// Ends before the one standing: nothing asked.
        case earlier
        /// Ends after it, or "No stop time": the house PIN (order DQE). A pinned profile is never offered one.
        case later
        case lift
        /// The same time: nothing to do.
        case same
    }

    static func move(to at: TimeInterval?, standing s: Standing?) -> Move {
        guard let at else { return s == nil ? .same : .lift }
        guard let s else { return .set }

        if at < s.at {
            return .earlier
        }
        return at == s.at ? .same : .later
    }

    /// Set and earlier are sent with nothing asked. Later and lift are sent only from the PIN pad (order DQE: asksPIN).
    static func sends(_ m: Move) -> Bool {
        m == .set || m == .earlier
    }

    /// POST /media/stop's body for a set or an earlier time: the moment on the house's clock, whole seconds.
    static func body(at: TimeInterval) -> [String: Any] {
        ["at": Int(at)]
    }

    // MARK: the house's clock

    /// The house's clock less the device's, from one answer: its `now` against the device's clock when it came.
    static func offset(houseNow: Int, deviceNow: TimeInterval) -> TimeInterval {
        TimeInterval(houseNow) - deviceNow
    }

    static func houseNow(deviceNow: TimeInterval, offset: TimeInterval) -> TimeInterval {
        deviceNow + offset
    }

    /// The time left, in whole minutes, a part of a minute counted as a minute (line 49); 0 once the time has come.
    static func minutesLeft(_ s: Standing?, houseNow: TimeInterval) -> Int? {
        guard let s else { return nil }

        let left = s.at - houseNow
        return left <= 0 ? 0 : Int((left / 60).rounded(.up))
    }

    /// How a refusal of POST /media/stop reads under the stop part: the house's sentence, or line 4's when there is none.
    static func refusal(status: Int, server: String?, unreachable: String) -> String {
        guard status != 0, let server, !server.isEmpty, server != "bad body" else { return unreachable }

        return server
    }

    /// Line 54: what a tap on the pill reads with the house out of reach, under line 4's sentence.
    static func unreachableUnder(pinned: Bool, standing: Bool) -> String? {
        if pinned {
            return HearthStopWords.pinnedOut
        }
        return standing ? HearthStopWords.staysToo : nil
    }
}

// MARK: - Order 2026-11-22-1240-DQE [via Engineer]: later and lift on the house PIN; a pinned person's stop time from an

// adult's phone (USER-SCRIPT.md section 4, lines 45 to 48; section 5g group X). A boy never sees a PIN pad (script 1e):
// a pinned profile is never offered later or lift, and nothing on its screen draws the pad.

extension HearthStopWords {
    /// Line 46, under the pad: later, with the new time; lifting. The name is the person whose stop time it is.
    static func laterLine(_ clock: String, _ name: String) -> String {
        "Watching goes on until \(clock) on every screen signed in as \(name)."
    }

    static func liftLine(_ name: String) -> String {
        "This takes the stop time off every screen signed in as \(name)."
    }

    /// Line 46, going Unfiltered with a stop time standing: under line 8's sentence.
    static let alsoOff = "It also takes off the stop time."
    /// Line 47: the heading over a pinned person's rows, and a row.
    static let otherScreens = "Other screens"

    static func otherRow(_ name: String, _ clock: String, stopped: Bool) -> String {
        "\(name): \(stopped ? "stopped" : "stops") at \(clock)"
    }
}

/// One pinned person with a stop time, as the house lists it to an adult's device (GET /media/switch `others`).
struct HearthStopOther: Equatable, Hashable {
    let user: String
    let name: String
    /// Order DRF: nil for a screen with no stop time standing (a person's row always has one).
    let stopAt: Int?
    let stopEnds: Int?
    /// Order DRF: a screen that is not a person (`screen: true`, the living room TV of order DRB), and the house's line
    /// under its row ("Can't reach the TV. It may still be on."), drawn as given.
    var screen = false
    var line: String?

    /// The house's rows: a person with a stop time standing. A screen that is not a person is read by `screens`
    /// (order DRF), never here.
    static func parse(_ any: Any?) -> [HearthStopOther] {
        guard let rows = any as? [[String: Any]] else { return [] }

        return rows.compactMap { o in
            guard (o["screen"] as? Bool) != true, let user = o["user"] as? String, !user.isEmpty,
                  let at = (o["stop_at"] as? NSNumber)?.intValue else { return nil }

            let name = (o["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? HearthSwitchRule.person(user)
            return HearthStopOther(user: user, name: name, stopAt: at, stopEnds: (o["stop_ends"] as? NSNumber)?.intValue)
        }
    }

    /// Order DRF: the house's screen rows (`screen: true`), in the house's order, with or without a stop time. The name
    /// is the house's, as given: the app keeps no name of its own for a screen and none past the reading.
    static func screens(_ any: Any?) -> [HearthStopOther] {
        guard let rows = any as? [[String: Any]] else { return [] }

        return rows.compactMap { o in
            guard (o["screen"] as? Bool) == true, let user = o["user"] as? String, !user.isEmpty,
                  let name = o["name"] as? String, !name.isEmpty else { return nil }

            let line = (o["line"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return HearthStopOther(
                user: user,
                name: name,
                stopAt: (o["stop_at"] as? NSNumber)?.intValue,
                stopEnds: (o["stop_ends"] as? NSNumber)?.intValue,
                screen: true,
                line: line
            )
        }
    }

    /// Its stop time on the house's clock, or nil once its 05:00 has come (a pinned person is always in Family mode).
    func standing(houseNow: TimeInterval) -> HearthStopRule.Standing? {
        HearthStopRule.standing(family: true, stopAt: stopAt, stopEnds: stopEnds, houseNow: houseNow)
    }
}

extension HearthStopRule {

    /// Later and lift ask the house PIN (line 45); set and earlier never do.
    static func asksPIN(_ m: Move) -> Bool {
        m == .later || m == .lift
    }

    /// Whether this screen may draw the pad for a move: never on a pinned profile (script 1e, line 48).
    static func padFor(_ m: Move, pinned: Bool) -> Bool {
        asksPIN(m) && !pinned
    }

    /// The line under the pad (line 46), or nil for a move that asks nothing.
    static func padLine(_ m: Move, at: TimeInterval?, name: String, timeZone: TimeZone = .current) -> String? {
        switch m {
        case .later:
            at.map { HearthStopWords.laterLine(clock($0, timeZone: timeZone), name) }

        case .lift:
            HearthStopWords.liftLine(name)

        default:
            nil
        }
    }

    /// Line 46: under line 8's sentence when the pad is for Unfiltered and a stop time stands.
    static func unfilteredAlso(_ target: HearthLevel, standing: Bool) -> String? {
        target.unfiltered && standing ? HearthStopWords.alsoOff : nil
    }

    /// POST /media/stop's body: {at} or {lift: true}; with `for`, a pinned person's; the PIN only on later and lift.
    static func body(at: TimeInterval?, for who: String?, pin: String?, move: Move) -> [String: Any] {
        var b: [String: Any] = at.map { ["at": Int($0)] } ?? ["lift": true]
        if let who {
            b["for"] = who
        }
        if asksPIN(move), let pin {
            b["pin"] = pin
        }
        return b
    }

    /// How the house's answer to POST /media/stop reads: the switch's answer (a wrong PIN, the lock-out, line 3 before a
    /// PIN), but a 409 that is line 44's sentence stays that sentence, and a sentence of the house's own stays its own.
    static func answer(status: Int, server: String?) -> HearthSwitchRule.Answer {
        if status == 409, server == HearthStopWords.levelFirst {
            return .sentence(HearthStopWords.levelFirst)
        }
        if status == 400 {
            return .sentence(refusal(status: status, server: server, unreachable: HearthSwitchWords.unreachable))
        }
        return HearthSwitchRule.answer(status: status, server: server)
    }

    /// Line 47: the rows of an adult's sheet, at any level and in Unfiltered; none on a pinned profile, and a row whose
    /// 05:00 has come is gone. Each row's words with its time.
    static func otherRows(_ others: [HearthStopOther], pinned: Bool, houseNow: TimeInterval, timeZone: TimeZone = .current)
        -> [(other: HearthStopOther, words: String)]
    {
        guard !pinned else { return [] }

        return others.compactMap { o in
            guard let s = o.standing(houseNow: houseNow) else { return nil }

            return (o, HearthStopWords.otherRow(o.name, clock(s.at, timeZone: timeZone), stopped: s.stopped(houseNow: houseNow)))
        }
    }
}

// MARK: - Order 2026-11-22-1240-DQG [via Alfred seat]: what ends in time, the time left, and the lines of 50 and 51

extension HearthStopWords {

    /// Line 50, when nothing fits, where the rows were.
    static let nothingFits = "Nothing is short enough for the time left."
    /// Lines 50 and 51, under each.
    static let askParent = "Ask Mom or Dad."
    /// Line 51, where Play would be.
    static let tooLong = "This one is too long for the time left."
}

/// One rule, does it end in time (script section 4 line 50): a film's running time, less the place kept in it, ends by
/// the stop time on the house's clock. Every place a poster is offered asks it (HearthStopShelf.swift).
enum HearthStopFitRule {

    static let ticksPerSecond = 10_000_000.0

    /// What is left to watch of a film, in seconds: its running time less its kept place. Nil with no running time.
    static func secondsLeft(runTimeTicks: Int?, placeTicks: Int?) -> TimeInterval? {
        guard let run = runTimeTicks, run > 0 else { return nil }

        let place = min(max(placeTicks ?? 0, 0), run)
        return Double(run - place) / ticksPerSecond
    }

    /// Does it end in time. With no stop time standing, yes, whatever it is. With one, what is left of it ends at or
    /// before the stop time on the house's clock; a film with no running time does not fit, and once the time has come
    /// nothing does.
    static func endsInTime(runTimeTicks: Int?, placeTicks: Int?, stopAt: TimeInterval?, houseNow: TimeInterval) -> Bool {
        guard let stopAt else { return true }
        guard houseNow < stopAt, let left = secondsLeft(runTimeTicks: runTimeTicks, placeTicks: placeTicks) else {
            return false
        }

        return houseNow + left <= stopAt
    }

    /// A series' films that end in time: its tile stays while one does, and counts only those (line 50, as line 28).
    static func seriesFitting(_ films: [(runTimeTicks: Int?, placeTicks: Int?)], stopAt: TimeInterval?, houseNow: TimeInterval) -> Int {
        films.count(where: { endsInTime(runTimeTicks: $0.runTimeTicks, placeTicks: $0.placeTicks, stopAt: stopAt, houseNow: houseNow) })
    }

    /// The count a series' tile carries under a stop time: line 28's "<n> films" from two; one film that fits leaves
    /// the tile with no count line (the script writes no word for one), none leaves no tile.
    static func tileCount(_ fitting: Int) -> String? {
        fitting >= 2 ? "\(fitting) films" : nil
    }

    /// Line 49, the words of the time left, from the whole minutes left (a part of a minute counted as one): hours and
    /// minutes from an hour, minutes down to 6, then the last five, then "Last minute". Nil once the time has come.
    static func timeLeftWords(minutes m: Int) -> String? {
        if m <= 0 {
            return nil
        }
        if m >= 60 {
            let h = m / 60, r = m % 60
            let hours = h == 1 ? "1 hour" : "\(h) hours"
            if r == 0 {
                return "\(hours) left"
            }
            return "\(hours) \(r) \(r == 1 ? "minute" : "minutes") left"
        }
        if m > 5 {
            return "\(m) minutes left"
        }
        if m >= 2 {
            return "Last \(m) minutes"
        }
        return "Last minute"
    }

    /// The ribbon of the picked render (shelf-time-left-1): one fixed track, the ribbon its share of 90 minutes (nearly
    /// full at 1 hour 20 minutes, half at 45, a dash at 5, a dot at 2), never wider than the track.
    static let ribbonMinutes = 90.0

    static func ribbon(secondsLeft: TimeInterval) -> Double {
        min(1, max(0, secondsLeft / 60 / ribbonMinutes))
    }

    /// How often the shelf asks the rule again while a stop time stands: a poster that no longer fits is gone within
    /// a minute (line 50), here within this many seconds once no finger is on the screen.
    static let askEvery: TimeInterval = 10
    /// A finger held on the screen holds the rows as they are, at most this long (a touch the system never ended).
    static let holdAtMost: TimeInterval = 45
}

// MARK: - Order 2026-11-22-1345-DRF [via Engineer]: the living room TV's row on an adult's sheet (USER-SCRIPT.md section 4,

// lines 55 to 57; section 5a, steps TV-1 to TV-9). The row is the house's and so is its name; the app keeps neither.

extension HearthStopWords {

    /// Line 55: the TV's row. With none standing, its name and nothing with it; with one, line 47's shape.
    static func screenRow(_ name: String, _ clock: String?, stopped: Bool) -> String {
        guard let clock else { return name }

        return otherRow(name, clock, stopped: stopped)
    }

    /// Line 57, under the pad: later, with the new time; lifting. `screen` is the set as a sentence names it.
    static func screenLaterLine(_ clock: String, _ screen: String) -> String {
        "Watching goes on until \(clock) on \(screen)."
    }

    static func screenLiftLine(_ screen: String) -> String {
        "This takes the stop time off \(screen)."
    }

    /// The house's name inside a sentence: "Living room TV" is "the living room TV" (line 57); the first letter only is
    /// lowered, so "TV" stays as the house wrote it.
    static func screenInSentence(_ name: String) -> String {
        guard let first = name.first else { return name }

        return "the " + first.lowercased() + name.dropFirst()
    }
}

extension HearthStopRule {

    /// Line 55: the screen rows of an adult's sheet, first under "Other screens", at any level and in Unfiltered, with or
    /// without a stop time; none on a pinned profile. Each row's words: the name alone with none standing (and after its
    /// 05:00), else "stops at" or "stopped at" with its time.
    static func screenRows(_ screens: [HearthStopOther], pinned: Bool, houseNow: TimeInterval, timeZone: TimeZone = .current)
        -> [(other: HearthStopOther, words: String)]
    {
        guard !pinned else { return [] }

        return screens.filter(\.screen).map { o in
            let s = o.standing(houseNow: houseNow)
            return (
                o,
                HearthStopWords.screenRow(
                    o.name,
                    s.map { clock($0.at, timeZone: timeZone) },
                    stopped: s?.stopped(houseNow: houseNow) ?? false
                )
            )
        }
    }

    /// The line under the pad: a screen's (line 57) or a person's (line 46), or nil for a move that asks nothing.
    static func padLine(_ m: Move, at: TimeInterval?, name: String, screen: Bool, timeZone: TimeZone = .current) -> String? {
        guard screen else { return padLine(m, at: at, name: name, timeZone: timeZone) }

        let said = HearthStopWords.screenInSentence(name)
        switch m {
        case .later:
            return at.map { HearthStopWords.screenLaterLine(clock($0, timeZone: timeZone), said) }

        case .lift:
            return HearthStopWords.screenLiftLine(said)

        default:
            return nil
        }
    }
}

// MARK: - Order DQI: the end (section 4 lines 52 to 54; Job 12 items 5 and 6) [via Archiver]

extension HearthStopWords {
    /// Line 53: the closing screen's two lines, and the third when a film was playing or paused at that moment.
    static let allDone = "All done for now."
    static let askMore = "Ask Mom or Dad for more time."
    static let placeSaved = "Your place is saved."
}

enum HearthStopEndRule {

    /// The watch looks once a second: a film playing at the time is paused and closed within this.
    static let watchEvery: TimeInterval = 1
    /// While a film plays under a stop time, or the closing screen stands, the house is asked this often, so a time moved
    /// earlier or later on another screen, or lifted, is read in time (the shelf's own read is every 30 s).
    static let readEvery: TimeInterval = 10

    /// Line 52: under a stop time nothing follows by itself, whatever the person's next-episode setting; with none, the
    /// setting rules as it did before.
    static func nextPlaysByItself(standing: Bool, setting: Bool) -> Bool {
        !standing && setting
    }

    /// Nothing starts that would end past the stop time, by any way in: what is left from where it starts ends by then,
    /// the one rule of the shelf (HearthStopFitRule). With no stop time, anything starts.
    static func mayStart(runTimeTicks: Int?, startTicks: Int?, stopAt: TimeInterval?, houseNow: TimeInterval) -> Bool {
        HearthStopFitRule.endsInTime(runTimeTicks: runTimeTicks, placeTicks: startTicks, stopAt: stopAt, houseNow: houseNow)
    }

    enum Closing: Equatable {
        case none
        /// The time has come.
        case time
        /// A film played under this stop time has ended and nothing else fits.
        case ended
    }

    /// Line 53: when the closing screen draws. `endedUnder` is the stop time a film last ended under, if any.
    static func closing(stopAt: TimeInterval?, houseNow: TimeInterval, endedUnder: TimeInterval?, nothingFits: Bool) -> Closing {
        guard let stopAt else { return .none }

        if houseNow >= stopAt {
            return .time
        }
        if let endedUnder, endedUnder == stopAt, nothingFits {
            return .ended
        }
        return .none
    }

    /// Line 53: a film playing or paused at the time is paused and closed, and the third line shows.
    static func closesPlayer(stopAt: TimeInterval?, houseNow: TimeInterval, playing: Bool) -> Bool {
        guard playing, let stopAt else { return false }

        return houseNow >= stopAt
    }

    /// What the device keeps of the last stop time it read, so the closing screen stands after Watch is closed and opened,
    /// after a restart, and with nothing connected, until its 05:00.
    struct Kept: Codable, Equatable {
        var stopAt: Int
        var stopEnds: Int?
        /// The house's clock less the device's when it was read.
        var offset: TimeInterval
        /// The stop time a film last ended under.
        var endedUnder: Int?
    }

    /// The kept stop time from a reading: none with none standing (none, Unfiltered, ended at its 05:00). A film's end
    /// kept under the same stop time stays; under another it goes.
    static func keep(stopAt: Int?, stopEnds: Int?, family: Bool, offset: TimeInterval, houseNow: TimeInterval, was: Kept?) -> Kept? {
        guard let s = HearthStopRule.standing(family: family, stopAt: stopAt, stopEnds: stopEnds, houseNow: houseNow), let stopAt else {
            return nil
        }

        return Kept(
            stopAt: stopAt,
            stopEnds: s.ends.map { Int($0) },
            offset: offset,
            endedUnder: was?.stopAt == stopAt ? was?.endedUnder : nil
        )
    }

    /// Line 54: the kept stop time holds, counted on the device's own clock with the offset it was read with, until its
    /// 05:00 (or, with no end given, the next 05:00 after it).
    static func keptStanding(_ k: Kept?, deviceNow: TimeInterval, timeZone: TimeZone = .current) -> HearthStopRule.Standing? {
        guard let k else { return nil }

        let ends = TimeInterval(k.stopEnds ?? Int(next0500(after: TimeInterval(k.stopAt), timeZone: timeZone)))
        let house = deviceNow + k.offset
        return house >= ends ? nil : HearthStopRule.Standing(at: TimeInterval(k.stopAt), ends: ends)
    }

    /// The next 05:00 after a moment, by the given zone.
    static func next0500(after t: TimeInterval, timeZone: TimeZone = .current) -> TimeInterval {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let d = Date(timeIntervalSince1970: t)
        var c = cal.dateComponents([.year, .month, .day], from: d)
        c.hour = 5
        c.minute = 0
        c.second = 0
        let five = cal.date(from: c) ?? d
        return (five > d ? five : cal.date(byAdding: .day, value: 1, to: five) ?? five).timeIntervalSince1970
    }
}
