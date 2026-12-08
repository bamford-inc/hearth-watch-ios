//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthGuide.swift: the guide of live TV as a list on the phone (order 2026-11-21-1902-DHA, row DHA of the
// guide plan; the owner 2026-11-21, ledger A0362 and A0363) [via Archiver]. Ours, MPL-2.0.
// One row a channel, its logo, its name, what is on now and what is next, drawn to order DGQ's picked render
// `guide-list-1` (one shared cream card, a fine rule between rows, the logo at the left, the heart on a hearted logo).
// What is on comes from the house alone, by the fork's own programme request (`Paths.getLiveTvPrograms`, the request of
// upstream's ChannelScheduleLibrary and ProgramsLibrary), asked for the channels of each page as Live TV opens, through
// a client with an ephemeral session so no answer is written to the device's cache. It is held in memory only and let go
// in Family mode. A tap anywhere on a row plays the channel. The rules and words are HearthGuideRules.swift.
//

import FactoryKit
import Foundation
import JellyfinAPI
import SwiftUI

/// The listings of the channels asked for, in memory only: nothing of the guide is kept on the device (line 33).
@MainActor
final class HearthGuide: ObservableObject {

    static let shared = HearthGuide()

    /// Each channel asked for, its programmes still to end within the hours asked; an empty list is a channel with none.
    @Published
    private(set) var listings: [String: [HearthGuideProgramme]] = [:]

    private init() {}

    /// The programmes of these channels from now to twelve hours ahead, one ask to the house.
    func load(channelIDs: [String], userSession: UserSession, replacing: Bool, keepOnFailure: Bool = false) async {
        let ids = channelIDs.filter(\.isNotEmpty)
        let started = Date()
        var found: [String: [HearthGuideProgramme]] = Dictionary(uniqueKeysWithValues: ids.map { ($0, []) })
        var count = 0
        var failed = false

        if ids.isNotEmpty {
            var parameters = Paths.GetLiveTvProgramsParameters()
            parameters.channelIDs = ids
            parameters.userID = userSession.user.id
            parameters.minEndDate = started
            parameters.maxStartDate = started.addingTimeInterval(HearthGuideRule.hoursAhead)
            parameters.sortBy = [.startDate]
            parameters.limit = HearthGuideRule.askLimit
            parameters.enableImages = false
            parameters.enableUserData = false
            parameters.enableTotalRecordCount = false

            do {
                let response = try await Self.client(userSession).send(Paths.getLiveTvPrograms(parameters: parameters))
                for p in response.value.items ?? [] {
                    guard let channel = p.channelID, found[channel] != nil, let start = p.startDate, let end = p.endDate,
                          let title = p.name, title.isNotEmpty
                    else { continue }

                    found[channel, default: []].append(HearthGuideProgramme(title: title, episode: p.episodeTitle, start: start, end: end))
                    count += 1
                }
            } catch {
                failed = true
            }
        }

        if failed, keepOnFailure {
            // order DHC: the grid's ask again; one that fails keeps what the grid has
            #if DEBUG
            NSLog("%@", "HWLIVE guide ask again failed, kept")
            #endif
            return
        }
        if replacing {
            listings = found
        } else {
            listings.merge(found) { _, new in new }
        }
        #if DEBUG
        let with = found.values.count(where: { !$0.isEmpty })
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        NSLog("%@", "HWLIVE guide ask channels=\(ids.count) programmes=\(count) with=\(with) failed=\(failed) ms=\(ms)")
        #endif
    }

    /// Order DHC: the grid asks the house again while it is open (every minute, HearthGridRule.askAgainSeconds), so a
    /// listing the house changed or ended is drawn inside one minute; an ask that fails keeps what there is.
    func refresh(channelIDs: [String], userSession: UserSession) async {
        guard listings.isNotEmpty else { return }

        await load(channelIDs: channelIDs, userSession: userSession, replacing: true, keepOnFailure: true)
    }

    /// Family mode, a pinned profile, a sign-out: nothing of the guide stays, not even in memory.
    func forget() {
        guard listings.isNotEmpty else { return }

        listings = [:]
        #if DEBUG
        NSLog("%@", "HWLIVE guide forget")
        #endif
    }

    /// What the row of this channel reads at `now`.
    func lines(_ channelID: String?, now: Date) -> HearthGuideLines {
        HearthGuideRule.lines(channelID.flatMap { listings[$0] } ?? [], now: now)
    }

    /// The person's own client on the house's address of the moment, on an ephemeral session and with no network
    /// logger: the answer is never written to the device's URL cache or to upstream's request log on disk.
    private static func client(_ userSession: UserSession) -> JellyfinClient {
        JellyfinClient(
            configuration: .swiftfinConfiguration(url: userSession.client.configuration.url, accessToken: userSession.client.accessToken),
            sessionConfiguration: URLSessionConfiguration.ephemeral
                .mutating(\.timeoutIntervalForRequest, with: 20)
                .hearthNetLogged // order GAS: Debug only
        )
    }
}

// MARK: - The list (render guide-list-1)

/// The Live TV page on the phone: the guide as a list. Upstream's own states (loading, an error) stay upstream's.
struct HearthLiveGuideList: View {

    @ObservedObject
    var viewModel: PagingLibraryViewModel<HearthLiveChannels>

