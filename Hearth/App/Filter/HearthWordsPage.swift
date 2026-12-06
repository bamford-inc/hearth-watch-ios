//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthWordsPage.swift: Words, the list Language mutes, at the gear, then House, then Filters, then
// Words (order 2026-11-16-1943-CJQ, F13) [via Engineer]. Ours, MPL-2.0. Drawn to order CJM's pick words-page-3 (the large
// title with the back chevron, the top line, one soft card of divided group rows each with its count and an ember
// chevron; an open group holds "Add a word" and its entries in an inset box, the tapped entry ticked in deep green with
// "Move to" and "Remove" in ember under it). The pad is the Filters page's (order CJO), and the two choice sheets are
// that page's sheet (row-positions-1). Reads and changes the list through /media/filter/words (order CJN). The PIN that
// opened the list stays in the page's memory until it closes. A group's entries are asked of the house only when the
// group is tapped, held in memory while it is open, and dropped when it closes; the calls go through an ephemeral
// session, so no answer is cached on the device. The rules: HearthWordsRules.swift.
//

import SwiftUI

// MARK: - The house's answer and the calls

@MainActor
final class HearthWordsStore: ObservableObject {

    @Published
    private(set) var answer: HearthWordsAnswer?
    /// The house's line under the pad while the list waits for the PIN.
    @Published
    private(set) var padLine: String?
    /// The open group, and its entries while it is open. Memory only.
    @Published
    private(set) var open: String?
    @Published
    private(set) var entries: [String] = []
    @Published
    var picked: String?
    @Published
    var note: String?

    /// The PIN that opened the list: every call carries it until the page closes. Memory only.
    private var pin: String?

    /// No disk cache, no cookie store: nothing of an answer is written to the device.
    private static let session = URLSession(configuration: .ephemeral)

    /// The plain GET: the three groups and their counts, never an entry.
    func load(why: String) async {
        let (status, data) = await call("GET", group: nil, body: nil, why: why)
        take(HearthFiltersRule.outcome(status: status, data: data), data)
    }

    /// The pad's four digits: the right PIN opens the list and is held until the page closes.
    func unlock(_ digits: String) async {
        pin = digits
        let (status, data) = await call("GET", group: nil, body: nil, why: "pin")
        let out = HearthFiltersRule.outcome(status: status, data: data)
        if out != .done {
            pin = nil
        }
        take(out, data)
    }

    /// A tap on a group: an open group closes (its entries dropped); a closed one opens and is asked for then.
    func toggle(_ key: String) async {
        picked = nil
        entries = []
        if open == key {
            open = nil
            return
        }
        open = key
        await openGroup(key, why: "group")
    }

    /// One change, one POST; the page draws the house's counts and its Saved line, and asks the open group again.
    func change(_ c: HearthWordsRule.Change) async -> HearthFiltersRule.Outcome {
        AppHealth.begin("words-change")
        let (status, data) = await call("POST", group: nil, body: HearthWordsRule.body(c, pin: pin), why: c.kind)
        let out = HearthFiltersRule.outcome(status: status, data: data)
        if out == .done, let fresh = HearthWordsAnswer.parse(data) {
            AppHealth.finish("words-change")
            await HearthOffline.shared.rowsMoved() // order DKB: films on the device cleaned again first
            var a = answer ?? fresh
            a.groups = fresh.groups
            a.lines["saved"] = fresh.lines["saved"]
            answer = a
            note = fresh.lines["saved"]
            picked = nil
            if let k = open {
                await openGroup(k, why: "after")
            }
        } else {
            AppHealth.failed("words-change", detail: "\(status)")
        }
        return out
    }

    /// The page closed: the PIN, the counts and any entry go.
    func close() {
        pin = nil
        entries = []
        open = nil
        picked = nil
        answer = nil
        padLine = nil
        note = nil
    }

    private func openGroup(_ key: String, why: String) async {
        let (status, data) = await call("GET", group: key, body: nil, why: why)
        guard open == key else { return }

        if status == 200, let got = HearthWordsRule.entries(data, group: key) {
            entries = got
        } else {
            entries = []
            if case let .sentence(s) = HearthFiltersRule.outcome(status: status, data: data) {
                note = s
            } else {
                note = HearthWordsWords.unreachable
            }
        }
    }

    private func take(_ out: HearthFiltersRule.Outcome, _ data: Data?) {
        switch out {
        case .done:
            if let a = HearthWordsAnswer.parse(data) {
                answer = a
                padLine = nil
                note = nil
            }

        case let .pad(line):
            padLine = line

        case let .sentence(s):
            note = s

        case .unreachable:
            note = HearthWordsWords.unreachable
        }
    }

