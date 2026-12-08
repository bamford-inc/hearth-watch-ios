//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthSwitch.swift: the switch in the app (order 2026-11-15-1914-CGK, W8) [via Ultra]. Ours, MPL-2.0.
// HearthSwitch reads GET /media/switch on open, every 30 s on screen and on every return, and posts POST /media/switch;
// it holds no PIN after a call returns. The pill on the home (order CGF's first-ranked render, home-pill-2: top left,
// the gear top right), the picker and the PIN pad (order CFV's pick, picker-pin-2), the search and link sentences of
// Family mode. The rules: HearthSwitchRules.swift.
// Order 2026-11-22-1240-DQC [via Alfred seat]: each read also takes the stop time and the house's clock (HearthStop.swift);
// the pill shows the stop time's part beside its words, the picker carries the stop part under the levels, and a pinned
// profile's tap opens its sentence over the stop part.
// Order 2026-11-22-1240-DQE [via Engineer]: each read also takes `others` (a pinned person's stop time, on an adult's
// device); the pad as built is HearthPinPad, drawn by the picker for a level and by the stop part for later and lift, one
// at a time; going Unfiltered with a stop time standing says it also takes it off; "Other screens" under the stop part.
// Order 2026-11-22-1345-DRF [via Engineer]: each read also takes the house's screen rows (`screens`, the living room TV),
// drawn first under "Other screens" (HearthStopPin.swift).
//

import FactoryKit
import SwiftUI

// MARK: - The house's answer and the calls

@MainActor
final class HearthSwitch: ObservableObject {

    static let shared = HearthSwitch()

    struct Reading: Equatable {
        var user: String?
        var mode: String?
        var level: String?
        var until: Int?
        var pinSet = false
        var armed = false
        var pinned = false
        /// Order DQC: the stop time standing (the house's seconds), its 05:00 end, and the house's clock of the answer.
        var stopAt: Int?
        var stopEnds: Int?
        var houseNow: Int?
        /// Order DQE: each pinned person with a stop time, as the house lists them to an adult's device.
        var others: [HearthStopOther] = []
        /// Order DRF: each screen that is not a person this device may move (the living room TV), with or without a stop
        /// time, as the house lists them first in `others`; the house's name, kept only as long as this reading.
        var screens: [HearthStopOther] = []
        /// Order GAR: the kind the house's answer carries (`outside`: a let-in person outside the house), and the level
        /// words that person may pick (the house's `words`, up to the level the owner set).
        var outside = false
        var words: [String] = []

        static func parse(_ data: Data?) -> Reading? {
            guard let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["mode"] != nil else {
                return nil
            }

            return Reading(
                user: o["user"] as? String,
                mode: o["mode"] as? String,
                level: o["level"] as? String,
                until: (o["until"] as? NSNumber)?.intValue,
                pinSet: o["pin_set"] as? Bool ?? false,
                armed: o["armed"] as? Bool ?? false,
                pinned: o["pinned"] as? Bool ?? false,
                stopAt: (o["stop_at"] as? NSNumber)?.intValue,
                stopEnds: (o["stop_ends"] as? NSNumber)?.intValue,
                houseNow: (o["now"] as? NSNumber)?.intValue,
                others: HearthStopOther.parse(o["others"]),
                screens: HearthStopOther.screens(o["others"]),
                outside: o["outside"] as? Bool ?? false, // order GAR
                words: o["words"] as? [String] ?? []
            )
        }

        var pill: String {
            HearthSwitchRule.pill(mode: mode, level: level, until: until)
        }

        var family: Bool {
            mode != "unfiltered"
        }

        fileprivate var shape: String {
            "\(mode ?? "-")|\(level ?? "-")"
        }
    }

    /// The last answer of the house; nil before the first.
    @Published
    private(set) var reading: Reading?
    /// Moves on every change of mode or level, read or made here: the home asks for its rows again.
    @Published
    private(set) var generation = 0
    /// This phone's pad is locked until then (the server's lock-out, per device).
    @Published
    private(set) var lockedUntil: Date?

    private static let lockKey = "hearth.switch.lockedUntil"

