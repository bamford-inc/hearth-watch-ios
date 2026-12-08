//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CryptoKit
import SwiftUI

// Order GAP (Hearth Watch G10, 2026-12-06) [via Ultra]: a person outside the house. The words and the rules are
// HearthOutsideRules.swift (in the check); this file holds the kept token's mark, the two reads (GET /media/ask and
// GET /media/seat, both through the house's public name only: a person outside the house is given no house address)
// and the three calm screens of lines 63, 64 and 65, drawn to order GAN's picked calm-line render.

@MainActor
enum HearthOutside {

    /// The gate reads the house again (a 401 or 403 seen by another part of the app).
    static let recheck = Notification.Name("hearth.outside.recheck")

    /// A short fingerprint of the kept token (never the token) once the house said `in` or `shut` for it.
    private static let letInKey = "hwOutsideIn"
    /// The house's two words for the ask, kept so a reopen with no answer draws the same screen. Words only.
    private static let wordsKey = "hwAskWords"

    static var token: String? {
        HearthKeychain.getOwn(HearthAskKeys.tokenItem)
    }

    private static func fingerprint(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    /// The kept token is a let-in person's sign-in.
    static func isLetIn(_ token: String) -> Bool {
        UserDefaults.standard.string(forKey: letInKey) == fingerprint(token)
    }

    static func markLetIn(_ token: String) {
        UserDefaults.standard.set(fingerprint(token), forKey: letInKey)
        UserDefaults.standard.removeObject(forKey: wordsKey)
    }

    static var keptWords: [String] {
        get { UserDefaults.standard.stringArray(forKey: wordsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: wordsKey) }
    }

    /// Order GAR: the name the person typed, kept when the house took the ask; the head of their own page.
    private static let nameKey = "hwAskName"

    static var keptName: String? {
        get { UserDefaults.standard.string(forKey: nameKey) }
        set { UserDefaults.standard.set(newValue, forKey: nameKey) }
    }

    /// The ask or the person is gone at the house: the token, its mark and the words go.
    static func drop() {
        HearthKeychain.setOwn(HearthAskKeys.tokenItem, nil)
        UserDefaults.standard.removeObject(forKey: letInKey)
        UserDefaults.standard.removeObject(forKey: wordsKey)
        UserDefaults.standard.removeObject(forKey: nameKey) // order GAR
        HearthLog.line("outside: the kept ask is gone at the house: dropped")
    }

    /// Order GAR: the person's own delete answered: nothing of the profile stays on the phone (the kept token, its mark,
    /// the name, the house's last answer), and the gate reads again, which clears the media sign-in and draws the name
    /// card (line 62) with its field empty.
    static func deleted() {
        drop()
        HearthSwitch.shared.forget()
        HearthHouse.shared.forget()
        HearthReach.shared.forget()
        HearthLog.line("outside: deleted at the house by their own phone: nothing of the profile kept")
        NotificationCenter.default.post(name: recheck, object: nil)
    }

    /// Order GAR: one POST to the house's public name with the kept token (the person's own delete).
    static func post(_ path: String, token: String) async -> (Int, Data?) {
        var req = URLRequest(
            url: HearthLink.tunnel.appending(path: path),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("{}".utf8)
        guard let (data, resp) = try? await session.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// The phone's sign-in is a let-in person outside the house.
    static var isOutside: Bool {
        HearthHousehold.shared.current()?.source == .outside
    }

    /// One call to the house's public name with the kept token.
    static func call(_ path: String, token: String) async -> (Int, Data?) {
        var req = URLRequest(
            url: HearthLink.tunnel.appending(path: path),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        #if DEBUG
        cfg.protocolClasses = [HearthNetLog.self] + (cfg.protocolClasses ?? [])
        #endif
        return URLSession(configuration: cfg)
    }()

    /// GET /media/ask with the kept token.
    static func read(_ token: String) async -> HearthAskState {
        let (status, data) = await call("media/ask", token: token)
        let state = HearthAskState.read(status: status, data: data)
        HearthLog.line("outside: GET /media/ask answered \(status)")
        #if DEBUG
        NSLog("%@", "HWOUT ask status=\(status) state=\(state.word)")
        #endif
        return state
    }
}

extension HearthAskState {
    /// The state's word for the Debug line (never the two words).
    var word: String {
        switch self {
        case .waiting: "waiting"
        case .letIn: "in"
        case .shut: "shut"
        case let .gone(s): "gone-\(s)"
        case .noAnswer: "none"
        }
    }
}

/// Line 65: the seat, asked before a person outside the house starts a film (PlayMediaAction).
@MainActor
final class HearthSeat: ObservableObject {

    static let shared = HearthSeat()

    /// Line 65's screen stands in place of the player.
    @Published
    var full = false

    func ask() async -> HearthSeatAnswer {
        guard let m = HearthHousehold.shared.current(), m.source == .outside else { return .play }

        let (status, data) = await HearthOutside.call("media/seat", token: m.token)
        let answer = HearthSeatRule.answer(status: status, data: data)
        HearthLog.line("outside: GET /media/seat answered \(status)")
        #if DEBUG
        NSLog("%@", "HWOUT seat status=\(status) answer=\(answer)")
        #endif
        switch answer {
        case .play: break
        case .full: full = true
        case .recheck: NotificationCenter.default.post(name: HearthOutside.recheck, object: nil)
        }
        return answer
    }
}

#if DEBUG
/// Debug only: every request the app's own sessions start is named in the log (method and path, never a query, a header
/// or a body), so a walk can read what a phone asked while it waited. It never handles a request.
final class HearthNetLog: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        if let url = request.url, URLProtocol.property(forKey: "hwNetSeen", in: request) == nil {
            NSLog("%@", "HWNET \(request.httpMethod ?? "GET") \(url.path)")
        }
        return false
    }
}
#endif

extension URLSessionConfiguration {

    /// Order GAS: in Debug, HearthNetLog names each request of this configuration's sessions (Jellyfin's own too, method
    /// and path only), so a walk reads what a phone outside the house asked of the server. Release: unchanged.
    var hearthNetLogged: URLSessionConfiguration {
        #if DEBUG
        protocolClasses = [HearthNetLog.self] + (protocolClasses ?? [])
        #endif
        return self
    }
}

// MARK: - The three calm screens (order GAN's calm-line render: the name card's canvas, words on one left edge)

/// Order GAN's fixes to calm-line-2: the three messages start at one height, About sits a little higher.
private enum HearthCalm {
    static let top: CGFloat = 200
    static let aboutLift: CGFloat = 40
}

/// About, the one thing on the calm screens that takes a tap (a generous target).
private struct HearthCalmAbout: View {

    @State
    private var open = false

    var body: some View {
        Button { open = true } label: {
            Text(HearthOutsideWords.about)
                .font(.system(size: 17))
                .foregroundStyle(HearthPalette.secondary)
                .frame(minWidth: 88, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("hw.calm.about")
        .sheet(isPresented: $open) {
            NavigationStack {
                HearthAboutPage()
            }
        }
    }
}

/// Line 63: asked, with the house's two words set large.
struct HearthAskedView: View {
    let words: [String]

    var body: some View {
        ZStack(alignment: .topLeading) {
            HearthCanvas()
            VStack(alignment: .leading, spacing: 0) {
                Text(HearthOutsideWords.asked)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.asked.title")
                if words.count == 2 {
                    // the pair set large on one line, the render's ink (calm-line-2)
                    Text(words.joined(separator: " "))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .foregroundStyle(HearthPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 22)
                        .accessibilityIdentifier("hw.asked.words")
                }
                Text(HearthOutsideWords.yourWords)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 22)
                    .accessibilityIdentifier("hw.asked.yours")
                Text(HearthOutsideWords.nothingElse)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .accessibilityIdentifier("hw.asked.nothing")
                Spacer(minLength: 0)
                HearthCalmAbout()
                    .padding(.bottom, HearthCalm.aboutLift)
            }
            .padding(.top, HearthCalm.top)
            .padding(.horizontal, 44)
        }
    }
}

/// Line 64: a person taken out. No field, no button, no name card.
struct HearthOutsideShutView: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            HearthCanvas()
            VStack(alignment: .leading, spacing: 0) {
                Text(HearthOutsideWords.shutTitle)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.shut.title")
                Text(HearthOutsideWords.shutBody)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .accessibilityIdentifier("hw.shut.body")
                Spacer(minLength: 0)
                HearthCalmAbout()
                    .padding(.bottom, HearthCalm.aboutLift)
            }
            .padding(.top, HearthCalm.top)
            .padding(.horizontal, 44)
        }
    }
}

/// Line 65: in place of the player, one line and one button, OK, which goes back to where Play was tapped.
struct HearthFullView: View {
    let done: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            HearthCanvas()
            VStack(alignment: .leading, spacing: 0) {
                Text(HearthOutsideWords.full)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .foregroundStyle(HearthPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hw.full.line")
                Button(action: done) {
                    Text(HearthOutsideWords.ok)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(HearthPalette.ember)
                        .frame(width: 150, height: 54)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(HearthPalette.ember, lineWidth: 1.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 30)
                .accessibilityIdentifier("hw.full.ok")
                Spacer(minLength: 0)
            }
            .padding(.top, HearthCalm.top)
            .padding(.horizontal, 44)
        }
    }
}
