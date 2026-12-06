//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
import UIKit

// Order GAO (Hearth Watch G9, 2026-12-05) [via Engineer]: the name card and its one call. The words and the rules are
// HearthNameCardRules.swift (in the check); this file draws them to order GAN's picked render name-card-2 ("One Left
// Edge", with the critique's three fixes: the two quiet taps on the heading's edge, a muted house fill for the greyed
// button, the button on once the field holds a letter) and posts the ask.

/// POST /media/ask (order GAE) through the house's public name only: a person outside the house is given no house
/// address. No token is sent; the answer's token is kept in the app's own Keychain and nowhere else.
enum HearthAsk {

    @MainActor
    static func send(_ typed: String) async -> HearthAskOutcome {
        guard let name = HearthNameRule.clean(typed) else {
            HearthLog.line("ask: the name breaks the house's rule, nothing sent")
            return .refused(HearthNameWords.badName)
        }

        var req = URLRequest(
            url: HearthLink.tunnel.appending(path: "media/ask"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: HearthAskRule.body(
            name: name,
            device: HearthHousehold.shared.ownDeviceID(),
            model: UIDevice.current.model
        ))
        var status = 0
        var data: Data?
        if let (d, resp) = try? await URLSession(configuration: .ephemeral).data(for: req) {
            status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            data = d
        }
        #if DEBUG
        NSLog("%@", "HWASK sent status=\(status)")
        #endif
        let (outcome, token) = HearthAskRule.outcome(status: status, data: data)
        if let token {
            HearthKeychain.setOwn(HearthAskKeys.tokenItem, token)
            HearthLog.line("ask: the house took it, kept in the app's own group")
        } else {
            HearthLog.line("ask: the house answered \(status)")
        }
        return outcome
    }
}

/// Line 62: one card, one field, one button; under it two quiet taps. Nothing else on the screen.
struct HearthNameCard: View {

    @ObservedObject
    var model: HearthGateModel

    @State
    private var typed = ""

    @State
    private var refusal: String?

    @State
    private var busy = false

    @State
    private var aboutOpen = false

    @FocusState
    private var focused: Bool

    private var buttonOn: Bool {
        HearthNameRule.buttonOn(typed) && !busy
    }

    var body: some View {
        ZStack(alignment: .top) {
            HearthCanvas()
            VStack(alignment: .leading, spacing: 0) {
                card
                    .padding(.top, 104)
                quiet
                    .padding(.top, 22)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
        }
        .sheet(isPresented: $aboutOpen) {
            NavigationStack {
                HearthAboutPage()
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(HearthNameWords.title)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(HearthPalette.ink)
                .accessibilityIdentifier("hw.name.title")
            TextField("", text: $typed)
                .font(.system(size: 20))
                .foregroundStyle(HearthPalette.ink)
                .tint(HearthPalette.ember)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .disabled(busy)
                .padding(.horizontal, 16)
                .frame(height: 58)
                .background(HearthPalette.canvas.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(HearthPalette.hairline, lineWidth: 1))
                .padding(.top, 18)
                .accessibilityIdentifier("hw.name.field")
                .onSubmit { send() }
                .onChange(of: typed) { _, _ in
                    refusal = nil
                }
            Text(refusal ?? HearthNameWords.help)
                .font(.system(size: 16))
                .foregroundStyle(refusal == nil ? HearthPalette.secondary : HearthPalette.ember)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.leading, 2)
                .accessibilityIdentifier(refusal == nil ? "hw.name.help" : "hw.name.refusal")
            Button(action: send) {
                Text(HearthNameWords.button)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(buttonOn ? HearthPalette.card : HearthPalette.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(buttonOn ? HearthPalette.ember : HearthPalette.hairline, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(!buttonOn)
            .padding(.top, 20)
            .accessibilityIdentifier("hw.name.ask")
        }
        .padding(22)
        .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(HearthPalette.hairline, lineWidth: 1))
        .shadow(color: HearthPalette.shadow, radius: 18, y: 8)
    }

    /// The two quiet taps, on the heading's left edge, each a generous target.
    private var quiet: some View {
        VStack(alignment: .leading, spacing: 4) {
            quietTap(HearthNameWords.haveCode, id: "hw.name.code") {
                focused = false
                model.showCodeCard()
            }
            quietTap(HearthNameWords.about, id: "hw.name.about") {
                focused = false
                aboutOpen = true
            }
        }
        .padding(.leading, 22)
    }

    private func quietTap(_ words: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words)
                .font(.system(size: 17))
                .foregroundStyle(HearthPalette.secondary)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func send() {
        guard buttonOn else { return }

        busy = true
        refusal = nil
        let value = typed
        Task {
            let outcome = await HearthAsk.send(value)
            busy = false
            switch outcome {
            case .asked:
                focused = false
                await model.run(why: "asked")

            case let .refused(line):
                // the field keeps what was typed; one plain sentence under it
                refusal = line
            }
        }
    }
}

/// Step 284: the card gives way to one calm screen. Its first sentence only; the two words, the lines under them and
/// the move to the shelf are order GAP's (line 63).
struct HearthAskedView: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            HearthCanvas()
            Text(HearthNameWords.asked)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(HearthPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 126)
                .padding(.horizontal, 44)
                .accessibilityIdentifier("hw.asked.title")
        }
    }
}

/// The code card's way back to the name card (line 62: "with a way back"): an arrow at the top left, no letters drawn.
struct HearthCodeBack: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(HearthPalette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HearthNameWords.back)
        .accessibilityIdentifier("hw.code.back")
        .padding(.leading, 12)
        .padding(.top, 4)
    }
}
