//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOwn.swift: a let-in person's own page under the gear (order 2026-12-03-2249-GAR, Hearth Watch G12)
// [via Ultra]. Ours, MPL-2.0. The words and the rules: HearthOwnRules.swift. Drawn as House is drawn (order GAN's own-page
// pick in design/2026-12-03-family: the large title, one soft card of roomy rows, the value quiet at the right), with
// the name the person typed at its head, then Level, Filters, About and Delete my profile. Nothing of the household's
// page and no four digits. The delete is the house's POST /media/people/me/delete (order GAI) with the kept ask token.
//

import SwiftUI

// MARK: - The one row in Settings, where a phone of the household has House

struct HearthOwnSection: View {

    /// Closes the gear's sheet (after a delete).
    let close: () -> Void

    @State
    private var open = false

    var body: some View {
        Section {
            Button {
                open = true
            } label: {
                HStack {
                    Text(HearthOwnWords.myProfile)
                        .foregroundStyle(HearthPalette.ink)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HearthPalette.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hw.settings.own")
            .accessibilityLabel(HearthOwnWords.myProfile)
            .navigationDestination(isPresented: $open) {
                HearthOwnPage(close: close)
            }
        }
    }
}

// MARK: - The page

struct HearthOwnPage: View {

    let close: () -> Void

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var levelOpen = false
    @State
    private var filtersOpen = false
    @State
    private var aboutOpen = false
    @State
    private var confirming = false
    @State
    private var busy = false
    @State
    private var line: String?

    private var ticked: String {
        HearthSwitchRule.ticked(mode: sw.shown?.mode, level: sw.shown?.level)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // own-page-3 with the critique's fix 1: the large name a short gap under the bar
                Text(HearthOwnRule.head(HearthOutside.keptName))
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hw.own.name")

                VStack(spacing: 0) {
                    row(HearthOwnWords.level, value: ticked, id: "hw.own.level") { levelOpen = true }
                    HearthPalette.hairline.frame(height: 1)
                    row(HearthOwnWords.filters, value: nil, id: "hw.own.filters") { filtersOpen = true }
                    HearthPalette.hairline.frame(height: 1)
                    row(HearthOwnWords.about, value: nil, id: "hw.own.about") { aboutOpen = true }
                }
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: HearthPalette.shadow, radius: 10, y: 3)

                // own-page-3: the way to leave on the canvas under the card, ember, its label on the rows' edge; fix 2:
                // no chevron, the whole row taps
                row(HearthOwnWords.delete, value: nil, id: "hw.own.delete", ink: HearthPalette.ember, chevron: false) {
                    line = nil
                    confirming = true
                }
                .padding(.top, 6)

                if let line {
                    Text(line)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("hw.own.line")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .navigationTitle(HearthOwnWords.myProfile)
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("own-page")
        .navigationDestination(isPresented: $levelOpen) {
            HearthOwnLevelPage()
        }
        .navigationDestination(isPresented: $filtersOpen) {
            HearthFiltersPage()
        }
        .navigationDestination(isPresented: $aboutOpen) {
            HearthAboutPage()
        }
        .alert(HearthOwnWords.deleteTitle, isPresented: $confirming) {
            Button(HearthOwnWords.deleteButton, role: .destructive) { delete() }
                .accessibilityIdentifier("hw.own.confirm.delete")
            Button(HearthOwnWords.cancel, role: .cancel) {}
                .accessibilityIdentifier("hw.own.confirm.cancel")
        } message: {
            Text(HearthOwnWords.deleteLine)
        }
        .task {
            await sw.read(why: "own page")
        }
    }

    private func row(
        _ title: String,
        value: String?,
        id: String,
        ink: Color = HearthPalette.ink,
        chevron: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            if !busy {
                action()
            }
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("\(id).name")
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.system(size: 19))
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("\(id).value")
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HearthPalette.secondary)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    /// POST /media/people/me/delete with the kept token; done, the phone keeps nothing of the profile and the gate
    /// draws the name card (line 62) with its field empty.
    private func delete() {
        guard let token = HearthOutside.token else { return }

        busy = true
        Task {
            let (status, _) = await HearthOutside.post(HearthOwnRule.deletePath, token: token)
            HearthLog.line("own page: the delete answered \(status)")
            busy = false
            switch HearthOwnRule.deleteAnswer(status: status) {
            case .done:
                close()
                HearthOutside.deleted()

            case let .sentence(s):
                line = s
            }
        }
    }
}

// MARK: - Level: the levels up to the one the owner set, nothing asked either way

struct HearthOwnLevelPage: View {

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var busy = false
    @State
    private var line: String?

    private var ticked: String {
        HearthSwitchRule.ticked(mode: sw.shown?.mode, level: sw.shown?.level)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(HearthOwnWords.level)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)

                let levels = HearthOwnRule.levels(words: sw.shown?.words ?? [])
                VStack(spacing: 0) {
                    ForEach(Array(levels.enumerated()), id: \.element) { i, level in
                        if i > 0 {
                            HearthPalette.hairline.frame(height: 1)
                        }
                        row(level)
                    }
                }
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                Text(HearthOwnWords.levelsLine)
                    .font(.system(size: 15))
                    .foregroundStyle(HearthPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("hw.own.levels.line")

                if let line {
                    Text(line)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(HearthPalette.ember)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("hw.own.levels.note")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("own-level")
        .task {
            await sw.read(why: "own level")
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
                        .accessibilityIdentifier("hw.own.levels.tick")
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier("hw.own.levels.row")
        .accessibilityLabel(level.word)
        .accessibilityValue(level.word == ticked ? "ticked" : "")
    }

    /// Either way, nothing asked: POST /media/switch {mode, level} with nothing else, the house's answer the new reading.
    private func pick(_ level: HearthLevel) {
        guard level.word != ticked else { return }

        line = nil
        busy = true
        Task {
            let answer = await sw.move(to: level, pin: nil)
            busy = false
            if case let .sentence(s) = answer {
                line = s
            } else if case let .wrong(s) = answer {
                line = s
            } else if case let .locked(s) = answer {
                line = s
            }
        }
    }
}
