//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthStop.swift: a stop time, set from the pill and moved earlier (order 2026-11-22-1240-DQC) [via Alfred
// seat]. Ours, MPL-2.0. The house holds it (order DQA: GET /media/switch's stop_at, stop_clock, stopped, stop_ends and
// now; POST /media/stop). The app reads it with every read of the switch it already makes (on open, every 30 s on screen,
// on each return), keeps the house's clock against the device's from each answer, and counts on the house's clock. The
// sheet's stop part is drawn to order DPY's picked renders (sheet-none-1, sheet-standing-3 and their iPhone versions):
// a head over one cream card of divided rows, the time each comes to at the right in the quiet ink, the sentence under
// it. In this build a stop time is shown and holds nothing: no shelf and no play reads it (orders DQG and DQI); later
// and lifting are listed and send nothing until the PIN pad of order DQE. The rules: HearthStopRules.swift.
// Order 2026-11-22-1240-DQE [via Engineer]: later and lifting draw the PIN pad (HearthStopPin.swift) under an adult's
// own part and under a pinned person's part on an adult's phone; a pinned profile's part never draws it.
//

import SwiftUI

// MARK: - The house's clock

@MainActor
enum HearthStopClock {

    /// The house's clock less the device's, from the last answer that carried `now`.
    private(set) static var offset: TimeInterval = 0
    private(set) static var known = false

    /// The device's own clock. Debug only: `-hwClockSkew <seconds>` puts it that far wrong, so the walk can show the
    /// time is counted on the house's clock.
    static var deviceNow: TimeInterval {
        #if DEBUG
        let skew = UserDefaults.standard.double(forKey: "hwClockSkew")
        return Date().timeIntervalSince1970 + skew
        #else
        return Date().timeIntervalSince1970
        #endif
    }

    /// Order DVQ: before any answer, the offset the device kept with its stop time (never over a house answer).
    static func seed(offset o: TimeInterval) {
        if !known {
            offset = o
        }
    }

    static var houseNow: TimeInterval {
        HearthStopRule.houseNow(deviceNow: deviceNow, offset: offset)
    }

    static func took(houseNow: Int?) {
        guard let houseNow else { return }

        offset = HearthStopRule.offset(houseNow: houseNow, deviceNow: deviceNow)
        known = true
    }
}

@MainActor
extension HearthSwitch.Reading {

    /// The one standing, on the house's clock, or nil.
    var stop: HearthStopRule.Standing? {
        HearthStopRule.standing(family: family, stopAt: stopAt, stopEnds: stopEnds, houseNow: HearthStopClock.houseNow)
    }
}

// MARK: - The call

extension HearthSwitch {

    enum StopAnswer: Equatable {
        case done
        case sentence(String)
    }

    /// POST /media/stop {at}: a set, or an earlier time. Nothing is asked and no PIN rides it. Order DQE: with `who`, a
    /// pinned person's, from an adult's phone ({at, for}).
    func stop(at: TimeInterval, for who: String? = nil) async -> StopAnswer {
        guard let m = HearthHousehold.shared.current() else { return .sentence(HearthSwitchWords.unreachable) }

        AppHealth.begin("stop")
        let started = Date()
        var body = HearthStopRule.body(at: at)
        if let who {
            body["for"] = who
        }
        let (status, data) = await Self.call("POST", path: "media/stop", token: m.token, body: body)
        let server = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["error"] as? String
        HearthLog.line("stop: a stop time sent, answered \(status)")
        #if DEBUG
        NSLog("%@", "HWSTOP send at=\(Int(at)) status=\(status) ms=\(Int(Date().timeIntervalSince(started) * 1000))")
        #endif
        guard status == 200 else {
            AppHealth.failed("stop", detail: "\(status)")
            return .sentence(HearthStopRule.refusal(status: status, server: server, unreachable: HearthSwitchWords.unreachable))
        }

        AppHealth.finish("stop")
        took(data, why: "stop")
        return .done
    }
}

// MARK: - The pill's second part (line 43)

/// "Stops at 8:30 PM", or "Stopped at 8:30 PM" once the time has come, beside the pill's own words; nothing with none.
struct HearthStopPillPart: View {

    let reading: HearthSwitch.Reading

    /// The pill's type and inset while the part shows: both parts and the gear fit an iPhone's bar.
    static let size: CGFloat = 14
    static let inset: CGFloat = 11

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let words = HearthStopRule.pillPart(reading.stop, houseNow: HearthStopClock.houseNow) {
                HStack(spacing: 0) {
                    HearthPalette.hairline.frame(width: 1)
                    Text(words)
                        .font(.system(size: Self.size, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, Self.inset)
                        .padding(.vertical, 8)
                        .background(HearthPalette.emberWash.opacity(0.6))
                }
            }
        }
    }
}

// MARK: - The sheet's stop part (lines 44, 45 and 48)

struct HearthStopPart: View {

