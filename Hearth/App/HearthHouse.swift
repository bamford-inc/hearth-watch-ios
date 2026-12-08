//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthHouse.swift: House, the house's page in the app's Settings (order 2026-11-15-1914-CGL, W9)
// [via Engineer]. Ours, MPL-2.0. One section in upstream's Settings (HearthHouseSection), its page (order CGF's pick,
// house-settings-1: the large title, one card of four roomy rows, the values quiet at the right, a chevron on the
// no-rating row only), the House PIN pad (the pad of order CFV's pick, picker-pin-2, as order CGK built it), the list of
// films with no rating. Reads GET /media/switch and GET /media/unrated, posts POST /media/pin; the PIN lives in the
// flow's value only and is never logged or kept. The rules: HearthHouseRules.swift.
//

import SwiftUI

// MARK: - The house's answers

@MainActor
final class HearthHouse: ObservableObject {

    static let shared = HearthHouse()

    @Published
    private(set) var loaded = false
    @Published
    private(set) var admin = false
    @Published
    private(set) var pinSet = false
    @Published
    private(set) var mode: String?
    @Published
    private(set) var level: String?
    @Published
    private(set) var unrated = 0
    @Published
    private(set) var awayGB: Double = 0
    @Published
    private(set) var titles: [String] = []
    /// Order GAQ: the house marks this phone for People (HearthPeopleRule.shows); no other phone asks the route.
    @Published
    private(set) var people = false

    private init() {}

    #if DEBUG
    /// The fixture for the no-rating row (step 34): the live library holds no unrated film (order CFP) and no order
    /// changes a title, so the Debug launch argument `-hwFixtureNoRating` makes the row three made-up films that are on
    /// no shelf. Release carries neither the argument nor the titles.
    static let fixture = ProcessInfo.processInfo.arguments.contains("-hwFixtureNoRating")
    static let fixtureTitles = ["Sample unrated film 1", "Sample unrated film 2", "Sample unrated film 3"]
    #else
    static let fixture = false
    static let fixtureTitles: [String] = []
    #endif

    /// GET /media/switch: the person's level, the PIN slot, the admin mark (its away figure), the no-rating count.
    func load(why: String) async {
        guard let m = HearthHousehold.shared.current() else { return }

        let started = Date()
        let (status, data) = await Self.call("GET", "media/switch", token: m.token, body: nil)
        guard status == 200, let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            HearthLog.line("house: no answer (\(status)) (\(why))")
            return
        }

