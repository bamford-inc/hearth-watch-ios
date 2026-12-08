//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthStopPin.swift: later and lift on the house PIN, and a pinned person's stop time from an adult's phone
// (order 2026-11-22-1240-DQE) [via Engineer]. Ours, MPL-2.0. The house guards both (order DQA: POST /media/stop {at |
// lift, for, pin}; a wrong PIN counts with Unfiltered's, a pinned device's later and lift are refused). Drawn to order
// DPY's picked render sheet-standing-3 (and its iPhone version): the tapped line in the ember wash, the PIN pad as built
// under the stop part with its own line, "Other screens" over one row a pinned person. A boy never sees a PIN pad
// (script 1e): this file's pad is drawn only by a stop part that is not pinned (HearthStopRule.padFor). The PIN lives in
// the pad's digits until the call returns, as HearthSwitch holds none.
//

import SwiftUI

// MARK: - One pad at a time on the sheet

/// Which pad the sheet shows: the picker's for a level ("level"), or a stop part's ("stop:self", "stop:<user>"). A tap
/// that draws one pad puts the other away. Holds no digit.
@MainActor
final class HearthPadOwner: ObservableObject {

    static let shared = HearthPadOwner()

    @Published
    var owner: String?

    /// Order DVQ (walk DVF step 233): the anchor under a pad or a clock that has just come; the sheet scrolls to it.
    @Published
    var reveal: String?

    private init() {}
}

/// Order DVQ: drawn under a pad or a clock; its coming asks the sheet to bring it onto the screen.
struct HearthPadEnd: View {

    let id: String

    var body: some View {
        Color.clear
            .frame(height: 1)
            .id("hw.end." + id)
            .onAppear { HearthPadOwner.shared.reveal = "hw.end." + id }
    }
}

// MARK: - The call

extension HearthSwitch {

    /// POST /media/stop: a time (`at`) or a lift (nil), the caller's own or, with `who`, a pinned person's. The PIN rides
    /// only later and lift, lives in this call's arguments only and is never logged.
    func stopMove(at: TimeInterval?, for who: String?, pin: String?, move: HearthStopRule.Move) async -> HearthSwitchRule.Answer {
        guard let m = HearthHousehold.shared.current() else { return .sentence(HearthSwitchWords.unreachable) }

        AppHealth.begin("stop")
        let body = HearthStopRule.body(at: at, for: who, pin: pin, move: move)
        let (status, data) = await Self.call("POST", path: "media/stop", token: m.token, body: body)
        let server = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["error"] as? String
        let answer = HearthStopRule.answer(status: status, server: server)
        HearthLog.line("stop: a stop time moved (\(who == nil ? "own" : "another's")), answered \(status)")
        #if DEBUG
        NSLog("%@", "HWSTOP move kind=\(move) for=\(who == nil ? "self" : "other") status=\(status)")
        #endif
        switch answer {
        case .done:
            AppHealth.finish("stop")
            took(data, why: "stop")

        case let .locked(sentence):
            AppHealth.failed("stop", detail: "locked")
            lock(until: HearthSwitchRule.lockedUntil(sentence, now: Date()))

        case .wrong:
            AppHealth.failed("stop", detail: "wrong")

        case .sentence:
            AppHealth.failed("stop", detail: "\(status)")
        }
        return answer
    }
}

extension HearthSwitch {

    /// Order GAS: a person outside the house moves their own stop time later or lifts it: POST /media/stop with no PIN
    /// and no `for` (the house's fence, order GAC, lets that phone ask its own stop time only).
    func stopOwn(at: TimeInterval?, move: HearthStopRule.Move) async -> HearthSwitchRule.Answer {
        await stopMove(at: at, for: nil, pin: nil, move: move)
    }
}

// MARK: - What a stop part asks the pad for

struct HearthStopAsk: Equatable {
    let move: HearthStopRule.Move
    /// The new time, or nil for a lift.
    let at: TimeInterval?
}

// MARK: - The pad, for later and for lifting (line 46)

/// The PIN pad as built, under a stop part that is not pinned, with line 46's line. The right PIN sends the move and the
/// sheet closes; a wrong PIN and the lock-out read line 3's words, the house's, and the stop time stands as it was.
struct HearthStopAskPad: View {

