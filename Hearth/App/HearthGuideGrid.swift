//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthGuideGrid.swift: the guide of live TV as a time grid on the iPad (order 2026-11-21-1902-DHC, row DHC
// of the guide plan; the owner 2026-11-21, ledger A0362 and A0363) [via Engineer]. Ours, MPL-2.0.
// Drawn to order DGP's picked render `guide-grid-1` (lying down) and `guide-grid-upright-1` (standing up): the channels
// down the side, a logo and a name each with the heart after a hearted one's name; the half hours across the top; each
// programme a block as wide as its time, the ones on now raised and the later ones flat; the present time a thin ember
// line through every row, with no word. It reads order DHA's programmes (HearthGuide.shared, memory only), and asks the
// house again every minute while open so a listing changed or ended is drawn inside one minute (step 218). A tap on a
// block on now, on a channel at the side, or on a row with no guide plays the channel; a tap on a later block opens a
// card that says what it is and plays nothing. The rules and words are HearthGuideGridRules.swift.
//

import FactoryKit
import Foundation
import JellyfinAPI
import SwiftUI

/// The card of a later block: its lines, top to bottom (HearthGridRule.card).
private struct HearthGridCardLines: Identifiable, Equatable {
    let id = UUID()
    let lines: [String]
}

/// The Live TV page on the iPad: the guide as a time grid. Upstream's own states (loading, an error) stay upstream's.
struct HearthLiveGuideGrid: View {

    @ObservedObject
    var viewModel: PagingLibraryViewModel<HearthLiveChannels>

    let fallback: AnyView

    @ObservedObject
    private var guide = HearthGuide.shared

    @ObservedObject
    private var sw = HearthSwitch.shared

    /// When the grid opened: its first half hour and its last moment are fixed from it (step 209).
    @State
    private var opened = Date()

    @State
    private var now = Date()

    @State
    private var offsetX: CGFloat = 0

    @State
    private var card: HearthGridCardLines?

    @PlayMedia
    private var playMedia