    /// The house's address of the moment, then the tunnel when that one says nothing (the gate's way).
    private func call(_ method: String, group: String?, body: [String: String]?, why: String) async -> (Int, Data?) {
        guard let m = HearthHousehold.shared.current() else { return (0, nil) }

        let started = Date()
        let header = method == "GET" ? pin : nil
        var out = await Self.once(method, base: HearthLink.base, token: m.token, group: group, pin: header, body: body)
        if out.0 == 0, HearthLink.base != HearthLink.tunnel {
            out = await Self.once(method, base: HearthLink.tunnel, token: m.token, group: group, pin: header, body: body)
        }
        #if DEBUG
        let status = out.0
        let counts = HearthWordsAnswer.parse(out.1)?.counts ?? "-"
        let n = group.flatMap { HearthWordsRule.entries(out.1, group: $0)?.count } ?? 0
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        NSLog("%@", "HWWORDS \(method) why=\(why) status=\(status) counts=\(counts) n=\(n) ms=\(ms)")
        #endif
        return out
    }

    private static func once(
        _ method: String,
        base: URL,
        token: String,
        group: String?,
        pin: String?,
        body: [String: String]?
    ) async -> (Int, Data?) {
        var url = base.appending(path: "media/filter/words")
        let q = HearthWordsRule.query(group: group)
        if !q.isEmpty {
            url.append(queryItems: q)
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
        guard let (data, resp) = try? await session.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

// MARK: - The row on the Filters page (an adult's phone only)

/// One more row of Filters: Words, under the six rows. A pinned profile's device draws nothing here.
struct HearthWordsRow: View {

    /// A boy's rows are open on the page (For): the row is not drawn.
    let other: Bool

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var open = false

    var body: some View {
        if HearthWordsRule.showsRow(pinned: sw.reading?.pinned, other: other) {
            HearthPalette.hairline.frame(height: 1)
            Button {
                open = true
            } label: {
                HStack(spacing: 12) {
                    Text(HearthWordsWords.words)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HearthPalette.secondary)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(HearthRowPress())
            .accessibilityIdentifier("hw.words.row")
            .accessibilityLabel(HearthWordsWords.words)
            .navigationDestination(isPresented: $open) {
                HearthWordsPage()
            }
        }
    }
}

// MARK: - The page (words-page-3)

enum HearthWordsSheet: Identifiable, Equatable {
    case add
    case move(String)

    var id: String {
        switch self {
        case .add: "add"
        case .move: "move"
        }
    }
}

struct HearthWordsPage: View {

    @StateObject
    private var store = HearthWordsStore()

    @State
    private var sheet: HearthWordsSheet?
    @State
    private var digits = ""
    @State
    private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(HearthWordsWords.words)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hw.words.title")

                if let a = store.answer {
                    page(a)
                } else if let line = store.padLine {
                    if let note = store.note {
                        noteLine(note)
                    }
                    HearthFiltersPad(reason: line, count: digits.count, busy: busy, press: press)
                        .screenTiming("words-pin")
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
        .screenTiming("words")
        .task {
            await store.load(why: "open")
        }
        .onDisappear {
            store.close()
        }
        .sheet(item: $sheet) { s in
            HearthWordsSheetView(sheet: s, store: store)
        }
    }

    @ViewBuilder
    private func page(_ a: HearthWordsAnswer) -> some View {
        Text(a.lines["top"] ?? "")
            .font(.system(size: 16))
            .foregroundStyle(HearthPalette.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .accessibilityIdentifier("hw.words.top")

        if let note = store.note {
            noteLine(note)
        }

        VStack(spacing: 0) {
            ForEach(Array(a.groups.enumerated()), id: \.element.key) { i, g in
                if i > 0 {
                    HearthPalette.hairline.frame(height: 1)
                }
                groupRow(g)
                if store.open == g.key {
                    openGroup(g, a)
                }
            }
        }
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(HearthPalette.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: HearthPalette.shadow, radius: 10, y: 3)
    }

    private func groupRow(_ g: HearthWordsGroup) -> some View {
        HStack(spacing: 12) {
            Text(HearthWordsRule.countLine(g.name, g.count))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(HearthPalette.ink)
            Spacer(minLength: 8)
            Image(systemName: store.open == g.key ? "chevron.up" : "chevron.right")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(HearthPalette.ember)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if !busy {
                Task { await store.toggle(g.key) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HearthWordsRule.countLine(g.name, g.count))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hw.words.group.\(g.key)")
        .accessibilityValue(store.open == g.key ? "open" : "closed")
    }

    /// The open group (words-page-3's right phone): "Add a word", then its entries; the tapped one with its two actions.
    private func openGroup(_ g: HearthWordsGroup, _ a: HearthWordsAnswer) -> some View {
        let shown = HearthWordsRule.shown(open: store.open, key: g.key, entries: store.entries)
        return VStack(spacing: 0) {
            inner(a.lines["add"] ?? "", ink: HearthPalette.secondary, id: "hw.words.add") {
                sheet = .add
            }
            ForEach(Array(shown.enumerated()), id: \.offset) { i, w in
                HearthPalette.hairline.frame(height: 1)
                HStack(spacing: 12) {
                    Text(w)
                        .font(.system(size: 18))
                        .foregroundStyle(HearthPalette.ink)
                    Spacer(minLength: 8)
                    if store.picked == w {
                        Image(systemName: "checkmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(HearthPalette.done)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(store.picked == w ? HearthPalette.done.opacity(0.08) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture {
                    store.picked = store.picked == w ? nil : w
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(w)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("hw.words.entry.\(i)")
                .accessibilityValue(store.picked == w ? "ticked" : "")
                if store.picked == w {
                    HearthPalette.hairline.frame(height: 1)
                    inner(a.lines["move"] ?? "", ink: HearthPalette.ember, id: "hw.words.move", indent: 30) {
                        sheet = .move(w)
                    }
                    HearthPalette.hairline.frame(height: 1)
                    inner(a.lines["remove"] ?? "", ink: HearthPalette.ember, id: "hw.words.remove", indent: 30) {
                        remove(w, from: g.key)
                    }
                }
            }
        }
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }

    private func inner(_ s: String, ink: Color, id: String, indent: CGFloat = 16, action: @escaping () -> Void) -> some View {
        Text(s)
            .font(.system(size: 18))
            .foregroundStyle(ink)
            .padding(.leading, indent)
            .padding(.trailing, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                if !busy {
                    action()
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(id)
    }

    private func noteLine(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(HearthPalette.ember)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .accessibilityIdentifier("hw.words.note")
    }

    private func remove(_ w: String, from key: String) {
        busy = true
        Task {
            _ = await store.change(.remove(word: w, from: key))
            busy = false
        }
    }

    private func press(_ k: String) {
        guard !busy else { return }

        if k == "<" {
            digits = String(digits.dropLast())
            return
        }
        guard digits.count < 4 else { return }

        digits += k
        guard digits.count == 4 else { return }

        let typed = digits
        busy = true
        Task {
            await store.unlock(typed)
            digits = "" // the store holds the PIN that opened the list; the pad keeps nothing
            busy = false
        }
    }
}

// MARK: - Add a word and Move to (the Filters page's sheet, row-positions-1)

struct HearthWordsSheetView: View {

    let sheet: HearthWordsSheet

    @ObservedObject
    var store: HearthWordsStore

    @Environment(\.dismiss)
    private var dismiss

    /// The word being added: the field's, dropped with the sheet.
    @State
    private var typed = ""
    @State
    private var line: String?
    @State
    private var busy = false

    private var title: String {
        switch sheet {
        case .add: store.answer?.lines["add"] ?? ""
        case .move: store.answer?.lines["move"] ?? ""
        }
    }

    private var groups: [HearthWordsGroup] {
        let all = store.answer?.groups ?? []
        switch sheet {
        case .add: return all
        case .move: return HearthWordsRule.targets(all, from: store.open ?? "")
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
                    .accessibilityIdentifier("hw.words.sheet.title")

                if case .add = sheet {
                    TextField("", text: $typed)
                        .font(.system(size: 20))
                        .foregroundStyle(HearthPalette.ink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(HearthPalette.canvas, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("hw.words.field")
                }

                ForEach(Array(groups.enumerated()), id: \.element.key) { i, g in
                    if i > 0 {
                        HearthPalette.hairline.frame(height: 1)
                    }
                    Text(g.name)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(HearthPalette.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !busy {
                                go(g.key)
                            }
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("hw.words.choice.\(i)")
                }

                if let line {
                    Text(line)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                        .accessibilityIdentifier("hw.words.sheet.note")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .background(HearthPalette.card.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(28)
        .interactiveDismissDisabled(busy)
        .screenTiming("words-choices")
        .onDisappear {
            typed = ""
        }
    }

    private func go(_ key: String) {
        let change: HearthWordsRule.Change = switch sheet {
        case .add:
            .add(word: HearthWordsRule.cleaned(typed), group: key)
        case let .move(w):
            .move(word: w, to: key)
        }
        busy = true
        line = nil
        Task {
            let out = await store.change(change)
            busy = false
            switch out {
            case .done:
                typed = ""
                dismiss()

            case let .pad(s), let .sentence(s):
                line = s

            case .unreachable:
                line = HearthWordsWords.unreachable
            }
        }
    }
}