    private init() {
        let t = UserDefaults.standard.double(forKey: Self.lockKey)
        lockedUntil = t > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: t) : nil
    }

    var locked: Bool {
        if let lockedUntil, lockedUntil > Date() {
            return true
        }
        return false
    }

    /// An answer of GET /media/switch (the gate's, on open and return, or this class's own read).
    func took(_ data: Data?, why: String) {
        guard let r = Reading.parse(data) else { return }

        let changed = reading.map { $0.shape != r.shape } ?? false
        HearthStopClock.took(houseNow: r.houseNow)
        reading = r
        HearthOutsideShelf.answered = r.outside // order GAS: the kind the house's answer carries
        if let data {
            UserDefaults.standard.set(data, forKey: Self.lastKey) // order DVQ: the pill with nothing connected
        }
        HearthStopLog.read(r, why: why)
        #if DEBUG
        NSLog("%@", "HWSWITCH read why=\(why) pill='\(r.pill)' at=\(Date().timeIntervalSince1970)")
        #endif
        guard changed else { return }

        HearthLog.line("switch: the house says \(r.pill) (\(why))")
        if let device = HearthHousehold.shared.current()?.device {
            HearthReach.shared.answered(SwitchAnswer.parse(data), open: true, device: device)
        }
        generation += 1
    }

    /// Order DVQ (walk DVF step 261): the reading the pill and the time left draw. The house's answer; before any answer
    /// (nothing connected), the last answer kept on the device, only while the stop time the device kept stands, with
    /// that stop time.
    private static let lastKey = "hearth.switch.last"

    var shown: Reading? {
        if let reading {
            return reading
        }
        guard let k = HearthStopEnd.keptOnDisk(),
              HearthStopEndRule.keptStanding(k, deviceNow: HearthStopClock.deviceNow) != nil,
              var r = Reading.parse(UserDefaults.standard.data(forKey: Self.lastKey))
        else {
            return nil
        }

        HearthStopClock.seed(offset: k.offset)
        r.stopAt = k.stopAt
        r.stopEnds = k.stopEnds
        r.others = []
        r.screens = []
        return r
    }

    /// GET /media/switch.
    func read(why: String) async {
        guard let m = HearthHousehold.shared.current() else { return }

        let (status, data) = await Self.call("GET", token: m.token, body: nil)
        if status == 200 {
            took(data, why: why)
        } else if m.source == .outside, status == 401 || status == 403 {
            // order GAP: taken out (or gone): the gate reads the house again (line 64)
            NotificationCenter.default.post(name: HearthOutside.recheck, object: nil)
        }
    }

    /// POST /media/switch {mode, level?, pin?}. The PIN lives in this call's arguments only and is never logged.
    func move(to target: HearthLevel, pin: String?) async -> HearthSwitchRule.Answer {
        guard let m = HearthHousehold.shared.current() else { return .sentence(HearthSwitchWords.unreachable) }

        AppHealth.begin("switch")
        let started = Date()
        let (status, data) = await Self.call("POST", token: m.token, body: HearthSwitchRule.body(target, pin: pin))
        let server = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["error"] as? String
        let answer = HearthSwitchRule.answer(status: status, server: server)
        HearthLog.line("switch: to \(target.word) answered \(status)")
        #if DEBUG
        NSLog("%@", "HWSWITCH move to='\(target.word)' status=\(status) ms=\(Int(Date().timeIntervalSince(started) * 1000))")
        #endif
        switch answer {
        case .done:
            AppHealth.finish("switch")
            took(data, why: "move")

        case let .locked(sentence):
            AppHealth.failed("switch", detail: "locked")
            lock(until: HearthSwitchRule.lockedUntil(sentence, now: Date()))

        case .wrong:
            AppHealth.failed("switch", detail: "wrong")

        case .sentence:
            AppHealth.failed("switch", detail: "\(status)")
        }
        return answer
    }

    /// The lock-out, for this phone's pad (order DQE: the stop time's later and lift count on the same pad).
    func lock(until: Date) {
        lockedUntil = until
        UserDefaults.standard.set(until.timeIntervalSince1970, forKey: Self.lockKey)
    }

    /// The household sign-out: nothing of this person stays.
    func forget() {
        reading = nil
        HearthStopEnd.shared.forget() // order DQI: the kept stop time goes too
        UserDefaults.standard.removeObject(forKey: Self.lastKey) // order DVQ
        lockedUntil = nil
        UserDefaults.standard.removeObject(forKey: Self.lockKey)
    }

    /// The house's address of the moment, then the tunnel when that one says nothing (the gate's way).
    static func call(_ method: String, path: String = "media/switch", token: String, body: [String: Any]?) async -> (Int, Data?) {
        if HearthOutsideShelf.holds(house: path, outside: HearthOutsideShelf.isOutside) { // order GAS
            return HearthOutsideShelf.held(method, path)
        }
        var out = await once(method, path: path, base: HearthLink.base, token: token, body: body)
        if out.0 == 0, HearthLink.base != HearthLink.tunnel {
            out = await once(method, path: path, base: HearthLink.tunnel, token: token, body: body)
        }
        return out
    }

    private static func once(_ method: String, path: String, base: URL, token: String, body: [String: Any]?) async -> (Int, Data?) {
        var req = URLRequest(
            url: base.appending(path: path),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

extension HearthPalette {
    /// The done green of the house palette (HubPalette warmHearth `done`, #2F5D3F): the picker's tick.
    static let done = Color(red: 0x2F / 255, green: 0x5D / 255, blue: 0x3F / 255)
    /// The ember at a tenth: the line tapped in the picker (picker-pin-2's highlight).
    static let emberWash = Color(red: 0xC8 / 255, green: 0x58 / 255, blue: 0x2A / 255).opacity(0.12)
}

// MARK: - The pill (script section 4 line 7), on the home only

struct HearthPill: View {

    @ObservedObject
    private var sw = HearthSwitch.shared

    @ObservedObject
    private var reach = HearthReach.shared

    @State
    private var picking = false

    @State
    private var note: String?

    /// Order DQC: a pinned profile's sentence, over its stop part.
    @State
    private var pinnedSentence: String?

    /// Order DQE: the pill is drawn again each second on the house's clock, so a stop time that has reached its 05:00
    /// reads as none with no tap, before the next read.
    @State
    private var second = 0
    private static let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if let r = sw.shown {
            let _ = second
            Button {
                tap(r)
            } label: {
                HStack(spacing: 0) {
                    // order DQC: with the stop part beside it the pill is a size smaller, so both parts and the gear
                    // stay in the bar (at 17 pt iOS moved the pill and the gear into its overflow menu)
                    Text(r.pill)
                        .font(.system(size: r.stop == nil ? 17 : HearthStopPillPart.size, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, r.stop == nil ? 16 : HearthStopPillPart.inset)
                        .padding(.vertical, 8)
                    HearthStopPillPart(reading: r)
                }
                .background(HearthPalette.card, in: Capsule())
                .clipShape(Capsule())
                .overlay(Capsule().stroke(HearthPalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hw.pill")
            .accessibilityLabel(r.pill)
            .accessibilityValue(HearthStopRule.pillPart(r.stop, houseNow: HearthStopClock.houseNow) ?? "")
            .popover(isPresented: Binding(get: { note != nil }, set: {
                if !$0 {
                    note = nil
                }
            })) {
                Text(note ?? "")
                    .font(.system(size: 16))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(maxWidth: 320)
                    .presentationCompactAdaptation(.popover)
                    .accessibilityIdentifier("hw.pill.note")
            }
            .sheet(isPresented: $picking) {
                HearthPicker()
            }
            .sheet(isPresented: Binding(get: { pinnedSentence != nil }, set: {
                if !$0 {
                    pinnedSentence = nil
                }
            })) {
                HearthStopPinnedSheet(sentence: pinnedSentence ?? "")
            }
            .onReceive(Self.tick) { _ in
                if r.stopAt != nil {
                    second &+= 1
                }
            }
        }
    }

    private func tap(_ r: HearthSwitch.Reading) {
        if reach.unreachable {
            // order DQC: line 54's sentence under line 4's
            let under = HearthStopRule.unreachableUnder(pinned: r.pinned, standing: r.stop != nil)
            note = HearthSwitchWords.unreachable + (under.map { "\n" + $0 } ?? "")
            return
        }
        guard r.pinned else {
            picking = true
            return
        }

        // a pinned person: the house's own sentence (it writes nothing for a pinned person); order DQC: over the stop part
        // of line 48, no levels and no PIN pad
        Task {
            if case let .sentence(s) = await HearthSwitch.shared.move(to: HearthSwitchRule.ladder[1], pin: nil) {
                pinnedSentence = s
            }
        }
    }
}

// MARK: - The picker and the PIN pad (order CFV's pick, picker-pin-2)

struct HearthPicker: View {

    @Environment(\.dismiss)
    private var dismiss

    @ObservedObject
    private var sw = HearthSwitch.shared

    /// Order DQE: one pad on the sheet at a time, the levels' or a stop part's.
    @ObservedObject
    private var pads = HearthPadOwner.shared

    /// The line tapped that asks for a PIN; the pad shows under the five lines while it is set.
    @State
    private var asking: HearthLevel?
    /// The digits typed so far: the dots show their count only; emptied when the call returns.
    @State
    private var digits = ""
    @State
    private var line: String?
    @State
    private var busy = false
    @State
    private var detent: PresentationDetent = .large

    private static let short: CGFloat = 392
    private static let tall: CGFloat = 742

    private var ticked: String {
        HearthSwitchRule.ticked(mode: sw.reading?.mode, level: sw.reading?.level)
    }

    var body: some View {
        ScrollViewReader { proxy in
            sheetBody
                .onChange(of: pads.reveal) { _, id in
                    // order DVQ (walk DVF step 233): the pad's dots, its line and every digit on the screen, no scroll
                    guard let id else { return }

                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(id, anchor: .bottom) }
                        pads.reveal = nil
                    }
                }
        }
    }

    private var sheetBody: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    // order GAR: a person outside the house is listed the house's words only (up to the owner's level)
                    ForEach(
                        Array(HearthOwnRule.shown(outside: outside, words: sw.reading?.words ?? []).enumerated()),
                        id: \.element
                    ) { i, level in
                        if i > 0 {
                            HearthPalette.hairline.frame(height: 1)
                        }
                        row(level)
                    }
                }
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if outside {
                    Text(HearthOwnWords.levelsLine)
                        .font(.system(size: 15))
                        .foregroundStyle(HearthPalette.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                        .accessibilityIdentifier("hw.picker.own.line")
                }

                if let line {
                    Text(line)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .multilineTextAlignment(.center)
                        .padding(.top, 14)
                        .accessibilityIdentifier("hw.switch.line")
                }

                if asking != nil, pads.owner == "level" {
                    pad
                        .screenTiming("pin-pad")
                    HearthPadEnd(id: "level")
                }

                // order DQC: the stop part under the levels (order DPY's picked render); a set or an earlier time closes it
                HearthStopPart(pinned: false) { dismiss() }
                // order DQE: a pinned person's stop time, on an adult's phone (line 47)
                HearthStopOthers { dismiss() }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .presentationDetents([.height(Self.tall), .large], selection: $detent)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(28)
        .presentationBackgroundInteraction(.enabled)
        .screenTiming("picker")
        .onAppear { pads.owner = nil }
        .onChange(of: asking) { _, _ in
            // order DQC: the stop part under the levels makes the sheet the large one, with or without the pad
            withAnimation(.smooth(duration: 0.25)) { detent = .large }
        }
    }

    private func row(_ level: HearthLevel) -> some View {
        Button {
            pick(level)
        } label: {
            HStack {
                Text(level.word)
                    .font(.system(size: 19))
                    .foregroundStyle(HearthPalette.ink)
                Spacer()
                if level.word == ticked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(HearthPalette.done)
                        .accessibilityIdentifier("hw.picker.tick")
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
            .contentShape(Rectangle())
            .background(asking == level && pads.owner == "level" ? HearthPalette.emberWash : Color.clear)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier("hw.picker.row")
        .accessibilityLabel(level.word)
        .accessibilityValue(level.word == ticked ? "ticked" : "")
    }

    private var pad: some View {
        HearthPinPad(count: digits.count, lines: padLines, disabled: busy || sw.locked) { press($0) }
    }

    /// Line 8's sentence; order DQE: going Unfiltered with a stop time standing, line 46's "It also takes off the stop
    /// time." under it.
    private var padLines: [(id: String, words: String)] {
        var out = [("hw.pad.reach", HearthSwitchWords.reaches(HearthSwitchRule.person(sw.reading?.user)))]
        if let asking, let also = HearthStopRule.unfilteredAlso(asking, standing: sw.reading?.stop != nil) {
            out.append(("hw.pad.also", also))
        }
        return out
    }

    /// Order GAR: the house's answer says this phone is a person outside the house.
    private var outside: Bool {
        sw.reading?.outside == true
    }

    private func pick(_ level: HearthLevel) {
        line = nil
        guard HearthOwnRule.needsPIN(level, outside: outside) else { // order GAR: never a PIN outside the house
            asking = nil
            send(level, pin: nil)
            return
        }

        // no PIN exists for this person yet: the app's sentence, no pad (the server would answer the same, as 409)
        guard sw.reading?.pinSet == true else {
            asking = nil
            line = HearthSwitchWords.notArmed
            return
        }

        digits = ""
        asking = level
        pads.owner = "level"
        if sw.locked, let until = sw.lockedUntil {
            line = HearthSwitchWords.lockedLine(until)
        }
    }

    private func press(_ k: String) {
        guard !busy, !sw.locked, pads.owner == "level", let level = asking else { return }

        if k == "<" {
            digits = String(digits.dropLast())
            return
        }
        guard digits.count < 4 else { return }

        digits += k
        if digits.count == 4 {
            send(level, pin: digits)
        }
    }

    private func send(_ level: HearthLevel, pin: String?) {
        busy = true
        Task {
            let answer = await sw.move(to: level, pin: pin)
            digits = "" // the PIN is not kept past the call
            busy = false
            switch answer {
            case .done:
                asking = nil
                dismiss()

            case let .wrong(s), let .locked(s), let .sentence(s):
                line = s
            }
        }
    }
}

// MARK: - The PIN pad as built (order CFV's pick, picker-pin-2; order CGK), drawn by the picker and by the stop part

/// Four dots, the pad's lines under them, the keys. Order DQE [via Engineer]: the picker's pad, made a view of its own so
/// the stop part draws the same pad for later and lift. It holds no digit: the dots show the count it is given.
struct HearthPinPad: View {

    let count: Int
    let lines: [(id: String, words: String)]
    let disabled: Bool
    let press: (String) -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                ForEach(0 ..< 4, id: \.self) { i in
                    Circle()
                        .fill(i < count ? HearthPalette.ink : Color.clear)
                        .overlay(Circle().stroke(HearthPalette.ink, lineWidth: 1.5))
                        .frame(width: 22, height: 22)
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("hw.pad.dots")
            .accessibilityValue("\(count) of 4")

            ForEach(lines.indices, id: \.self) { i in
                Text(lines[i].words)
                    .font(.system(size: 16))
                    .foregroundStyle(HearthPalette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(lines[i].id)
            }

            let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 10) {
                ForEach(keys.indices, id: \.self) { i in
                    key(keys[i])
                }
            }
        }
    }

    @ViewBuilder
    private func key(_ k: String) -> some View {
        if k.isEmpty {
            Color.clear.frame(height: 52)
        } else {
            Button {
                press(k)
            } label: {
                Group {
                    if k == "<" {
                        Image(systemName: "delete.left")
                    } else {
                        Text(k)
                    }
                }
                .font(.system(size: 24))
                .foregroundStyle(HearthPalette.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityIdentifier(k == "<" ? "hw.pad.back" : "hw.pad.\(k)")
        }
    }
}

extension HearthSwitchWords {
    /// The lock-out line when the pad is opened again while this phone is locked (the server's words, its time).
    static func lockedLine(_ until: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        f.amSymbol = "AM"
        f.pmSymbol = "PM"
        return "Too many wrong PINs. This phone can try again at \(f.string(from: until)). Family mode stays on."
    }
}

// MARK: - On the home: the pill at the top left, the rows asked again after a switch

struct HearthSwitchOnHome<P: ContentGroupProvider>: ViewModifier {

    @ObservedObject
    var viewModel: ContentGroupViewModel<P>

    @ObservedObject
    private var sw = HearthSwitch.shared

    @Router
    private var router

    private var isHome: Bool {
        viewModel.provider.id == HearthKept.homeID
    }

    @ViewBuilder
    private var pill: some View {
        if router.isRootOfPath {
            HearthPill()
        }
    }

    func body(content: Content) -> some View {
        if isHome {
            content
                .toolbar {
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarLeading) {
                            pill
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarLeading) {
                            pill
                        }
                    }
                }
                .onChange(of: sw.generation) { _, _ in
                    // the kept rows of the other mode are never drawn: the mode key moved first (HearthReach)
                    viewModel.refresh()
                }
        } else {
            content
        }
    }
}

extension View {
    func hearthSwitchOnHome(_ viewModel: ContentGroupViewModel<some ContentGroupProvider>) -> some View {
        modifier(HearthSwitchOnHome(viewModel: viewModel))
    }
}

// MARK: - Family mode's two sentences (script section 4 line 1): search, and a film opened by its link

/// Upstream's "No results": the query named, and in Family mode the line that some films are not shown.
struct HearthSearchNothing: View {

    let query: String

    @ObservedObject
    private var sw = HearthSwitch.shared

    var body: some View {
        VStack(spacing: 8) {
            Text(HearthSwitchWords.nothingFor(query))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityIdentifier("hw.search.nothing")
            // order CPV: a pinned profile (a boy, the wall) gets nothing under the line (script section 4, line 29)
            if HearthLiveRule.familySearchLine(family: sw.reading?.family ?? true, pinned: sw.reading?.pinned ?? false) {
                Text(HearthSwitchWords.familySearch)
                    .font(.system(size: 16))
                    .foregroundStyle(HearthPalette.secondary)
                    .accessibilityIdentifier("hw.search.family")
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 40)
    }
}

/// A film's page that did not load: in Family mode only the sentence (no title, no poster, no Play).
struct HearthHiddenPage<Fallback: View>: View {

    /// Order CPV: the id the page was asked for, so a channel listed here reads the Live TV line.
    var itemID: String?

    /// Order EDV: a page that loaded as a live channel (left open when Family came) reads the Live TV line.
    var live = false

    @ViewBuilder
    let fallback: () -> Fallback

    @ObservedObject
    private var sw = HearthSwitch.shared

    var body: some View {
        if sw.reading?.family ?? true {
            ZStack {
                HearthCanvas()
                Text(HearthLiveRule.hiddenPageLine(
                    channelSeen: live || HearthLiveSeen.contains(itemID),
                    pinned: sw.reading?.pinned ?? true
                ))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(HearthPalette.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .accessibilityIdentifier("hw.link.family")
            }
        } else {
            fallback()
        }
    }
}

// Order CKB: the bar over the hidden page holds the back control and no word, not even upstream's placeholder
// "Unknown"; every other page (a film that loaded, a kept page, a failed page outside Family mode) keeps upstream's title
@MainActor
enum HearthHiddenBar {

    static func title(_ upstream: String, pageFailed: Bool, kept: Bool) -> String {
        pageFailed && !kept && (HearthSwitch.shared.reading?.family ?? true) ? "" : upstream
    }
}

// MARK: - The app's own link: hearthwatch://item/<id> opens that film's page, as an old card would

/// Held until the gate has the shelf open (a link can arrive while the app is still coming forward, or before it has
/// started at all), then pushed on the open tab.
@MainActor
enum HearthOpenLink {

    private static var pending: String?

    static func take(_ url: URL) {
        guard url.scheme == "hearthwatch", url.host() == "item", let id = url.pathComponents.dropFirst().first,
              id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return }

        pending = id
        HearthLog.line("link: a film's page asked for by its link")
    }

    static func deliver() {
        guard let id = pending else { return }

        pending = nil
        Task { @MainActor in
            // the tabs mount on the frame after the gate opens
            try? await Task.sleep(for: .milliseconds(700))
            HearthLog.line("link: the film's page opened")
            Container.shared.userSessionManager().routePublisher.send(.item(id: id))
        }
    }
}
