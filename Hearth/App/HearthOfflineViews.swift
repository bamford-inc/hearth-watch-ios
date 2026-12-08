//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOfflineViews.swift: offline films on screen (order 2026-11-21-0902-DAZ) [via Engineer]. Ours, MPL-2.0.
// The film page's one control under Play, drawn to OpenAI's picked render (order DAS, critique PICK film-control-1:
// an outlined cream control, its sign at the left in the house's green, the bar under "Downloading" and "Paused at",
// the line under it in the quiet secondary ink); the three lengths of line 35; the second line under line 4's line
// (line 40); the list the second line opens (line 41, the films on the device: the timer and renew are order DBB's,
// the list's Media row and its full rules order DBD's). Every word is the script's (HearthOfflineRules.swift).
// Order DBB [via Engineer]: Renew under the time left on the page and on the film's row (line 38), the gone line, the
// list's foot line out of reach, line 37's line where a run-out film's row was, and the three-second line in the list.
// Order DBD [via Engineer]: the list whole (line 41 and 42, render downloads-list-1): each row's size read from its file
// and the total their sum, "Renew" at the left and "Remove download" at the right of the row, nothing of it on a pinned
// profile; its row in Media is UserViewLibrary's (HearthOfflineList.rowShown).
//

import FactoryKit
import JellyfinAPI
import SwiftUI

enum HearthOfflinePalette {
    /// The render's green: the sign, the bar, the tick.
    static let green = Color(red: 0x2F / 255, green: 0x5E / 255, blue: 0x3B / 255)
    static let track = Color(red: 0xE6 / 255, green: 0xDD / 255, blue: 0xCB / 255)
}

// MARK: - The control (line 34)

struct HearthOfflineControl: View {

    let item: BaseItemDto

    @ObservedObject
    private var offline = HearthOffline.shared
    @ObservedObject
    private var reach = HearthReach.shared
    @ObservedObject
    private var sw = HearthSwitch.shared

    @State
    private var lengths = false
    @State
    private var choice = false

    private var id: String? {
        item.id
    }

    var body: some View {
        drawn
        if HearthOfflineDebug.askPinned, item.type == .movie, sw.reading?.pinned == true {
            // the walk's ask as the pinned stand-in's device (order DBD, step 189); Debug only
            Color.clear.frame(width: 0, height: 0).onAppear {
                HearthOfflineDebug.log("ask-pinned")
                offline.download(item, days: HearthOfflineRule.defaultDays)
            }
        }
    }

    @ViewBuilder
    private var drawn: some View {
        let phase = offline.phase(id)
        if item.type == .movie,
           HearthOutsideShelf.downloadsShown(outside: HearthOutsideShelf.isOutside), // order GAS
           HearthOfflineRule.controlShown(pinned: sw.reading?.pinned, onDevice: phase != .none)
        {
            let failed = id.map { offline.couldNot.contains($0) } ?? false
            let words = HearthOfflineRule.words(phase, failed: failed)
            let greyed = HearthOfflineRule.downloadGreyed(unreachable: reach.unreachable, phase: phase)
            VStack(spacing: 8) {
                Button {
                    if phase == .none {
                        lengths = true
                    } else {
                        choice = true
                    }
                } label: {
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            sign(phase)
                                .frame(width: 26, height: 26)
                            Text(words.title)
                                .font(.body.weight(.medium))
                                .foregroundStyle(HearthPalette.ink)
                                .frame(maxWidth: .infinity)
                            Color.clear.frame(width: 26, height: 1)
                        }
                        if let fraction = bar(phase) {
                            HearthOfflineBar(fraction: fraction)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(greyed)
                .hearthGreyed(greyed)
                .accessibilityLabel(words.title)
                .accessibilityIdentifier("hw.offline.control")
                .confirmationDialog("", isPresented: $choice, titleVisibility: .hidden) {
                    if let c = HearthOfflineRule.choice(phase), let id {
                        Button(c, role: .destructive) {
                            if phase == .downloaded {
                                offline.remove(id)
                            } else {
                                offline.stop(id)
                            }
                        }
                        .accessibilityIdentifier("hw.offline.choice")
                    }
                }

                if let line = words.line {
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hw.offline.line")
                }
                if phase == .downloaded, let left = offline.timeLeft(id) {
                    Text(left)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("hw.offline.left")
                    if let c = offline.cleanedLine(id) { // order DKB
                        Text(c)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("hw.offline.cleaned")
                    }
                    if offline.gone(id) {
                        Text(HearthOfflineTimerWords.gone)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("hw.offline.gone")
                    }
                    if offline.renewShown(id), let id {
                        HearthOfflineRenewButton(id: id)
                    }
                }
                if let id, let room = offline.noRoom[id] {
                    Text(room)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hw.offline.noroom")
                }
                if let toast = offline.toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("hw.offline.toast")
                }
            }
            .sheet(isPresented: $lengths) {
                HearthOfflineLengths(item: item) {
                    lengths = false
                }
                .presentationDetents([.medium])
            }
            .onDisappear {
                // "until the page is left"
                if let id {
                    offline.couldNot.remove(id)
                    offline.noRoom[id] = nil
                }
            }
        }
    }