    let ask: HearthStopAsk
    /// A pinned person's user, or nil for the caller's own stop time.
    let who: String?
    /// The name under the pad: the person whose stop time it is, or the screen's (order DRF).
    let name: String
    /// Order DRF: a screen that is not a person (the living room TV): line 57's line, not line 46's.
    var screen = false
    let done: () -> Void

    @ObservedObject
    private var sw = HearthSwitch.shared

    /// The digits typed so far: the dots show their count only; emptied when the call returns.
    @State
    private var digits = ""
    @State
    private var line: String?
    @State
    private var busy = false

    var body: some View {
        VStack(spacing: 0) {
            if let line {
                Text(line)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(HearthPalette.ember)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                    .accessibilityIdentifier("hw.stop.line")
            }
            HearthPinPad(
                count: digits.count,
                lines: [("hw.pad.reach", HearthStopRule.padLine(ask.move, at: ask.at, name: name, screen: screen) ?? "")],
                disabled: busy || sw.locked
            ) { press($0) }
        }
        .screenTiming("stop-pad")
        .onAppear {
            if sw.locked, let until = sw.lockedUntil {
                line = HearthSwitchWords.lockedLine(until)
            }
            #if DEBUG
            NSLog("%@", "HWSTOP pad up kind=\(ask.move) for=\(who == nil ? "self" : "other")")
            #endif
        }
    }

    private func press(_ k: String) {
        guard !busy, !sw.locked else { return }

        if k == "<" {
            digits = String(digits.dropLast())
            return
        }
        guard digits.count < 4 else { return }

        digits += k
        if digits.count == 4 {
            send()
        }
    }

    private func send() {
        busy = true
        let typed = digits
        Task {
            let answer = await sw.stopMove(at: ask.at, for: who, pin: typed, move: ask.move)
            digits = "" // the PIN is not kept past the call
            busy = false
            switch answer {
            case .done:
                HearthPadOwner.shared.owner = nil
                done()

            case let .wrong(s), let .locked(s), let .sentence(s):
                line = s
            }
        }
    }
}

// MARK: - A pinned person's stop time, on an adult's phone (line 47)

/// "Other screens" over one row a pinned person with a stop time; nothing with none. A tap on a row opens that person's
/// stop part under it: the five choices and "No stop time", line 45's sentence; later and lift on this phone's pad.
/// Order DRF: first, one row a screen that is not a person (the living room TV, line 55), there with or without a stop
/// time, so on an adult's phone the heading is always there; its name and its line under the row are the house's.
struct HearthStopOthers: View {

    let done: () -> Void

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var open: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let rows = HearthOutsideShelf.otherRows( // order GAS: no living room TV and no other person outside the house
                HearthStopRule.screenRows(
                    sw.reading?.screens ?? [],
                    pinned: sw.reading?.pinned ?? true,
                    houseNow: HearthStopClock.houseNow
                ) + HearthStopRule.otherRows(
                    sw.reading?.others ?? [],
                    pinned: sw.reading?.pinned ?? true,
                    houseNow: HearthStopClock.houseNow
                ),
                outside: HearthOutsideShelf.isOutside
            )
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HearthPalette.hairline
                        .frame(height: 1)
                        .padding(.top, 18)
                    Text(HearthStopWords.otherScreens)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(HearthPalette.ink)
                        .padding(.horizontal, 4)
                        .padding(.top, 16)
                        .padding(.bottom, 10)
                        .accessibilityIdentifier("hw.stop.others")
                    ForEach(rows, id: \.other.user) { row in
                        Button {
                            open = open == row.other.user ? nil : row.other.user
                        } label: {
                            HStack {
                                Text(row.words)
                                    .font(.system(size: 18))
                                    .foregroundStyle(HearthPalette.ink)
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                        .accessibilityIdentifier(row.other.screen ? "hw.stop.screen" : "hw.stop.other")
                        .accessibilityLabel(row.words)
                        .padding(.bottom, 8)
                        // order DRF: the house's line under a screen's row, as given (line 59)
                        if let line = row.other.line {
                            Text(line)
                                .font(.system(size: 15))
                                .foregroundStyle(HearthPalette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 4)
                                .padding(.bottom, 8)
                                .accessibilityIdentifier("hw.stop.screen.line")
                        }
                        if open == row.other.user {
                            HearthStopPart(pinned: false, other: row.other, done: done)
                                .padding(.bottom, 8)
                        }
                    }
                }
            }
        }
    }
}