    var body: some View {
        Group {
            if let r = sw.reading, !HearthGuideRule.shown(family: r.family, pinned: r.pinned) {
                // script section 4 line 29: the grid closes, a card with it, no programme's title stays, one line
                ZStack {
                    HearthCanvas()
                    Text(HearthLiveWords.familyLink)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(HearthPalette.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .accessibilityIdentifier("hw.guide.family")
                }
                .onAppear {
                    card = nil
                    guide.forget()
                }
            } else if sw.reading != nil, viewModel.state == .content, viewModel.elements.isNotEmpty {
                grid
            } else {
                fallback
            }
        }
        .task {
            // the grid follows the clock while it is open, and asks the house again each minute
            var ticks = 0
            let every = max(1, Int(HearthGridRule.askAgainSeconds / HearthGridRule.tickSeconds))
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HearthGridRule.tickSeconds))
                now = Date()
                ticks += 1
                if ticks % every == 0, let r = sw.reading, HearthGuideRule.shown(family: r.family, pinned: r.pinned),
                   let session = Container.shared.currentUserSession()
                {
                    await guide.refresh(channelIDs: viewModel.elements.compactMap(\.value?.id), userSession: session)
                }
            }
        }
    }

    private var grid: some View {
        GeometryReader { geo in
            let upright = geo.size.height > geo.size.width
            let column: CGFloat = upright ? 190 : 260
            let rowHeight: CGFloat = upright ? 124 : 92
            let visible = max(0, geo.size.width - column)
            let width = CGFloat(HearthGridRule.width(opened: opened))
            let entries = Array(viewModel.elements.enumerated())

            ScrollView(.vertical) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        HStack(alignment: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                ForEach(entries, id: \.element.id) { place, entry in
                                    HearthGridChannel(entry: entry, upright: upright) { play(entry) }
                                        .frame(width: column, height: rowHeight)
                                        .overlay(alignment: .bottom) { HearthPalette.hairline.frame(height: 1) }
                                        .onAppear {
                                            if place == viewModel.elements.count - 1 {
                                                viewModel.getNextPage()
                                            }
                                        }
                                }
                            }
                            .frame(width: column)

                            ScrollView(.horizontal) {
                                ZStack(alignment: .topLeading) {
                                    VStack(spacing: 0) {
                                        ForEach(entries, id: \.element.id) { _, entry in
                                            rowView(entry, width: width, visible: visible, upright: upright)
                                                .frame(width: width, height: rowHeight)
                                                .overlay(alignment: .bottom) { HearthPalette.hairline.frame(height: 1) }
                                        }
                                    }
                                    // the present time: a line down the grid, and no word marks it (line 33)
                                    HearthPalette.ember
                                        .frame(width: 2, height: rowHeight * CGFloat(entries.count))
                                        .offset(x: CGFloat(HearthGridRule.x(now, opened: opened)) - 1)
                                        .allowsHitTesting(false)
                                        .accessibilityElement()
                                        .accessibilityIdentifier("hw.grid.line")
                                }
                                .frame(width: width, alignment: .topLeading)
                            }
                            .scrollIndicators(.hidden)
                            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
                                offsetX = x
                            }
                        }
                        .padding(.bottom, 120)
                    } header: {
                        times(column: column, width: width)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .background(HearthPalette.canvas.ignoresSafeArea())
            .overlay {
                if let card {
                    cardView(card)
                }
            }
            .accessibilityIdentifier("hw.grid")
            .onAppear {
                #if DEBUG
                NSLog("%@", "HWLIVE grid draw rows=\(entries.count) upright=\(upright) at=\(Date().timeIntervalSince1970)")
                #endif
            }
        }
    }

    /// The half hours across the top, moving with the grid sideways; the row of times stays at the top.
    private func times(column: CGFloat, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: column, height: 1)
            ZStack(alignment: .topLeading) {
                ForEach(HearthGridRule.times(opened: opened), id: \.self) { t in
                    Text(HearthGuideRule.clock(t))
                        .font(.system(size: 17))
                        .foregroundStyle(HearthPalette.ink)
                        .fixedSize()
                        .offset(x: CGFloat(HearthGridRule.x(t, opened: opened)) + 12 - offsetX)
                        .accessibilityIdentifier("hw.grid.time")
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(HearthPalette.canvas)
        .overlay(alignment: .bottom) { HearthPalette.hairline.frame(height: 1) }
    }

    @ViewBuilder
    private func rowView(_ entry: ItemEntry, width: CGFloat, visible: CGFloat, upright: Bool) -> some View {
        switch HearthGridRule.row(guide.listings[entry.value?.id ?? ""] ?? [], now: now, opened: opened) {
        case .noGuide:
            // the words are the whole row, edge to edge, and a tap anywhere on it plays the channel (step 214)
            ZStack(alignment: .leading) {
                Color.clear
                Text(HearthGuideWords.noGuide)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.ink)
                    .frame(width: visible)
                    .offset(x: offsetX)
                    .accessibilityIdentifier("hw.grid.none")
            }
            .frame(width: width)
            .contentShape(Rectangle())
            .onTapGesture { play(entry) }

        case let .blocks(blocks, tail):
            ZStack(alignment: .topLeading) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                    let x0 = CGFloat(HearthGridRule.x(b.from, opened: opened))
                    let x1 = CGFloat(HearthGridRule.x(b.to, opened: opened))
                    HearthGridBlockView(block: b, onNow: HearthGridRule.tap(b, now: now) == .play, upright: upright)
                        .frame(width: max(0, x1 - x0 - 6))
                        .padding(.vertical, 8)
                        .offset(x: x0 + 3)
                        .onTapGesture { tap(b, entry: entry) }
                }
                if let tail {
                    // from the end of the last block to the grid's edge; a tap here plays nothing and opens nothing.
                    // The words stay in sight while the grid moves sideways over the stretch, as the no-guide words do.
                    let xt = CGFloat(HearthGridRule.x(tail, opened: opened))
                    let xs = max(xt, offsetX)
                    Color.clear
                        .frame(width: max(0, width - xt))
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {}
                        .offset(x: xt)
                    Text(HearthGridWords.nothingListed)
                        .font(.system(size: 18))
                        .foregroundStyle(HearthPalette.ink)
                        .padding(.leading, 18)
                        .frame(width: max(0, min(visible, width - xs)), alignment: .leading)
                        .frame(maxHeight: .infinity)
                        .allowsHitTesting(false)
                        .offset(x: xs)
                        .accessibilityIdentifier("hw.grid.tail")
                }
            }
            .frame(width: width, alignment: .topLeading)
        }
    }

    private func tap(_ b: HearthGridBlock, entry: ItemEntry) {
        switch HearthGridRule.tap(b, now: Date()) {
        case .play:
            play(entry)
        case .card:
            card = HearthGridCardLines(lines: HearthGridRule.card(b, channel: entry.value?.name ?? ""))
            #if DEBUG
            NSLog("%@", "HWLIVE grid card at=\(Date().timeIntervalSince1970)")
            #endif
        }
    }

    /// A tap plays the channel: no page, no card, no question first.
    private func play(_ entry: ItemEntry) {
        guard let item = entry.value else { return }

        card = nil
        #if DEBUG
        NSLog("%@", "HWLIVE grid play at=\(Date().timeIntervalSince1970)")
        #endif
        playMedia(intent: PlaybackIntent(item: item))
    }

    /// The card of a later block: what it is, and "Not on yet." It has no button; a tap anywhere else closes it.
    private func cardView(_ c: HearthGridCardLines) -> some View {
        ZStack {
            Color.black
                .opacity(0.12)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { card = nil }
                .accessibilityElement()
                .accessibilityIdentifier("hw.grid.card.outside")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(c.lines.enumerated()), id: \.offset) { i, line in
                    Text(line)
                        .font(i == 0 ? .system(size: 22, weight: .semibold) : .system(size: 17))
                        .foregroundStyle(i == 0 || line == HearthGridWords.notOnYet ? HearthPalette.ink : HearthPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, line == HearthGridWords.notOnYet ? 6 : 0)
                        .accessibilityIdentifier("hw.grid.card.line")
                }
            }
            .padding(24)
            .frame(maxWidth: 420, alignment: .leading)
            .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(HearthPalette.hairline, lineWidth: 1))
            .shadow(color: HearthPalette.shadow, radius: 14, y: 6)
            .contentShape(Rectangle())
            .onTapGesture {}
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hw.grid.card")
        }
    }
}