    private func bar(_ p: HearthOfflineRule.Phase) -> Double? {
        switch p {
        case let .downloading(n), let .paused(n): Double(n) / 100
        default: nil
        }
    }

    @ViewBuilder
    private func sign(_ p: HearthOfflineRule.Phase) -> some View {
        switch p {
        case .none:
            Image(systemName: "icloud.and.arrow.down")
                .font(.title3)
                .foregroundStyle(HearthOfflinePalette.green)

        case .gettingReady:
            ProgressView()
                .tint(HearthOfflinePalette.green)

        case let .downloading(n):
            ZStack {
                Circle().stroke(HearthOfflinePalette.track, lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: Double(n) / 100)
                    .stroke(HearthOfflinePalette.green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

        case .paused:
            Image(systemName: "pause.circle")
                .font(.title2)
                .foregroundStyle(HearthOfflinePalette.green)

        case .downloaded:
            Image(systemName: "checkmark.circle")
                .font(.title2)
                .foregroundStyle(HearthOfflinePalette.green)
        }
    }
}

struct HearthOfflineBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(HearthOfflinePalette.track)
                Capsule().fill(HearthOfflinePalette.green).frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 6)
    }
}

// MARK: - The three lengths (line 35)

struct HearthOfflineLengths: View {

    let item: BaseItemDto
    let close: () -> Void

    @State
    private var days = HearthOfflineRule.defaultDays

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(HearthOfflineWords.keepFor)
                .font(.title3.weight(.semibold))
                .foregroundStyle(HearthPalette.ink)
            VStack(spacing: 0) {
                ForEach(Array(HearthOfflineRule.lengths.enumerated()), id: \.offset) { i, d in
                    Button {
                        days = d
                    } label: {
                        HStack {
                            Text(HearthOfflineWords.lengths[i])
                                .foregroundStyle(HearthPalette.ink)
                            Spacer()
                            if days == d {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(HearthOfflinePalette.green)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("hw.offline.length")
                    .accessibilityLabel(HearthOfflineWords.lengths[i])
                    .accessibilityValue(days == d ? "ticked" : "")
                    if i < HearthOfflineRule.lengths.count - 1 {
                        HearthPalette.hairline.frame(height: 1).padding(.leading, 16)
                    }
                }
            }
            .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
            Text(HearthOfflineWords.removedByItself)
                .font(.footnote)
                .foregroundStyle(HearthPalette.secondary)
                .accessibilityIdentifier("hw.offline.removedby")
            Text(HearthOfflineWords.about(HearthOfflineRule.gb(HearthOfflineRule.estimateBytes(runTimeTicks: item.runTimeTicks))))
                .font(.footnote)
                .foregroundStyle(HearthPalette.secondary)
                .accessibilityIdentifier("hw.offline.size")
            Button {
                HearthOffline.shared.download(item, days: days)
                close()
            } label: {
                Text(HearthOfflineWords.download)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(HearthPalette.ember, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hw.offline.go")
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(HearthPalette.canvas.ignoresSafeArea())
    }
}

// MARK: - Renew (line 38, order DBB)

/// A text link, as the picked renders draw it: ember under the time left on the page (film-control-1), the house's green
/// on the film's row in the list (downloads-list-1).
struct HearthOfflineRenewButton: View {
    let id: String
    var onRow = false

    @ObservedObject
    private var offline = HearthOffline.shared

    var body: some View {
        Button {
            offline.renew(id)
        } label: {
            Text(HearthOfflineTimerWords.renew)
                .font(onRow ? .callout : .body.weight(.medium))
                .foregroundStyle(onRow ? HearthOfflinePalette.green : HearthPalette.ember)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(offline.renewing.contains(id))
        .accessibilityLabel(HearthOfflineTimerWords.renew)
        .accessibilityIdentifier("hw.offline.renew")
    }
}

// MARK: - The second line under line 4's line (line 40)

struct HearthOfflineExceptLine: View {

    @ObservedObject
    private var offline = HearthOffline.shared
    @ObservedObject
    private var reach = HearthReach.shared
    @ObservedObject
    private var sw = HearthSwitch.shared

    var body: some View {
        let n = offline.shown(pill: reach.mode).count
        if HearthOfflineList.exceptShown(pinned: sw.reading?.pinned, films: n) { // order DBD
            Button {
                // the line sits over the shell, outside its navigation: the list goes the way a link's page goes
                Container.shared.userSessionManager().routePublisher.send(NavigationRoute(id: "hearth-downloads") {
                    HearthDownloadsPage()
                })
            } label: {
                Text(HearthOfflineWords.except(n, device: HearthOfflineRule.deviceWord(isPad: UIDevice.current.userInterfaceIdiom == .pad)))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(HearthOfflinePalette.green)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("hw.offline.except")
        }
    }
}

// MARK: - The list (line 41, as far as this order needs it: the films on the device, a tap opens the page)

struct HearthDownloadsPage: View {

    @ObservedObject
    private var offline = HearthOffline.shared
    @ObservedObject
    private var reach = HearthReach.shared
    @ObservedObject
    private var sw = HearthSwitch.shared
    @ObservedObject
    private var fit = HearthStopFit.shared // order DQG

    @Router
    private var router

    /// A film's row, or line 37's line where a run-out film's row was, in title order (order DBB).
    private enum Entry: Identifiable {
        case film(HearthOfflineRecord)
        case ranOut(String)

        var id: String {
            switch self {
            case let .film(r): "f-" + r.item
            case let .ranOut(t): "r-" + t
            }
        }

        var title: String {
            switch self {
            case let .film(r): r.title
            case let .ranOut(t): t
            }
        }
    }

    var body: some View {
        // order DBD: a pinned profile has no list (and no way to one)
        let films = sw.reading?.pinned == true ? [] : offline.shown(pill: reach.mode)
            .filter { fit.fits(offline: $0) } // order DQG: under a stop time only what ends in time
        let sizes = films.map { HearthOffline.fileBytes($0.item) ?? $0.bytes ?? 0 } // the files' own sizes
        let entries = (films.map { Entry.film($0) } + offline.ranOut.map { Entry.ranOut($0) }).sorted { $0.title < $1.title }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let total = HearthOfflineList.total(sizes) {
                    Text(total)
                        .font(.callout)
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.offline.total")
                }
                if let toast = offline.toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("hw.offline.toast")
                }
                if !entries.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(entries) { e in
                            switch e {
                            case let .film(r): row(r)
                            case let .ranOut(t): ranOutRow(t)
                            }
                            if e.id != entries.last?.id {
                                HearthPalette.hairline.frame(height: 1).padding(.leading, 92)
                            }
                        }
                    }
                    .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(HearthPalette.hairline, lineWidth: 1))
                }
                if films.isEmpty {
                    Text(HearthOfflineWords.listEmpty)
                        .font(.callout)
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.offline.empty")
                }
                if HearthOfflineTimer.footShown(reachable: !reach.unreachable, films: films.count) {
                    Text(HearthOfflineTimerWords.renewFoot)
                        .font(.footnote)
                        .foregroundStyle(HearthPalette.secondary)
                        .accessibilityIdentifier("hw.offline.foot")
                }
            }
            .padding(16)
        }
        .background(HearthPalette.canvas.ignoresSafeArea())
        .navigationTitle(HearthOfflineWords.listTitle)
        .onAppear {
            HearthOfflineDebug.log(
                "list open films=\(films.count) ranout=\(offline.ranOut.count) bytes=\(sizes.map(String.init).joined(separator: ",")) total='\(HearthOfflineList.total(sizes) ?? "-")'"
            )
            Task { await offline.askShelf(force: true) }
        }
        .onDisappear {
            offline.ranOutSeen() // line 37: the line goes when the list is closed
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            offline.ranOutSeen() // the app left with the list open: the list is closed too
        }
    }

