//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthFiltersPage.swift: Filters, the page at the gear, then House, then Filters (order
// 2026-11-16-1943-CJO, F12) [via Engineer]. Ours, MPL-2.0. Drawn to order CJM's picks, filters-page-1 (the large title,
// the top line and the mode line over one soft card: Clean to, For, the six rows, Reset; the foot line under it) and
// row-positions-1 (a sheet headed by the row's name, four positions each with its line, the tick in deep green); the
// PIN pad is the pad of picker-pin-2 as order CGK built it. Where a pick leaves a detail open, House (build 6) settles it.
// Reads GET /media/filter/settings and posts POST /media/filter/settings (order CJB); the page draws the house's answer,
// and keeps it in memory only. A PIN lives in the pad's digits and, for a boy's rows, in the page's memory until it
// closes; it is never logged or kept. The rules: HearthFiltersRules.swift. The six rows are HearthSixRows, which stands
// alone so the player's Filters (order CJP) can draw them again.
//

import SwiftUI

// MARK: - The house's answer and the calls

@MainActor
final class HearthFiltersStore: ObservableObject {

    @Published
    private(set) var answer: HearthFiltersAnswer?
    /// The pinned profile whose rows are open (For), nil for the person's own.
    @Published
    private(set) var other: String?
    @Published
    var note: String?

    /// The PIN that opened a boy's rows: they move both ways with it until the page closes. Memory only.
    private var otherPIN: String?

    var otherName: String? {
        other.map(HearthFiltersRule.name)
    }

    /// GET /media/filter/settings, the person's own rows or the open profile's.
    func load(why: String) async {
        let (status, data) = await call("GET", query: other, pin: otherPIN, body: nil, why: why)
        if status == 200, let a = HearthFiltersAnswer.parse(data) {
            take(a, own: other == nil)
        } else if status == 0 || status >= 500 {
            note = HearthFiltersWords.unreachable
        }
    }

    /// For: Me, or a pinned profile (behind the PIN once one exists).
    func open(_ person: HearthFiltersPerson, pin: String?) async -> HearthFiltersRule.Outcome {
        guard let key = person.key else {
            other = nil
            otherPIN = nil
            await load(why: "for")
            return .done
        }

        let (status, data) = await call("GET", query: key, pin: pin, body: nil, why: "for")
        let out = HearthFiltersRule.outcome(status: status, data: data)
        if out == .done, let a = HearthFiltersAnswer.parse(data) {
            other = key
            otherPIN = pin
            take(a, own: false)
        }
        return named(out, key)
    }

    /// One change, one POST; the page draws the house's answer.
    func send(_ action: HearthFiltersRule.Action, pin: String?) async -> HearthFiltersRule.Outcome {
        guard let a = answer else { return .unreachable }

        let asks = HearthFiltersRule.asks(action, a, other: other != nil)
        let body = HearthFiltersRule.body(action, other: other, pin: pin ?? otherPIN)
        AppHealth.begin("filters-move")
        let (status, data) = await call("POST", query: nil, pin: nil, body: body, why: "move asks=\(asks)")
        let out = HearthFiltersRule.outcome(status: status, data: data)
        switch out {
        case .done:
            AppHealth.finish("filters-move")
            await HearthOffline.shared.rowsMoved() // order DKB: films on the device cleaned again first
            if let fresh = HearthFiltersAnswer.parse(data) {
                take(fresh, own: other == nil)
            }
            if other != nil, let pin {
                otherPIN = pin
            }

        case .unreachable:
            AppHealth.failed("filters-move", detail: "\(status)")
            note = HearthFiltersWords.unreachable

        case .pad, .sentence:
            AppHealth.failed("filters-move", detail: "\(status)")
        }
        return other.map { named(out, $0) } ?? out
    }

    /// The page closed: the PIN that opened a boy's rows goes, and so do the rows.
    func close() {
        otherPIN = nil
        other = nil
        answer = nil
    }

    private func take(_ a: HearthFiltersAnswer, own: Bool) {
        // an own answer carries For; a boy's rows do not, so the page keeps the list it was given
        var a = a
        if !own, let mine = answer {
            a.forList = mine.forList.isEmpty ? a.forList : mine.forList
            a.pinSet = mine.pinSet || a.pinSet
        }
        answer = a
        note = nil
    }

