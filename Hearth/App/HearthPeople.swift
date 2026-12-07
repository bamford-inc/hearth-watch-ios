//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthPeople.swift: People on the owner's House page (order GAQ, Hearth Watch G11, 2026-12-06) [via Ultra]. Ours,
// MPL-2.0. The group under the house's own rows, the let-in sheet and a person's sheet, drawn to order GAN's pick
// people-1 with the critique's two fixes (the two words weightier on the sheet; ember for Let in, the done green kept
// for the tick). Reads GET /media/people, posts POST /media/people/let-in, /shut, /open and /level. Only a phone the
// house marks (HearthPeopleRule.shows) draws it or asks the route. Nothing in it asks for the house's four digits. The rules:
// HearthPeopleRules.swift.
//

import SwiftUI

// MARK: - The house's list

@MainActor
final class HearthPeople: ObservableObject {

    static let shared = HearthPeople()

    /// The list as it was last read: the house not answering leaves it as it was (line 66).
    @Published
    private(set) var list: HearthPeopleList?
    /// The three-second line ("<name> is let in. ...", "<name> is open again.").
    @Published
    private(set) var flash: String?

    private init() {}

    func load(why: String) async {
        guard HearthHouse.shared.people, let m = HearthHousehold.shared.current() else { return }

        let (status, data) = await HearthHouse.call("GET", "media/people", token: m.token, body: nil)
        if status == 200, let read = HearthPeopleRule.parse(data) {
            list = read
        }
        HearthLog.line("people: the list answered \(status) (\(why)), \(list?.rows.count ?? 0) rows")
    }

    func letIn(_ ask: HearthPeopleRow, level: String, sameAs: HearthPeopleRow?) async -> HearthPeopleAnswer {
        guard let m = HearthHousehold.shared.current() else { return .unreachable }

        let body = HearthPeopleRule.letInBody(ask: ask.id, level: level, sameAs: sameAs?.id)
        let (status, _) = await HearthHouse.call("POST", "media/people/let-in", token: m.token, body: body)
        let answer = HearthPeopleRule.letInAnswer(status: status)
        HearthLog.line("people: the let-in answered \(status)")
        if answer == .done {
            show(HearthPeopleWords.isLetIn(sameAs?.name ?? ask.name))
        }
        if answer != .unreachable {
            await load(why: "let-in")
        }
        return answer
    }

    /// POST /media/people/shut, /open or /level for one person.
    func change(_ what: String, _ person: HearthPeopleRow, level: String? = nil) async -> HearthPeopleAnswer {
        guard let m = HearthHousehold.shared.current() else { return .unreachable }

        var body = ["id": person.id]
        if let level {
            body["level"] = level
        }
        let (status, _) = await HearthHouse.call("POST", "media/people/\(what)", token: m.token, body: body)
        let answer = HearthPeopleRule.changeAnswer(status: status)
        HearthLog.line("people: \(what) answered \(status)")
        if answer == .done, what == "open" {
            show(HearthPeopleWords.isOpenAgain(person.name))
        }
        if answer != .unreachable {
            await load(why: what)
        }
        return answer
    }

    func forget() {
        list = nil
        flash = nil
    }

    private func show(_ line: String) {
        flash = line
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(HearthPeopleRule.flash * 1_000_000_000))
            if self?.flash == line {
                self?.flash = nil
            }
        }
    }
}

// MARK: - The group (people-1: a head, two quiet heads, cards, the foot)

struct HearthPeopleGroup: View {

    @ObservedObject
    private var people = HearthPeople.shared

    @State
    private var asking: HearthPeopleRow?
    @State
    private var person: HearthPeopleRow?

    var body: some View {
        if let list = people.list {
            VStack(alignment: .leading, spacing: 12) {
                Text(HearthPeopleWords.head)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hw.people.head")

                ForEach(Array(HearthPeopleRule.parts(list).enumerated()), id: \.offset) { _, part in
                    self.part(part, list)
                }
            }
            .sheet(item: $asking) { ask in
                HearthLetInSheet(ask: ask)
            }
            .sheet(item: $person) { p in
                HearthPersonSheet(id: p.id)
            }
        }
    }