    private func ranOutRow(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(HearthPalette.ink)
            Text(HearthOfflineTimerWords.ranOut)
                .font(.footnote)
                .foregroundStyle(HearthPalette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hw.offline.ranout")
    }

    private func row(_ r: HearthOfflineRecord) -> some View {
        Button {
            if let item = offline.keptItem(r.item) {
                router.route(to: .item(item: item))
            }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let img = offline.poster(r.item) {
                        Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(Color.gray.opacity(0.2)).overlay(Image(systemName: "film").foregroundStyle(.secondary))
                    }
                }
                .frame(width: 62, height: 93)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.bottom, 28) // order DBD: the row's actions under the words, as the render draws them
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(HearthPalette.ink)
                    Text(HearthOfflineList.gb(tenths: HearthOfflineList.tenths(HearthOffline.fileBytes(r.item) ?? r.bytes ?? 0)))
                        .font(.footnote)
                        .foregroundStyle(HearthPalette.secondary)
                    if let left = offline.timeLeft(r.item) {
                        Text(left)
                            .font(.footnote)
                            .foregroundStyle(HearthPalette.secondary)
                    }
                    if let c = offline.cleanedLine(r.item.id) { // order DKB
                        Text(c)
                            .font(.footnote)
                            .foregroundStyle(HearthPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("hw.offline.row.cleaned")
                    }
                    if offline.gone(r.item) {
                        Text(HearthOfflineTimerWords.gone)
                            .font(.footnote)
                            .foregroundStyle(HearthPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hw.offline.row")
        .overlay(alignment: .bottom) {
            // order DBD: "Renew" at the left while offered, "Remove download" at the right (render downloads-list-1)
            HStack(spacing: 12) {
                if offline.renewShown(r.item) {
                    HearthOfflineRenewButton(id: r.item, onRow: true)
                }
                Spacer(minLength: 0)
                Button {
                    offline.remove(r.item)
                } label: {
                    Text(HearthOfflineWords.remove)
                        .font(.callout)
                        .foregroundStyle(HearthOfflinePalette.green)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HearthOfflineWords.remove)
                .accessibilityIdentifier("hw.offline.remove")
            }
            .padding(.leading, 90)
            .padding(.trailing, 14)
            .padding(.bottom, 10)
        }
    }
}