    private func named(_ out: HearthFiltersRule.Outcome, _ key: String) -> HearthFiltersRule.Outcome {
        let slot = answer?.lines["name_slot"] ?? "<name>"
        switch out {
        case let .pad(s): return .pad(HearthFiltersRule.named(s, HearthFiltersRule.name(key), slot: slot))
        case let .sentence(s): return .sentence(HearthFiltersRule.named(s, HearthFiltersRule.name(key), slot: slot))
        default: return out
        }
    }

    /// The house's address of the moment, then the tunnel when that one says nothing (the gate's way).
    private func call(_ method: String, query: String?, pin: String?, body: [String: String]?, why: String) async -> (Int, Data?) {
        guard let m = HearthHousehold.shared.current() else { return (0, nil) }

        let started = Date()
        var out = await Self.once(method, base: HearthLink.base, token: m.token, query: query, pin: pin, body: body)
        if out.0 == 0, HearthLink.base != HearthLink.tunnel {
            out = await Self.once(method, base: HearthLink.tunnel, token: m.token, query: query, pin: pin, body: body)
        }
        HearthLog.line("filters: \(method) answered \(out.0)")
        #if DEBUG
        let rows = HearthFiltersAnswer.parse(out.1)?.rows.map(\.position).joined(separator: ",") ?? "-"
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        NSLog("%@", "HWFILTERS \(method) why=\(why) for=\(query == nil ? "me" : "other") status=\(out.0) rows=\(rows) ms=\(ms)")
        #endif
        return out
    }

