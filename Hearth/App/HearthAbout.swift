//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthAbout.swift: About, under the gear on every profile (order 2026-12-03-2105-FZG) [via Ultra]. Ours,
// MPL-2.0. One row in upstream's Settings (HearthAboutSection, one added line there) opens one page drawn as House is
// drawn (the large title, the cream card, the house's type): the version and build from the bundle, "Built on
// Swiftfin. Plays with mpv and FFmpeg.", the line "The source of this build:" with the fork's address as a link, and a
// row per notice that opens its whole licence text. The notices are read from HearthNotices.json, which the build
// writes from the packages it resolves. The words and the file's rules: HearthAboutRules.swift.
//

import SwiftUI

// MARK: - The one row in Settings

/// Hooked into upstream's Settings by one added line; shown on every profile, before or after a person is let in.
struct HearthAboutSection: View {

    @State
    private var open = false

    var body: some View {
        Section {
            Button {
                open = true
            } label: {
                HStack {
                    Text(HearthAboutWords.about)
                        .foregroundStyle(HearthPalette.ink)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HearthPalette.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hw.settings.about")
            .accessibilityLabel(HearthAboutWords.about)
            .navigationDestination(isPresented: $open) {
                HearthAboutPage()
            }
        }
    }
}

// MARK: - The page

struct HearthAboutPage: View {

    @State
    private var shown: HearthNotice?

    private let notices: HearthNotices? = HearthAboutRule.parse(
        Bundle.main.url(forResource: HearthAboutRule.resource, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
    )

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(HearthAboutWords.about)
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)

                card {
                    line(HearthAboutWords.appName, size: 22, weight: .semibold, id: "hw.about.name")
                    rule
                    line(HearthAboutWords.version(version), id: "hw.about.version")
                    rule
                    line(HearthAboutWords.build(build), id: "hw.about.build")
                    rule
                    line(HearthAboutWords.builtOn, id: "hw.about.builton")
                    rule
                    VStack(alignment: .leading, spacing: 6) {
                        Text(HearthAboutWords.sourceLine)
                            .font(.system(size: 19))
                            .foregroundStyle(HearthPalette.ink)
                            .accessibilityIdentifier("hw.about.sourceline")
                        if let url = URL(string: HearthAboutWords.sourceURL) {
                            Link(destination: url) {
                                Text(HearthAboutWords.sourceText)
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(HearthPalette.ember)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityIdentifier("hw.about.source")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }

                if let notices, HearthAboutRule.whole(notices) {
                    list(HearthAboutWords.notices, HearthAboutRule.packages(notices), id: "hw.about.notices")
                    list(HearthAboutWords.insideHead, HearthAboutRule.inside(notices), id: "hw.about.insidehead")
                } else {
                    Text(HearthAboutWords.missing)
                        .font(.system(size: 19))
                        .foregroundStyle(HearthPalette.ink)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("hw.about.missing")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .screenTiming("about")
        .navigationDestination(item: $shown) { n in
            HearthNoticePage(notice: n)
        }
    }

    private var rule: some View {
        HearthPalette.hairline.frame(height: 1)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: HearthPalette.shadow, radius: 10, y: 3)
    }

    private func line(_ words: String, size: CGFloat = 19, weight: Font.Weight = .regular, id: String) -> some View {
        Text(words)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(HearthPalette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func list(_ head: String, _ rows: [HearthNotice], id: String) -> some View {
        Text(head)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(HearthPalette.ink)
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
        card {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, n in
                if i > 0 {
                    rule
                }
                Button {
                    shown = n
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(n.name)
                                .font(.system(size: 19))
                                .foregroundStyle(HearthPalette.ink)
                            Text(HearthAboutWords.detail(n))
                                .font(.system(size: 16))
                                .foregroundStyle(HearthPalette.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(HearthPalette.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HearthRowPress())
                .accessibilityIdentifier(HearthAboutRule.identifier(n))
            }
        }
    }
}

// MARK: - One notice, whole

struct HearthNoticePage: View {

    let notice: HearthNotice

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(notice.name)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(HearthPalette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hw.notice.name")
                Text(HearthAboutWords.detail(notice))
                    .font(.system(size: 17))
                    .foregroundStyle(HearthPalette.secondary)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("hw.notice.licence")
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(HearthAboutRule.paragraphs(notice.text).enumerated()), id: \.offset) { i, p in
                        Text(p)
                            .font(.system(size: 15))
                            .foregroundStyle(HearthPalette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier(i == 0 ? "hw.notice.text" : "hw.notice.more")
                    }
                }
                .padding(20)
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
    }
}