    @ViewBuilder
    private func part(_ part: HearthPeoplePart, _ list: HearthPeopleList) -> some View {
        switch part {
        case .nobody:
            quiet(HearthPeopleWords.nobody, size: 18, id: "hw.people.nobody")

        case .askingHead:
            quiet(HearthPeopleWords.asking, size: 16, id: "hw.people.asking")
                .padding(.top, 4)

        case let .ask(id):
            if let r = list.row(id) {
                Button { asking = r } label: {
                    card {
                        Text(r.name)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(HearthPalette.ink)
                        Text(r.words.joined(separator: " "))
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(HearthPalette.ink)
                        if let at = r.asked {
                            Text(HearthPeopleWords.asked(deviceName: r.deviceName, at: at, now: Date()))
                                .font(.system(size: 16))
                                .foregroundStyle(HearthPalette.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hw.people.ask.\(r.name)")
            }

        case .letInHead:
            quiet(HearthPeopleWords.letInHead, size: 16, id: "hw.people.letin")
                .padding(.top, 8)

        case let .person(id):
            if let r = list.row(id) {
                Button { person = r } label: {
                    card {
                        Text(r.name)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(HearthPalette.ink)
                        Text(HearthPeopleRule.personLine(r))
                            .font(.system(size: 16))
                            .foregroundStyle(HearthPalette.secondary)
                            .accessibilityIdentifier("hw.people.line.\(r.name)")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hw.people.person.\(r.name)")
            }

        case .foot:
            quiet(HearthPeopleWords.foot(list.totalGB), size: 16, id: "hw.people.foot")
                .padding(.top, 8)
        }
    }

    private func quiet(_ text: String, size: CGFloat, id: String) -> some View {
        Text(text)
            .font(.system(size: size))
            .foregroundStyle(HearthPalette.secondary)
            .padding(.horizontal, 4)
            .accessibilityIdentifier(id)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(HearthPalette.hairline, lineWidth: 1))
        .shadow(color: HearthPalette.shadow, radius: 8, y: 2)
        .contentShape(Rectangle())
    }
}

/// The three-second line, over the page or a sheet.
struct HearthPeopleFlash: View {

    @ObservedObject
    private var people = HearthPeople.shared

    var body: some View {
        if let line = people.flash {
            Text(line)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(HearthPalette.card)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(HearthPalette.ink, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .accessibilityIdentifier("hw.people.flash")
        }
    }
}

// MARK: - The level list (the sheets' five lines, the tick in the done green)

private struct HearthPeopleLevels: View {

    let picked: String
    let prefix: String
    let tap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(HearthPeopleWords.level)
                .font(.system(size: 16))
                .foregroundStyle(HearthPalette.secondary)
                .padding(.bottom, 8)
                .accessibilityIdentifier("\(prefix).levelhead")
            ForEach(HearthPeopleWords.levels, id: \.self) { word in
                HearthPalette.hairline.frame(height: 1)
                Button { tap(word) } label: {
                    HStack {
                        Text(word)
                            .font(.system(size: 19))
                            .foregroundStyle(HearthPalette.ink)
                        Spacer()
                        if word == picked {
                            Image(systemName: "checkmark")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(HearthPalette.done)
                        }
                    }
                    .frame(minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HearthRowPress())
                .accessibilityIdentifier("\(prefix).level.\(word)")
                .accessibilityValue(word == picked ? "picked" : "")
                .accessibilityAddTraits(word == picked ? .isSelected : [])
            }
            HearthPalette.hairline.frame(height: 1)
        }
    }
}

private struct HearthSheetButton: View {

    let title: String
    let filled: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(filled ? HearthPalette.card : HearthPalette.ink)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(filled ? HearthPalette.ember : HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(filled ? Color.clear : HearthPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - The let-in sheet (line 66, Job 13)

struct HearthLetInSheet: View {

    @Environment(\.dismiss)
    private var dismiss

    @ObservedObject
    private var people = HearthPeople.shared

    let ask: HearthPeopleRow

    @State
    private var level = HearthPeopleWords.startLevel
    @State
    private var same = false
    @State
    private var line: String?
    @State
    private var sending = false

    private var match: HearthPeopleRow? {
        people.list.flatMap { HearthPeopleRule.match(ask, in: $0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 8) {
                    Text(HearthPeopleWords.letInTitle(ask.name))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(HearthPalette.ink)
                        .accessibilityIdentifier("hw.letin.title")
                    Text(ask.words.joined(separator: " "))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(HearthPalette.ink)
                        .accessibilityIdentifier("hw.letin.words")
                    Text(HearthPeopleWords.askFirst)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.letin.first")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 28)

                if let match {
                    Toggle(isOn: $same) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(HearthPeopleWords.samePerson(match.name))
                                .font(.system(size: 19))
                                .foregroundStyle(HearthPalette.ink)
                            Text(HearthPeopleWords.addsPhone)
                                .font(.system(size: 15))
                                .foregroundStyle(HearthPalette.secondary)
                        }
                    }
                    .tint(HearthPalette.done)
                    .accessibilityIdentifier("hw.letin.same")
                }

                if !(same && match != nil) {
                    HearthPeopleLevels(picked: level, prefix: "hw.letin") { level = $0 }
                }

                VStack(spacing: 12) {
                    HearthSheetButton(title: HearthPeopleWords.letIn, filled: true, id: "hw.letin.go") {
                        guard !sending else { return }

                        sending = true
                        Task {
                            let a = await people.letIn(ask, level: level, sameAs: same ? match : nil)
                            sending = false
                            line = HearthPeopleRule.letInLine(a)
                            if a == .done || a == .gone {
                                dismiss()
                            }
                        }
                    }
                    HearthSheetButton(title: HearthPeopleWords.cancel, filled: false, id: "hw.letin.cancel") {
                        dismiss()
                    }
                }
                .padding(.top, 4)

                if let line {
                    Text(line)
                        .font(.system(size: 17))
                        .foregroundStyle(HearthPalette.ember)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("hw.letin.line")
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.card.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}

// MARK: - A person's sheet (line 67, Job 14)

struct HearthPersonSheet: View {

    @ObservedObject
    private var people = HearthPeople.shared

    let id: String

    @State
    private var asking = false
    @State
    private var line: String?
    @State
    private var sending = false

    var body: some View {
        if let r = people.list?.row(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(r.name)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(HearthPalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 28)
                        .accessibilityIdentifier("hw.person.title")

                    HearthPeopleLevels(picked: r.level ?? HearthPeopleWords.startLevel, prefix: "hw.person") { word in
                        guard !sending, word != r.level else { return }

                        send("level", r, level: word)
                    }
                    Text(HearthPeopleWords.lowerNever)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.person.lower")

                    if r.state == .shut {
                        HearthSheetButton(title: HearthPeopleWords.openAgain, filled: false, id: "hw.person.open") {
                            guard !sending else { return }

                            send("open", r)
                        }
                    } else {
                        HearthSheetButton(title: HearthPeopleWords.takeOut, filled: false, id: "hw.person.takeout") {
                            asking = true
                        }
                    }

                    if let line {
                        Text(line)
                            .font(.system(size: 17))
                            .foregroundStyle(HearthPalette.ember)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("hw.person.line")
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
            .background(HearthPalette.card.ignoresSafeArea())
            .overlay(alignment: .bottom) { HearthPeopleFlash() }
            .presentationDragIndicator(.visible)
            .alert(HearthPeopleWords.takeOutTitle(r.name), isPresented: $asking) {
                Button(HearthPeopleWords.takeOut, role: .destructive) {
                    send("shut", r)
                }
                Button(HearthPeopleWords.cancel, role: .cancel) {}
            } message: {
                Text(HearthPeopleWords.takeOutBody)
            }
        }
    }

    private func send(_ what: String, _ r: HearthPeopleRow, level: String? = nil) {
        sending = true
        Task {
            let a = await people.change(what, r, level: level)
            sending = false
            line = HearthPeopleRule.changeLine(a)
        }
    }
}