/// A channel at the side: its logo and its name, the heart after a hearted one's name. A tap plays it (step 212).
private struct HearthGridChannel: View {

    let entry: ItemEntry
    let upright: Bool
    let tap: () -> Void

    private var item: BaseItemDto? {
        entry.value
    }

    var body: some View {
        HStack(alignment: .center, spacing: upright ? 12 : 16) {
            ImageView(item?.imageSource(.primary, itemID: item?.id, environment: ImageSourceOptions(maxWidth: 200)))
                .aspectRatio(contentMode: .fit)
                .padding(9)
                .frame(width: upright ? 72 : 64, height: upright ? 72 : 64)
                .background(HearthPalette.card, in: Circle())
                .clipShape(Circle())
                .overlay(Circle().stroke(HearthPalette.hairline, lineWidth: 1))
                .accessibilityIdentifier("hw.grid.logo")
            HStack(alignment: .center, spacing: 6) {
                Text(item?.name ?? "")
                    .font(.system(size: upright ? 17 : 19, weight: .medium))
                    .foregroundStyle(HearthPalette.ink)
                    .lineLimit(upright ? 3 : 2)
                    .accessibilityIdentifier("hw.grid.name")
                if item?.userData?.isFavorite == true {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(HearthPalette.ember)
                        .accessibilityIdentifier("hw.grid.heart")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, upright ? 12 : 18)
        .padding(.trailing, 8)
        .contentShape(Rectangle())
        .onTapGesture(perform: tap)
        // order EDV (step 210): a press and hold hearts the channel or takes its heart off; a tap still plays
        .contextMenu {
            let hearted = item?.userData?.isFavorite == true
            Button(
                hearted ? HearthGridWords.heartOff : HearthGridWords.heartOn,
                systemImage: hearted ? "heart.slash" : "heart"
            ) {
                guard let session = Container.shared.currentUserSession() else { return }

                Task { try? await session.setFavorite(entry, to: !hearted) }
            }
            .accessibilityIdentifier("hw.grid.heart.toggle")
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hw.grid.channel")
    }
}

/// One programme: the ones on now raised (a card with a shadow, the title heavier), the later ones flat.
private struct HearthGridBlockView: View {

    let block: HearthGridBlock
    let onNow: Bool
    let upright: Bool

    var body: some View {
        Text(block.name)
            .font(.system(size: upright ? 18 : 19, weight: onNow ? .semibold : .regular))
            .foregroundStyle(HearthPalette.ink)
            .lineLimit(upright ? 2 : 1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(onNow ? HearthPalette.card : HearthPalette.canvas, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(HearthPalette.hairline, lineWidth: 1))
            .shadow(color: onNow ? HearthPalette.shadow : .clear, radius: 6, y: 2)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(onNow ? "hw.grid.block.now" : "hw.grid.block.later")
    }
}