    let fallback: AnyView

    @ObservedObject
    private var guide = HearthGuide.shared

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var now = Date()

    @PlayMedia
    private var playMedia

    var body: some View {
        Group {
            if let r = sw.reading, !HearthGuideRule.shown(family: r.family, pinned: r.pinned) {
                // script section 4 line 29: the guide closes, no programme's title stays, one line
                ZStack {
                    HearthCanvas()
                    Text(HearthLiveWords.familyLink)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .accessibilityIdentifier("hw.guide.family")
                }
                .onAppear { guide.forget() }
            } else if sw.reading != nil, viewModel.state == .content, viewModel.elements.isNotEmpty {
                list
            } else {
                fallback
            }
        }
        .task {
            // the guide follows the clock while it is open (line 33: inside one minute of a programme's end)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HearthGuideRule.tickSeconds))
                now = Date()
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(viewModel.elements.enumerated()), id: \.element.id) { place, entry in
                    if place > 0 {
                        HearthPalette.hairline.frame(height: 1)
                    }
                    HearthGuideRow(entry: entry, lines: guide.lines(entry.value?.id, now: now)) {
                        play(entry)
                    }
                    .onAppear {
                        if place == viewModel.elements.count - 1 {
                            viewModel.getNextPage()
                        }
                    }
                }
            }
            .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(HearthPalette.hairline, lineWidth: 1))
            .shadow(color: HearthPalette.shadow, radius: 10, y: 4)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(HearthPalette.canvas.ignoresSafeArea())
        .accessibilityIdentifier("hw.guide.list")
    }

    /// A tap anywhere on a row plays the channel: no page, no card, no question first.
    private func play(_ entry: ItemEntry) {
        guard let item = entry.value else { return }

        #if DEBUG
        NSLog("%@", "HWLIVE guide play at=\(Date().timeIntervalSince1970)")
        #endif
        playMedia(intent: PlaybackIntent(item: item))
    }
}

/// One channel: the logo (with the heart on a hearted one), the name, and under it the two lines or the no-guide words.
struct HearthGuideRow: View {

    let entry: ItemEntry
    let lines: HearthGuideLines
    let tap: () -> Void

    private var item: BaseItemDto? {
        entry.value
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            logo
            VStack(alignment: .leading, spacing: 6) {
                Text(item?.name ?? "")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .lineLimit(2)
                    .accessibilityIdentifier("hw.guide.name")
                switch lines {
                case .noGuide:
                    Text(HearthGuideWords.noGuide)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.guide.none")

                case let .lines(nowLine, nextLine):
                    Text(nowLine)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hw.guide.now")
                    Text(nextLine)
                        .font(.system(size: 16))
                        .foregroundStyle(HearthPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hw.guide.next")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hw.guide.row")
    }

    private var logo: some View {
        ZStack(alignment: .topTrailing) {
            ImageView(item?.imageSource(.primary, itemID: item?.id, environment: ImageSourceOptions(maxWidth: 200)))
                .aspectRatio(contentMode: .fit)
                .padding(10)
                .frame(width: 76, height: 76)
                .background(HearthPalette.canvas, in: Circle())
                .clipShape(Circle())
                .overlay(Circle().stroke(HearthPalette.hairline, lineWidth: 1))
                .accessibilityIdentifier("hw.guide.logo")
            if item?.userData?.isFavorite == true {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HearthPalette.ember)
                    .offset(x: 4, y: -2)
                    .accessibilityIdentifier("hw.guide.heart")
            }
        }
        .frame(width: 80, height: 80)
    }
}

// MARK: - A channel's own page: its Now and Next lines, or the no-guide words (step 151)

/// In place of upstream's row of programme posters on a channel's page (ItemContentGroupProvider, one hook).
struct HearthGuidePageGroup: ContentGroup {

    let id = "hearth-guide-page"
    let channelID: String?

    func body(with viewModel: Empty) -> some View {
        HearthGuidePageLines(channelID: channelID)
    }
}

struct HearthGuidePageLines: View {

    let channelID: String?

    @ObservedObject
    private var guide = HearthGuide.shared

    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var asked = false

    @State
    private var now = Date()

    var body: some View {
        // a stand that is always drawn, so the ask below runs before there is anything to show
        VStack(spacing: 0) {
            Color.clear.frame(height: 1)
            if asked, let r = sw.reading, HearthGuideRule.shown(family: r.family, pinned: r.pinned) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(guide.lines(channelID, now: now).texts, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 16))
                            .foregroundStyle(line.hasPrefix("Now: ") ? HearthPalette.ink : HearthPalette.secondary)
                            .accessibilityIdentifier(line.hasPrefix("Now: ") ? "hw.guide.now" : line
                                .hasPrefix("Next: ") ? "hw.guide.next" : "hw.guide.none")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                .edgePadding(.horizontal)
            }
        }
        .task(id: channelID) {
            guard let channelID, let session = Container.shared.currentUserSession(), let r = sw.reading,
                  HearthGuideRule.shown(family: r.family, pinned: r.pinned)
            else { return }

            await guide.load(channelIDs: [channelID], userSession: session, replacing: false)
            asked = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HearthGuideRule.tickSeconds))
                now = Date()
            }
        }
    }
}