        HearthSwitch.shared.took(data, why: "house")
        admin = HearthHouseRule.admin(o)
        pinSet = o["pin_set"] as? Bool ?? false
        mode = o["mode"] as? String
        level = o["level"] as? String
        unrated = Self.fixture ? Self.fixtureTitles.count : ((o["unrated"] as? NSNumber)?.intValue ?? 0)
        awayGB = (o["away_month_gb"] as? NSNumber)?.doubleValue ?? 0
        people = HearthPeopleRule.shows(o) // order GAQ
        loaded = true
        #if DEBUG
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        NSLog("%@", "HWHOUSE read why=\(why) admin=\(admin) pin_set=\(pinSet) unrated=\(unrated) away_gb=\(awayGB) ms=\(ms)")
        #endif
    }

    /// GET /media/unrated (the admin-marked phone only): the titles.
    func loadTitles() async {
        if Self.fixture {
            titles = Self.fixtureTitles
            return
        }
        guard admin, let m = HearthHousehold.shared.current() else { return }

        let (status, data) = await Self.call("GET", "media/unrated", token: m.token, body: nil)
        if status == 200, let data, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            titles = (o["titles"] as? [String]) ?? []
        }
        HearthLog.line("house: the no-rating list answered \(status), \(titles.count) titles")
    }

    /// POST /media/pin {old?, new}. The digits are this call's arguments only and are never logged.
    func send(_ body: [String: String]) async -> HearthHouseRule.Answer {
        guard let m = HearthHousehold.shared.current() else { return .sentence(HearthSwitchWords.unreachable) }

        AppHealth.begin("house-pin")
        let (status, data) = await Self.call("POST", "media/pin", token: m.token, body: body)
        let server = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["error"] as? String
        let answer = HearthHouseRule.answer(status: status, server: server)
        HearthLog.line("house: the row's post answered \(status)")
        if answer == .done {
            AppHealth.finish("house-pin")
            await load(why: "set")
        } else {
            AppHealth.failed("house-pin", detail: "\(status)")
        }
        return answer
    }

    /// The household sign-out: nothing of this person stays.
    func forget() {
        loaded = false
        admin = false
        pinSet = false
        titles = []
        people = false // order GAQ
        HearthPeople.shared.forget()
    }

    /// The house's address of the moment, then the tunnel when that one says nothing (the gate's way).
    static func call(_ method: String, _ path: String, token: String, body: [String: String]?) async -> (Int, Data?) { // GAQ: People's too
        if HearthOutsideShelf.holds(house: path, outside: HearthOutsideShelf.isOutside) { // order GAS
            return HearthOutsideShelf.held(method, path)
        }
        var out = await once(method, path, base: HearthLink.base, token: token, body: body)
        if out.0 == 0, HearthLink.base != HearthLink.tunnel {
            out = await once(method, path, base: HearthLink.tunnel, token: token, body: body)
        }
        return out
    }

    private static func once(_ method: String, _ path: String, base: URL, token: String, body: [String: String]?) async -> (Int, Data?) {
        var req = URLRequest(url: base.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        #if DEBUG
        // order GAQ: the walk reads which phone asked which route of the house (method and path only, Debug only)
        NSLog("%@", "HWNET \(method) /\(path)")
        #endif
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

// MARK: - The one section in Settings

/// Hooked into upstream's Settings by one added line: the only section there that belongs to the house.
struct HearthHouseSection: View {

    @State
    private var open = false

    var body: some View {
        if HearthHousehold.shared.current() != nil {
            Section {
                Button {
                    open = true
                } label: {
                    HStack {
                        Text(HearthHouseWords.house)
                            .foregroundStyle(HearthPalette.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(HearthPalette.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("hw.settings.house")
                .accessibilityLabel(HearthHouseWords.house)
                .navigationDestination(isPresented: $open) {
                    HearthHousePage()
                }
            }
        }
    }
}

// MARK: - The page (house-settings-1)

struct HearthHousePage: View {

    @ObservedObject
    private var house = HearthHouse.shared

    @State
    private var pinOpen = false
    @State
    private var levelOpen = false
    @State
    private var listOpen = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(HearthHouseWords.house)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)

                if house.loaded {
                    card
                    if house.people {
                        HearthPeopleGroup() // order GAQ: People, under the house's own rows
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("house")
        .overlay(alignment: .bottom) { HearthPeopleFlash() } // order GAQ
        .task {
            await house.load(why: "open")
            await HearthPeople.shared.load(why: "open") // order GAQ: asks nothing unless the house marks this phone
        }
        .sheet(isPresented: $pinOpen) {
            HearthHousePIN(pinSet: house.pinSet)
        }
        .sheet(isPresented: $levelOpen, onDismiss: {
            Task { await house.load(why: "level") }
        }) {
            HearthPicker()
        }
        .navigationDestination(isPresented: $listOpen) {
            HearthUnratedList()
        }
    }

    private var rows: [HearthHouseRow] {
        HearthHouseRule.rows(admin: house.admin)
    }

    private var card: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element) { i, r in
                if i > 0 {
                    HearthPalette.hairline.frame(height: 1)
                }
                row(r)
            }
            HearthFiltersHouseRow() // order CJO: Filters, an adult's phone only (Hearth/App/Filter)
        }
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: HearthPalette.shadow, radius: 10, y: 3)
    }

    @ViewBuilder
    private func row(_ r: HearthHouseRow) -> some View {
        switch r {
        case .pin:
            tappable(
                r,
                title: HearthHouseWords.pinRow,
                value: house.pinSet ? HearthHouseWords.set : HearthHouseWords.notSet,
                label: HearthHouseWords.pinLabel(house.pinSet),
                id: "hw.house.pin"
            ) { pinOpen = true }

        case .level:
            let word = HearthHouseRule.level(mode: house.mode, level: house.level)
            tappable(
                r,
                title: HearthHouseWords.levelRow,
                value: word,
                label: "\(HearthHouseWords.levelRow): \(word)",
                id: "hw.house.level"
            ) { levelOpen = true }

        case .unrated:
            tappable(
                r,
                title: HearthHouseWords.unrated(house.unrated),
                value: nil,
                label: HearthHouseWords.unrated(house.unrated),
                id: "hw.house.unrated"
            ) { listOpen = true }

        case .away:
            let gb = HearthHouseWords.gb(house.awayGB)
            line(title: HearthHouseWords.awayRow, value: gb)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("hw.house.away")
                .accessibilityLabel("\(HearthHouseWords.awayRow): \(gb)")

        case .plainLine:
            Text(HearthHouseRule.plainLine(pinSet: house.pinSet))
                .font(.system(size: 19))
                .foregroundStyle(HearthPalette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 24)
                .accessibilityIdentifier("hw.house.plain")
        }
    }

    /// A row that opens something on the admin-marked phone, and only text on any other (step 36: no PIN pad).
    @ViewBuilder
    private func tappable(
        _ r: HearthHouseRow,
        title: String,
        value: String?,
        label: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        if HearthHouseRule.opens(r, admin: house.admin, unrated: house.unrated) {
            Button(action: action) {
                line(title: title, value: value, chevron: r == .unrated)
            }
            .buttonStyle(HearthRowPress())
            .accessibilityIdentifier(id)
            .accessibilityLabel(label)
        } else {
            line(title: title, value: value)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier(id)
                .accessibilityLabel(label)
        }
    }

    private func line(title: String, value: String?, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 19))
                .foregroundStyle(HearthPalette.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.secondary)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(HearthPalette.secondary)
            }
        }
        .padding(.horizontal, 22)
        .frame(minHeight: 70)
        .contentShape(Rectangle())
    }
}