    /// A pinned profile's part: only what makes the night shorter (line 48).
    let pinned: Bool
    /// Order DQE: a pinned person's part on an adult's phone (line 47), or nil for the screen's own. Order DRF: or a
    /// screen that is not a person (the living room TV, line 56): its row is its head, its pad line is line 57's.
    var other: HearthStopOther?
    /// Called when a set or an earlier time is done: the sheet closes.
    let done: () -> Void

    @ObservedObject
    private var sw = HearthSwitch.shared
    @ObservedObject
    private var pads = HearthPadOwner.shared
    /// Order DQE: the later or lift waiting for the PIN pad, never on a pinned profile.
    @State
    private var ask: HearthStopAsk?

    private var padKey: String {
        "stop:" + (other?.user ?? "self")
    }

    /// The person whose stop time it is, by the name under the pad.
    private var name: String {
        other?.name ?? HearthSwitchRule.person(sw.reading?.user)
    }

    @State
    private var picking = false
    @State
    private var picked = Date()
    @State
    private var line: String?
    @State
    private var busy = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            content(houseNow: HearthStopClock.houseNow)
        }
    }

    @ViewBuilder
    private func content(houseNow: TimeInterval) -> some View {
        let r = sw.reading
        // order DQE: a pinned person's part reads that person's stop time (always Family mode); its row is its head
        // order DVQ (walk DVF step 260): before a house PIN exists, no stop time is offered (line 44)
        let family = other != nil || ((r?.family ?? false) && (r?.pinSet ?? false))
            // order GAS: a person outside the house has no PIN anywhere: their own lines show in Family mode
            || HearthOutsideShelf.stopLines(family: r?.family ?? false, pinSet: r?.pinSet ?? false, outside: HearthOutsideShelf.isOutside)
        let s = other.map { $0.standing(houseNow: houseNow) } ?? r?.stop
        let lines = HearthStopRule.lines(family: family, pinned: pinned, standing: s, houseNow: houseNow)

        VStack(alignment: .leading, spacing: 0) {
            if other == nil {
                Text(HearthStopRule.head(family ? s : nil, houseNow: houseNow))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .padding(.top, 22)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("hw.stop.head")
            }

            if !lines.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.element) { i, l in
                        if i > 0 {
                            HearthPalette.hairline.frame(height: 1)
                        }
                        row(l, houseNow: houseNow, standing: s)
                        if l.kind == .pick, picking {
                            clock(houseNow: houseNow, standing: s)
                            HearthPadEnd(id: padKey + ".clock")
                        }
                    }
                }
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            if let under = HearthOutsideShelf.under( // order GAS: no line about a PIN outside the house
                HearthStopRule.under(family: family, pinned: pinned, standing: s),
                pinLine: HearthStopWords.rule,
                outside: HearthOutsideShelf.isOutside
            ) {
                Text(under)
                    .font(.system(size: 15))
                    .foregroundStyle(HearthPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 10)
                    .accessibilityIdentifier(other == nil ? "hw.stop.under" : "hw.other.under")
            }

            if let line {
                Text(line)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(HearthPalette.ember)
                    .padding(.horizontal, 4)
                    .padding(.top, 10)
                    .accessibilityIdentifier(other == nil ? "hw.stop.line" : "hw.other.line")
            }

            // order DQE: later and lift on the PIN pad, under the part (render sheet-standing-3); never on a pinned profile
            if let ask, pads.owner == padKey, HearthStopRule.padFor(ask.move, pinned: pinned) {
                HearthStopAskPad(ask: ask, who: other?.user, name: name, screen: other?.screen ?? false, done: done)
                    .id(padKey + String(Int(ask.at ?? 0)))
                HearthPadEnd(id: padKey + String(Int(ask.at ?? 0)))
            }
        }
    }

    /// The tapped line waiting for the PIN, in the ember wash (render sheet-standing-3).
    private func waiting(_ l: HearthStopLine, at: TimeInterval?) -> Bool {
        guard let ask, pads.owner == padKey else { return false }

        switch l.kind {
        case .length:
            return ask.move == .later && ask.at.map { HearthStopRule.clock($0) } == at.map { HearthStopRule.clock($0) }

        case .none:
            return ask.move == .lift

        case .pick:
            return false
        }
    }

    private func row(_ l: HearthStopLine, houseNow: TimeInterval, standing s: HearthStopRule.Standing?) -> some View {
        let at: TimeInterval? = {
            if case let .length(m) = l.kind {
                return HearthStopRule.at(minutes: m, houseNow: houseNow)
            }
            return nil
        }()
        let beside = at.map { HearthStopRule.clock($0) }

        return Button {
            tap(l, standing: s)
        } label: {
            HStack {
                Text(l.words)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.ink)
                Spacer()
                if let beside {
                    Text(beside)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.secondary)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 50)
            .contentShape(Rectangle())
            .background(waiting(l, at: at) ? HearthPalette.emberWash : Color.clear)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier((other == nil ? "hw.stop." : "hw.other.") + (l.kind == .pick ? "pick" : "row"))
        .accessibilityLabel(l.words)
        .accessibilityValue(beside ?? "")
    }

    @ViewBuilder
    private func clock(houseNow: TimeInterval, standing s: HearthStopRule.Standing?) -> some View {
        if let range = HearthStopRule.pickRange(pinned: pinned, standing: s, houseNow: houseNow) {
            let dates = Date(timeIntervalSince1970: range.lowerBound) ... Date(timeIntervalSince1970: range.upperBound)
            VStack(spacing: 8) {
                HearthPalette.hairline.frame(height: 1)
                DatePicker("", selection: $picked, in: dates, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("hw.stop.clock")
                Button {
                    send(
                        HearthStopRule.picked(min(max(picked.timeIntervalSince1970, range.lowerBound), range.upperBound)),
                        standing: s
                    )
                } label: {
                    Text(HearthStopWords.set)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(HearthPalette.card)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(HearthPalette.done, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
                .accessibilityIdentifier("hw.stop.set")
            }
        }
    }

    private func tap(_ l: HearthStopLine, standing s: HearthStopRule.Standing?) {
        line = nil
        switch l.kind {
        case let .length(m):
            send(HearthStopRule.at(minutes: m, houseNow: HearthStopClock.houseNow), standing: s)

        case .pick:
            if !picking, let range = HearthStopRule.pickRange(pinned: pinned, standing: s, houseNow: HearthStopClock.houseNow) {
                picked = Date(timeIntervalSince1970: range.lowerBound)
            }
            picking.toggle()

        case .none:
            // order DQE: lifting asks the house PIN, on this screen's pad (never a pinned profile's)
            begin(.lift, at: nil)
        }
    }

    /// Order DQE: later or lift draws the pad; a pinned profile never does, and before a house PIN line 3's sentence.
    private func begin(_ move: HearthStopRule.Move, at: TimeInterval?) {
        // order GAS: a person outside the house moves their own stop time later or lifts it with nothing asked
        if other == nil, !HearthOutsideShelf.asksPIN(HearthStopRule.asksPIN(move), outside: HearthOutsideShelf.isOutside) {
            freeMove(move, at: at)
            return
        }
        guard HearthStopRule.padFor(move, pinned: pinned) else { return }
        guard sw.reading?.pinSet == true else {
            ask = nil
            line = HearthSwitchWords.notArmed
            return
        }

        line = nil
        picking = false
        ask = HearthStopAsk(move: move, at: at)
        pads.owner = padKey
    }

    /// Order GAS: later or lift on the person's own profile, outside the house: sent as it is, no PIN, no pad.
    private func freeMove(_ move: HearthStopRule.Move, at: TimeInterval?) {
        ask = nil
        line = nil
        busy = true
        Task {
            let answer = await sw.stopOwn(at: at, move: move)
            busy = false
            switch answer {
            case .done:
                picking = false
                done()

            case let .sentence(s), let .locked(s), let .wrong(s):
                line = s
            }
        }
    }

    private func send(_ at: TimeInterval, standing s: HearthStopRule.Standing?) {
        let move = HearthStopRule.move(to: at, standing: s)
        if move == .same {
            done()
            return
        }
        // order DQE: later asks the house PIN on the pad; set and earlier are sent with nothing asked
        guard HearthStopRule.sends(move) else {
            begin(move, at: at)
            return
        }

        ask = nil
        busy = true
        Task {
            let answer = await sw.stop(at: at, for: other?.user)
            busy = false
            switch answer {
            case .done:
                picking = false
                done()

            case let .sentence(s):
                line = s
            }
        }
    }
}

// MARK: - A pinned profile's sheet (line 48): its sentence, then the stop part

struct HearthStopPinnedSheet: View {

    let sentence: String

    @Environment(\.dismiss)
    private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(sentence)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("hw.pill.note")
                HearthStopPart(pinned: true) { dismiss() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(28)
        .screenTiming("stop-pinned")
    }
}

// MARK: - The Debug line of each read: the house's clock, the stop time, the time left the app holds

@MainActor
enum HearthStopLog {

    static func read(_ r: HearthSwitch.Reading, why: String) {
        #if DEBUG
        let h = HearthStopClock.houseNow
        let s = r.stop
        let left = HearthStopRule.minutesLeft(s, houseNow: h).map(String.init) ?? "none"
        let at = s.map { String(Int($0.at)) } ?? "none"
        let part = HearthStopRule.pillPart(s, houseNow: h) ?? ""
        let rest = "device=\(Int(HearthStopClock.deviceNow)) house=\(Int(h)) stop_at=\(at) left_min=\(left) part='\(part)'"
        NSLog("%@", "HWSTOP read why=\(why) " + rest)
        #endif
    }
}