    private static func once(
        _ method: String,
        base: URL,
        token: String,
        query: String?,
        pin: String?,
        body: [String: String]?
    ) async -> (Int, Data?) {
        var url = base.appending(path: "media/filter/settings")
        if let query {
            url.append(queryItems: [URLQueryItem(name: "for", value: query)])
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let pin {
            req.setValue(pin, forHTTPHeaderField: "X-Hearth-Pin")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

// MARK: - The row in House (an adult's phone only)

/// One more row of House: Filters. A pinned profile's device draws nothing here (step 75).
struct HearthFiltersHouseRow: View {

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var open = false

    var body: some View {
        if HearthFiltersRule.showsRow(pinned: sw.reading?.pinned) {
            HearthPalette.hairline.frame(height: 1)
            Button {
                open = true
            } label: {
                HStack(spacing: 12) {
                    Text(HearthFiltersWords.filters)
                        .font(.system(size: 19))
                        .foregroundStyle(HearthPalette.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HearthPalette.secondary)
                }
                .padding(.horizontal, 22)
                .frame(minHeight: 70)
                .contentShape(Rectangle())
            }
            .buttonStyle(HearthRowPress())
            .accessibilityIdentifier("hw.house.filters")
            .accessibilityLabel(HearthFiltersWords.filters)
            .navigationDestination(isPresented: $open) {
                HearthFiltersPage()
            }
        }
    }
}

// MARK: - The six rows (stands alone: the player's Filters draws them again)

struct HearthSixRows: View {

    let rows: [HearthFiltersAnswer.Row]
    let onTap: (HearthFiltersAnswer.Row) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.key) { i, r in
                if i > 0 {
                    HearthPalette.hairline.frame(height: 1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.name)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(HearthPalette.ink)
                            .accessibilityIdentifier("hw.filters.name.\(r.key)")
                        Text(r.line)
                            .font(.system(size: 15))
                            .foregroundStyle(HearthPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("hw.filters.line.\(r.key)")
                    }
                    Spacer(minLength: 8)
                    Text(r.position)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                        .accessibilityIdentifier("hw.filters.pos.\(r.key)")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { onTap(r) }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("hw.filters.row.\(r.key)")
            }
        }
    }
}

// MARK: - The page (filters-page-1)

enum HearthFiltersSheet: Identifiable, Equatable {
    case row(HearthFiltersAnswer.Row)
    case cleanTo
    case people
    case reset(String)

    var id: String {
        switch self {
        case let .row(r): "row-\(r.key)"
        case .cleanTo: "clean-to"
        case .people: "people"
        case .reset: "reset"
        }
    }
}

struct HearthFiltersPage: View {

    @StateObject
    private var store = HearthFiltersStore()

    @State
    private var sheet: HearthFiltersSheet?
    @State
    private var busy = false

    /// Order GAR: the kind the house's answer carries, a person outside the house.
    @ObservedObject
    private var sw = HearthSwitch.shared

    private var outside: Bool {
        sw.shown?.outside == true || HearthOutside.isOutside
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(HearthFiltersWords.filters)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)

                if let a = store.answer {
                    page(a)
                } else if let note = store.note {
                    noteLine(note)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("filters")
        .task {
            await store.load(why: "open")
        }
        .onDisappear {
            store.close()
        }
        .sheet(item: $sheet) { s in
            HearthFiltersSheetView(sheet: s, store: store)
        }
    }

    @ViewBuilder
    private func page(_ a: HearthFiltersAnswer) -> some View {
        let name = store.otherName ?? ""
        let slot = a.lines["name_slot"] ?? "<name>"
        Text(HearthFiltersRule.named(a.lines["top"] ?? "", name, slot: slot))
            .font(.system(size: 16))
            .foregroundStyle(HearthPalette.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .accessibilityIdentifier("hw.filters.top")

        if let mode = HearthFiltersRule.modeLine(a, other: store.other != nil) {
            Text(mode)
                .font(.system(size: 16))
                .foregroundStyle(HearthPalette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("hw.filters.mode")
        }

        if let note = store.note {
            noteLine(note)
        }

        VStack(spacing: 0) {
            titled(
                a.lines["clean_to"] ?? "",
                line: a.lines["clean_to_line"],
                value: nil,
                id: "hw.filters.cleanto"
            ) { sheet = .cleanTo }
            HearthPalette.hairline.frame(height: 1)
            // order GAR: a person outside the house (the house's answer says so) has no For and no Words (line 68)
            if HearthOwnRule.filtersFor(outside: outside) {
                titled(
                    HearthFiltersWords.forRow,
                    line: nil,
                    value: store.otherName ?? HearthFiltersWords.me,
                    id: "hw.filters.for"
                ) { sheet = .people }
                HearthPalette.hairline.frame(height: 1)
            }
            HearthSixRows(rows: HearthFiltersRule.pageRows(a)) { r in
                sheet = .row(r)
            }
            if HearthOwnRule.filtersWords(outside: outside) {
                HearthWordsRow(other: store.other != nil)
            }
            HearthPalette.hairline.frame(height: 1)
            titled(HearthFiltersWords.reset, line: a.lines["reset"], value: nil, id: "hw.filters.reset") {
                reset()
            }
        }
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: HearthPalette.shadow, radius: 10, y: 3)

        Text(a.lines["foot"] ?? "")
            .font(.system(size: 15))
            .foregroundStyle(HearthPalette.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .accessibilityIdentifier("hw.filters.foot")
    }

    private func noteLine(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(HearthPalette.ember)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .accessibilityIdentifier("hw.filters.note")
    }

    /// Clean to, For and Reset: a name, the line under it, a value, the chevron.
    private func titled(_ title: String, line: String?, value: String?, id: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(HearthPalette.ink)
                    .accessibilityIdentifier("\(id).name")
                if let line {
                    Text(line)
                        .font(.system(size: 15))
                        .foregroundStyle(HearthPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(id).line")
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(.system(size: 19))
                    .foregroundStyle(HearthPalette.secondary)
                    .accessibilityIdentifier("\(id).value")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(HearthPalette.secondary)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !busy {
                action()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id)
    }

    /// Reset: one POST; taking less out answers with the pad (once), which opens over the page.
    private func reset() {
        busy = true
        Task {
            let out = await store.send(.reset, pin: nil)
            busy = false
            if case let .pad(line) = out {
                sheet = .reset(line)
            } else if case let .sentence(s) = out {
                store.note = s
            }
        }
    }
}

// MARK: - A row's positions, Clean to's levels, For's people (row-positions-1), with the pad when the house asks

struct HearthFiltersSheetView: View {

    let sheet: HearthFiltersSheet

    @ObservedObject
    var store: HearthFiltersStore

    @Environment(\.dismiss)
    private var dismiss

    /// What waits for the PIN, and the house's line for the pad.
    @State
    private var asking: Pending?
    @State
    private var reason = ""
    @State
    private var line: String?
    @State
    private var digits = ""
    @State
    private var busy = false
    @State
    private var detent: PresentationDetent = .medium

    enum Pending: Equatable {
        case action(HearthFiltersRule.Action)
        case person(HearthFiltersPerson)
    }

    private var title: String {
        switch sheet {
        case let .row(r): r.name
        case .cleanTo: store.answer?.lines["clean_to"] ?? ""
        case .people: HearthFiltersWords.forRow
        case .reset: HearthFiltersWords.reset
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hw.filters.sheet.title")

                choices

                if let line {
                    Text(line)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                        .accessibilityIdentifier("hw.filters.padnote")
                }

                if asking != nil {
                    HearthFiltersPad(reason: reason, count: digits.count, busy: busy, press: press)
                        .screenTiming("filters-pin")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .background(HearthPalette.card.ignoresSafeArea())
        .presentationDetents(detents, selection: $detent)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(28)
        .interactiveDismissDisabled(busy)
        .screenTiming("filters-choices")
        .onAppear {
            if case let .reset(l) = sheet {
                ask(.action(.reset), reason: l)
            }
        }
        .onChange(of: asking) { _, a in
            withAnimation(.smooth(duration: 0.25)) { detent = a == nil ? .medium : .large }
        }
    }

    private var detents: Set<PresentationDetent> {
        if case .reset = sheet {
            return [.large]
        }
        return [.medium, .large]
    }

    @ViewBuilder
    private var choices: some View {
        if let a = store.answer {
            switch sheet {
            case let .row(r):
                let now = a.rows.first { $0.key == r.key }?.position ?? r.position
                list(a.positions.map { ($0.name, $0.line) }, ticked: now) { name in
                    go(.action(.move(key: r.key, position: name)))
                }

            case .cleanTo:
                // no tick stays on any level word: once the rows are set, the rows are the setting
                list(a.presets.map { ($0.name, $0.line) }, ticked: nil) { name in
                    go(.action(.cleanTo(level: name)))
                }

            case .people:
                let people = HearthFiltersRule.people(a)
                list(people.map { ($0.name, "") }, ticked: store.otherName ?? HearthFiltersWords.me) { name in
                    if let p = people.first(where: { $0.name == name }) {
                        go(.person(p))
                    }
                }

            case .reset:
                EmptyView()
            }
        }
    }

    private func list(_ items: [(String, String)], ticked: String?, pick: @escaping (String) -> Void) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                if i > 0 {
                    HearthPalette.hairline.frame(height: 1)
                }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.0)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(HearthPalette.ink)
                            .accessibilityIdentifier("hw.filters.choice.name.\(i)")
                        if !item.1.isEmpty {
                            Text(item.1)
                                .font(.system(size: 16))
                                .foregroundStyle(HearthPalette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("hw.filters.choice.line.\(i)")
                        }
                    }
                    Spacer(minLength: 8)
                    if item.0 == ticked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(HearthPalette.done)
                            .accessibilityIdentifier("hw.filters.tick")
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    if !busy {
                        pick(item.0)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("hw.filters.choice.\(i)")
                .accessibilityValue(item.0 == ticked ? "ticked" : "")
            }
        }
    }

    /// A pick: one call with no PIN; the house answers, or asks for the PIN with its own line.
    private func go(_ p: Pending) {
        busy = true
        line = nil
        Task {
            let out: HearthFiltersRule.Outcome = switch p {
            case let .action(a): await store.send(a, pin: nil)
            case let .person(person): await store.open(person, pin: nil)
            }
            busy = false
            settle(out, p)
        }
    }

    private func ask(_ p: Pending, reason: String) {
        digits = ""
        self.reason = reason
        asking = p
    }

    private func settle(_ out: HearthFiltersRule.Outcome, _ p: Pending) {
        switch out {
        case .done:
            asking = nil
            dismiss()

        case let .pad(r):
            ask(p, reason: r)

        case let .sentence(s):
            line = s

        case .unreachable:
            line = HearthFiltersWords.unreachable
        }
    }

    private func press(_ k: String) {
        guard !busy, let p = asking else { return }

        if k == "<" {
            digits = String(digits.dropLast())
            return
        }
        guard digits.count < 4 else { return }

        digits += k
        guard digits.count == 4 else { return }

        let pin = digits
        busy = true
        Task {
            let out: HearthFiltersRule.Outcome = switch p {
            case let .action(a): await store.send(a, pin: pin)
            case let .person(person): await store.open(person, pin: pin)
            }
            digits = "" // the PIN is not kept past the call (a boy's rows: the page holds it until it closes)
            busy = false
            settle(out, p)
        }
    }
}

// MARK: - The pad (picker-pin-2's, as order CGK built it)

struct HearthFiltersPad: View {

    let reason: String
    let count: Int
    let busy: Bool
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
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("hw.pad.dots")
            .accessibilityValue("\(count) of 4")

            Text(reason)
                .font(.system(size: 16))
                .foregroundStyle(HearthPalette.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("hw.filters.padline")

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
                .background(HearthPalette.canvas, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityIdentifier(k == "<" ? "hw.pad.back" : "hw.pad.\(k)")
        }
    }
}