/// The critique's fix 1: the row answers a tap clearly (the ember wash while pressed), with no word or chevron added.
struct HearthRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? HearthPalette.emberWash : Color.clear)
    }
}

// MARK: - The House PIN pad (the pad of picker-pin-2)

struct HearthHousePIN: View {

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var flow: HearthPinFlow
    @State
    private var line: String?
    @State
    private var busy = false

    init(pinSet: Bool) {
        _flow = State(initialValue: HearthPinFlow(pinSet: pinSet))
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                if !flow.showsArming {
                    Button(HearthHouseWords.cancel) { cancel() }
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .accessibilityIdentifier("hw.house.close")
                }
            }
            .frame(height: 30)

            Text(flow.prompt)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityIdentifier("hw.house.prompt")

            HStack(spacing: 22) {
                ForEach(0 ..< 4, id: \.self) { i in
                    Circle()
                        .fill(i < flow.count ? HearthPalette.ink : Color.clear)
                        .overlay(Circle().stroke(HearthPalette.ink, lineWidth: 1.5))
                        .frame(width: 22, height: 22)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("hw.pad.dots")
            .accessibilityValue("\(flow.count) of 4")

            if flow.showsArming {
                HStack(alignment: .center, spacing: 14) {
                    Text(HearthHouseWords.arming)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hw.house.arming")
                    Button(HearthHouseWords.cancel) { cancel() }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HearthPalette.ember)
                        .accessibilityIdentifier("hw.house.cancel")
                }
                .padding(14)
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
            }

            if let line {
                Text(line)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(HearthPalette.ember)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("hw.house.line")
            }

            let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 10) {
                ForEach(keys.indices, id: \.self) { i in
                    key(keys[i])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .background(HearthPalette.canvas.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationCornerRadius(28)
        .interactiveDismissDisabled(busy)
        .screenTiming("house-pin")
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
            .disabled(busy)
            .accessibilityIdentifier(k == "<" ? "hw.pad.back" : "hw.pad.\(k)")
        }
    }

    private func press(_ k: String) {
        guard !busy else { return }

        if k == "<" {
            flow.back()
            return
        }
        guard let c = k.first else { return }

        switch flow.press(c) {
        case .none:
            if flow.count == 1 {
                line = nil
            }

        case .mismatch:
            line = HearthHouseWords.mismatch

        case let .submit(old, new):
            busy = true
            line = nil
            Task {
                let answer = await HearthHouse.shared.send(HearthHouseRule.body(old: old, new: new))
                flow.clear() // the PIN is not kept past the call
                busy = false
                switch answer {
                case .done:
                    dismiss()
                case let .sentence(s):
                    line = s
                }
            }
        }
    }

    private func cancel() {
        flow.clear()
        dismiss()
    }
}

// MARK: - The films with no rating, by title

struct HearthUnratedList: View {

    @ObservedObject
    private var house = HearthHouse.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(HearthHouseWords.unrated(house.titles.count))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("hw.unrated.head")

                if !house.titles.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(house.titles.enumerated()), id: \.offset) { i, t in
                            if i > 0 {
                                HearthPalette.hairline.frame(height: 1)
                            }
                            Text(t)
                                .font(.system(size: 19))
                                .foregroundStyle(HearthPalette.ink)
                                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                                .padding(.horizontal, 22)
                                .accessibilityIdentifier("hw.unrated.title")
                        }
                    }
                    .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
                    .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("house-unrated")
        .task {
            await house.loadTitles()
        }
    }
}
