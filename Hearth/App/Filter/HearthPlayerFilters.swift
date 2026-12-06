//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthPlayerFilters.swift: Filters in the player's menu (order 2026-11-16-1943-CJP, F12)
// [via Ultra]. Ours, MPL-2.0. Drawn to order CJM's pick player-filters-3 (over the paused film, one soft card: the title,
// the top line, the six rows in their own divided card with each position at the right, one deep green Done, the foot
// line). The rows are order CJO's HearthSixRows and its positions sheet and pad (HearthFiltersSheetView), through the
// same store and the same route, so a row moves by the same PIN rule as on the page. The entry is one more of upstream's
// action buttons (VideoPlayerActionButton.hearthFilters). The panel is hooked into the player's own line
// (HearthPlayerLine, ours). Nothing of the rows is kept on the device, and nothing is kept per film.
// The rules: HearthPlayerFiltersRules.swift.
//

import SwiftUI

// MARK: - The entry in upstream's menu

enum HearthPlayerFiltersMenu {

    /// Upstream's menu list with Filters last on an adult's phone (one line in VideoPlayer+ActionButtons.swift).
    @MainActor
    static func with(_ resolved: [VideoPlayerActionButton]) -> [VideoPlayerActionButton] {
        HearthPlayerFiltersRule.menu(resolved, entry: .hearthFilters, pinned: HearthSwitch.shared.reading?.pinned)
    }
}

/// The menu's Filters (upstream's view(for:) draws it for .hearthFilters).
struct HearthPlayerFiltersEntry: View {

    @Environment(MediaSession.self)
    private var mediaSession

    var body: some View {
        Button(HearthFiltersWords.filters, systemImage: VideoPlayerActionButton.hearthFilters.systemImage) {
            HearthPlayerFiltersModel.shared.open(mediaSession)
        }
        .accessibilityIdentifier("hw.player.filters")
    }
}

// MARK: - Open, Done, and the film

@MainActor
final class HearthPlayerFiltersModel: ObservableObject {

    static let shared = HearthPlayerFiltersModel()

    @Published
    private(set) var isOpen = false
    @Published
    private(set) var busy = false
    /// The page's store, new at each open, closed at Done: memory only.
    private(set) var store = HearthFiltersStore()

    private weak var session: MediaSession?
    private var wasPlaying = false
    private var pausedAt = 0.0

    private init() {}

    private var position: Double {
        guard let c = session?.seconds.components else { return 0 }

        return Double(c.seconds) + Double(c.attoseconds) / 1e18
    }

    /// A tap on Filters: the film pauses, then the rows are read.
    func open(_ s: MediaSession) {
        guard !isOpen else { return }

        session = s
        wasPlaying = s.playbackRequestStatus == .playing
        store = HearthFiltersStore()
        isOpen = true
        Task {
            await run(HearthPlayerFiltersRule.onOpen())
        }
    }

    /// Done: the film's moments asked for again and applied, then the film goes on from where it paused.
    func done() {
        guard isOpen, !busy else { return }

        busy = true
        Task {
            await run(HearthPlayerFiltersRule.onDone(wasPlaying: wasPlaying))
            close()
        }
    }

    /// The player went away with the rows open: nothing plays, the rows go.
    func close() {
        store.close()
        isOpen = false
        busy = false
        session = nil
    }

    /// The steps in their order, each finished before the next.
    private func run(_ steps: [HearthPlayerFiltersRule.Step]) async {
        for s in steps {
            switch s {
            case .pause:
                session?.setPlaybackRequestStatus(status: .paused)
                pausedAt = position
                #if DEBUG
                NSLog("%@", "HWFILTER player open pos=\(r3(pausedAt)) playing=\(wasPlaying)")
                still()
                #endif

            case .load:
                await store.load(why: "player")

            case .ask:
                let ms = await HearthFilterObserver.current?.askNow() ?? -1
                #if DEBUG
                NSLog("%@", "HWFILTER player done pos=\(r3(position)) ask_ms=\(ms)")
                #endif

            case .play:
                isOpen = false
                session?.setPlaybackRequestStatus(status: .playing)
                #if DEBUG
                let from = pausedAt
                let resumed = position
                let playing = session // held for the reading below: the panel lets go of the session at close
                NSLog("%@", "HWFILTER player resume pos=\(r3(resumed)) paused=\(r3(from))")
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1.5))
                    guard let self, let c = playing?.seconds.components else { return }

                    // where it went on from (within 2 s of the pause, not over), and that it is moving again
                    let at = Double(c.seconds) + Double(c.attoseconds) / 1e18
                    let ok = HearthPlayerFiltersRule.wentOn(pausedAt: from, goingOnAt: resumed)
                    NSLog(
                        "%@",
                        "HWFILTER player going-on pos=\(r3(at)) from=\(r3(resumed)) paused=\(r3(from)) within=\(ok) moving=\(at > resumed + 0.3)"
                    )
                }
                #endif
            }
        }
    }

    #if DEBUG
    /// The walk's proof that the picture is not moving: the position again 3 seconds after the pause, rows still open.
    private func still() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, isOpen else { return }

            NSLog("%@", "HWFILTER player still pos=\(r3(position)) paused=\(r3(pausedAt))")
        }
    }
    #endif

    private func r3(_ x: Double) -> Double {
        (x * 1000).rounded() / 1000
    }
}

// MARK: - The panel over the paused film (player-filters-3)

/// Hooked into the player's own line (HearthPlayerLine): draws nothing until Filters is tapped.
struct HearthPlayerFiltersPanel: View {

    @ObservedObject
    private var model = HearthPlayerFiltersModel.shared

    var body: some View {
        ZStack {
            if model.isOpen {
                HearthPlayerFiltersCard(store: model.store)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.isOpen)
        .onDisappear {
            if model.isOpen {
                model.close()
            }
        }
    }
}

struct HearthPlayerFiltersCard: View {

    @ObservedObject
    var store: HearthFiltersStore

    @ObservedObject
    private var model = HearthPlayerFiltersModel.shared

    @State
    private var sheet: HearthFiltersSheet?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // the paused film behind, dimmed; a tap on it does nothing (Done is the way back)
                Color.black
                    .opacity(0.8)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}

                ScrollView {
                    VStack {
                        Spacer(minLength: 0)
                        card
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hw.pfilters")
        .sheet(item: $sheet) { s in
            HearthFiltersSheetView(sheet: s, store: store)
        }
    }

    private var card: some View {
        VStack(spacing: 14) {
            Text(HearthFiltersWords.filters)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("hw.pfilters.title")

            Text(HearthPlayerFiltersWords.top)
                .font(.system(size: 16))
                .foregroundStyle(HearthPalette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hw.pfilters.top")

            if let note = store.note {
                Text(note)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(HearthPalette.ember)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.filters.note")
            }

            if let a = store.answer {
                HearthSixRows(rows: HearthFiltersRule.pageRows(a)) { r in
                    if !model.busy {
                        sheet = .row(r)
                    }
                }
                .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(HearthPalette.hairline, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            } else if store.note == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }

            Button {
                model.done()
            } label: {
                Text(HearthPlayerFiltersWords.done)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(HearthPalette.card)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(HearthPalette.done, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(model.busy)
            .accessibilityIdentifier("hw.pfilters.done")

            Text(HearthPlayerFiltersWords.foot)
                .font(.system(size: 15))
                .foregroundStyle(HearthPalette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("hw.pfilters.foot")
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
        .shadow(color: HearthPalette.shadow, radius: 10, y: 3)
        .frame(maxWidth: 440)
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
    }
}
