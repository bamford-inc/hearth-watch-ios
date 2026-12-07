//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

enum HearthPalette {
    static let canvas = Color(red: 0xF4 / 255, green: 0xED / 255, blue: 0xE0 / 255)
    static let card = Color(red: 0xFB / 255, green: 0xF7 / 255, blue: 0xEF / 255)
    static let hairline = Color(red: 0xE2 / 255, green: 0xD8 / 255, blue: 0xC6 / 255)
    static let ink = Color(red: 0x1E / 255, green: 0x2A / 255, blue: 0x22 / 255)
    static let secondary = Color(red: 0x75 / 255, green: 0x69 / 255, blue: 0x5A / 255)
    static let ember = Color(red: 0xC8 / 255, green: 0x58 / 255, blue: 0x2A / 255)
    static let shadow = Color(red: 0x6B / 255, green: 0x4E / 255, blue: 0x2E / 255).opacity(0.10)
}

@MainActor
final class HearthGateModel: ObservableObject {

    @Published
    private(set) var screen: HearthScreen = .loading

    let household = HearthHousehold.shared
    private var running = false
    var busy: Bool {
        running
    }

    private var again = false
    /// Order GAQ (step 319): the quick reads after an open again, counted (HearthOutsideRule.reopenTries at most).
    private var reopenTries = 0
    /// Order GAO: the person tapped "I have a household code" on the name card; back clears it.
    private var wantsCode = false
    /// Order GAP: the house's two words for the kept ask (line 63), and step 292's mark on the name card.
    @Published
    private(set) var askWords: [String] = []
    @Published
    var ranOut = false
    private static let launched = Date()
    private static var perfLogged = false
    private static var healthStarted = false

    func run(why: String) async {
        if running {
            again = true
            return
        }
        running = true
        defer { running = false }
        repeat {
            again = false
            await decide(why: why)
        } while again
        if screen == .open, Container.shared.userSessionManager().state == .signedIn {
            HearthOpenLink.deliver() // order CGK: a link that came while the gate was deciding
            HearthOffline.shared.start() // order DAZ: the films on the device read, a film past its end removed
        }
        #if DEBUG
        if !Self.perfLogged {
            Self.perfLogged = true
            NSLog("%@", "HWPERF gate-open ms=\(Int(Date().timeIntervalSince(Self.launched) * 1000)) screen=\(screen)")
        }
        #endif
    }

    static func startHealth() {
        guard !healthStarted else { return }

        healthStarted = true
        #if DEBUG
        URLProtocol.registerClass(HearthNetLog.self) // order GAP: the walk reads what the phone asked
        #endif
        _ = launched // the gate's clock starts here, at the first frame, not at the first decision
        AppHealth.start(app: "hearthwatch", home: "shelf", send: HearthHealth.send)
    }

    private func decide(why: String) async {
        let manager = Container.shared.userSessionManager()
        HearthPerf.mark("gate-decide")
        if manager.state == .initial {
            HearthSeed.dropOrphans()
        }
        await manager.start()
        HearthPerf.mark("session-started")
        guard let m = household.current() else {
            if UserDefaults.standard.string(forKey: HearthSeed.seededForKey) != nil {
                await HearthSeed.clear()
            }
            // order GAO: the name card first; a kept ask shows the asked screen, never the name card again
            let asking = HearthKeychain.getOwn(HearthAskKeys.tokenItem) != nil
            if asking, askWords.isEmpty {
                askWords = HearthOutside.keptWords
            }
            screen = HearthFirstRule.screen(asking: asking, wantsCode: wantsCode)
            HearthLog.line("gate (\(why)): no household: \(screen)")
            // order GAP: a kept ask is read at the house (line 63): waiting, let in, taken out or gone
            if screen == .asked, let token = HearthOutside.token {
                await outside(token, letIn: false)
            }
            return
        }

        // order GAQ (step 319): a phone taken out and opened again keeps line 64's screen until the house answers in full
        let wasShut = screen == .outsideShut
        // order GAP: a let-in person's kept token: the house's word first, before any kept shelf is drawn (line 64)
        if m.source == .outside {
            let goOn = await outside(m.token, letIn: true)
            guard goOn else { return }
        }

        // order CGI: a phone the house last opened to draws its kept shelf at once; the house is asked behind it
        let reach = HearthReach.shared
        let lastOpen = reach.lastOpenDevice == m.device
            && UserDefaults.standard.string(forKey: HearthSeed.seededForKey) == m.device
            && manager.state == .signedIn
        if HearthOutsideRule.keptShelfFirst(lastOpen: lastOpen, wasShut: wasShut), screen != .open {
            screen = .open
            HearthPerf.mark("open-on-kept")
            HearthLog.line("gate (\(why)): open on the kept answer, the house asked behind")
        }

        var houseKey: String?
        if m.source != .outside { // order GAP: a person outside the house is given no house address, no LAN proof
            houseKey = await household.houseKey(for: m)
        }
        await HearthLink.check(keyHex: houseKey)
        let lanAsked = HearthLink.home
        var (status, data) = await call("GET", "media/switch", token: m.token)
        var lanStatus: Int?
        if lanAsked, HearthReachRule.noAnswer(status) {
            // the LAN proved the house a moment ago and then said nothing: the other address too
            lanStatus = status
            (status, data) = await call("GET", "media/switch", token: m.token, base: HearthLink.tunnel)
        }
        if status == 401 {
            await signedOut(m)
            return
        }
        let unreachable = HearthReachRule.unreachable(lanStatus: lanStatus, tunnelStatus: status)
        var answer = status == 200 ? SwitchAnswer.parse(data) : nil
        #if DEBUG
        // order CGL: step 36's trial phone with no admin mark, treated as open to it; the house's tab is not changed
        if ProcessInfo.processInfo.arguments.contains("-hwOpenHere"), answer != nil {
            answer?.tab = true
        }
        #endif
        if status == 200 {
            HearthSwitch.shared.took(data, why: why) // order CGK: the pill reads the same answer
        }
        let next = HearthReachRule.screen(lastOpen: lastOpen, unreachable: unreachable, answer: answer)
        if unreachable {
            reach.noAnswer()
        } else {
            reach.answered(answer, open: next == .open, device: m.device)
        }
        if HearthOutsideRule.holdsShut(wasShut: wasShut, unreachable: unreachable, signedIn: true) {
            holdShut(why, "the house did not answer (\(status))")
            return
        }
        guard next == .open else {
            screen = next
            HearthLog.line("gate (\(why)): \(status == 200 ? "tab false" : "no answer (\(status))"): the calm screen")
            return
        }

        if unreachable {
            screen = .open
            HearthLog.line("gate (\(why)): neither address answers: the kept shelf, Play greyed")
            return
        }

        var good = await sessionGood(for: m)
        if !good {
            good = await seed(m)
        }
        if good {
            // order CGJ: the cap read on every open, then at home or away by the house's own id
            if m.source != .outside { // order GAP: GET /media/server names house addresses; not asked from outside
                let (capStatus, capData) = await call("GET", "media/server", token: m.token)
                HearthCap.took(status: capStatus, data: capData)
            }
            await HearthHome.shared.check(why: why, opening: true)
            screen = .open
            reopenTries = 0
            HearthLog.line("gate (\(why)): open")
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-hwProofWhoami") {
                let (st, name) = await HearthSeed.usersMe()
                NSLog("%@", "HWPROOF users-me status=\(st) name=\(name ?? "-")")
            }
            #endif
        } else if HearthOutsideRule.holdsShut(wasShut: wasShut, unreachable: false, signedIn: false) {
            holdShut(why, "the media sign-in is not ready")
        } else if screen != .codeCard {
            screen = .notOpen
        }
    }

    /// Order GAQ (step 319): line 64's screen stays while the house's answer after an open again is short, and the house
    /// is read again in 3 seconds (ten times at most; then the 20 second reads of line 64 go on).
    private func holdShut(_ why: String, _ what: String) {
        screen = .outsideShut
        HearthLog.line("gate (\(why)): opened again at the house, \(what): line 64 stays")
        guard HearthOutsideRule.readsAgainSoon(tries: reopenTries) else { return }

        reopenTries += 1
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(HearthOutsideRule.reopenEvery))
            await self?.run(why: "opened again, read again")
        }
    }

    /// The stored session is this household's and the media side still takes its token (one more ask on a 401).
    private func sessionGood(for m: HearthMember) async -> Bool {
        let manager = Container.shared.userSessionManager()
        guard UserDefaults.standard.string(forKey: HearthSeed.seededForKey) == m.device, manager.state == .signedIn else {
            return false
        }

        let (status, _) = await HearthSeed.usersMe()
        if status == 401 {
            HearthLog.line("the media side refused the stored session: asking again")
            return false
        }
        return true
    }

    private func seed(_ m: HearthMember) async -> Bool {
        let (status, data) = await call("POST", "media/token", token: m.token)
        if status == 401 {
            await signedOut(m)
            return false
        }
        guard status == 200, let answer = TokenAnswer.parse(data, outside: m.source == .outside) else {
            HearthLog.line("POST /media/token answered \(status)")
            return false
        }

        do {
            // order DUM: the Debug -hwSeedAtHome seeds as on the house's Wi-Fi
            try await HearthSeed.seed(
                answer,
                home: m.source != .outside && (HearthLink.home || HearthDebug.seedAtHome), // order GAP
                device: m.device
            )
            return true
        } catch {
            HearthLog.line("seeding failed: \(error.localizedDescription)")
            return false
        }
    }

    private func signedOut(_ m: HearthMember) async {
        household.forget(m)
        HearthReach.shared.forget()
        HearthSwitch.shared.forget() // order CGK
        HearthHouse.shared.forget() // order CGL
        await HearthSeed.clear()
        screen = household.current() == nil
            ? HearthFirstRule.screen(asking: HearthKeychain.getOwn(HearthAskKeys.tokenItem) != nil, wantsCode: wantsCode)
            : .loading
        if screen == .loading {
            again = true
        }
    }

    private func call(_ method: String, _ path: String, token: String, base: URL? = nil) async -> (Int, Data?) {
        var req = URLRequest(
            url: (base ?? HearthLink.base).appending(path: path),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method == "POST" {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("{}".utf8)
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return (0, nil) }

        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// Order GAP: GET /media/ask with the kept token and the gate's move (HearthOutsideRule). True: on to the household's
    /// own path (the token call, the seed, the shelf) with the let-in person's token.
    @discardableResult
    private func outside(_ token: String, letIn: Bool) async -> Bool {
        let state = await HearthOutside.read(token)
        switch HearthOutsideRule.next(state, letIn: letIn) {
        case .asked:
            askWords = HearthOutsideRule.words(state, kept: HearthOutside.keptWords)
            HearthOutside.keptWords = askWords
            screen = .asked
            return false

        case .open:
            guard letIn else {
                HearthOutside.markLetIn(token)
                HearthLog.line("gate (outside): let in: on to the shelf")
                again = true // the household path now finds the let-in person
                return false
            }

            return true

        case .shut:
            if !letIn {
                HearthOutside.markLetIn(token)
            }
            screen = .outsideShut
            reopenTries = 0
            HearthLog.line("gate (outside): taken out: the not-open screen")
            return false

        case let .nameCard(ranOut):
            if letIn {
                await HearthSeed.clear()
            }
            HearthOutside.drop()
            askWords = []
            self.ranOut = ranOut
            screen = .nameCard
            return false
        }
    }

    /// Order GAO: "I have a household code" opens the code card of line 14; nothing is sent to the house.
    func showCodeCard() {
        wantsCode = true
        screen = .codeCard
        HearthLog.line("gate: the code card, from the name card")
    }

    /// Order GAO: the code card's way back lands on the name card.
    func backToNameCard() {
        wantsCode = false
        household.refusal = nil
        screen = HearthFirstRule.screen(asking: HearthKeychain.getOwn(HearthAskKeys.tokenItem) != nil, wantsCode: false)
        HearthLog.line("gate: back to \(screen)")
    }

    func submit(_ typed: String) async {
        guard HearthCode.clean(typed).count == 8 else { return }

        if await household.redeem(typed) {
            await run(why: "code card")
        }
    }
}

/// App health reports go to the house's own POST /app/health with the household token (Hearth and Home's sender).
enum HearthHealth {
    @MainActor
    static func send(_ body: Data) async -> Bool {
        guard let m = HearthHousehold.shared.current(), m.source != .outside else { return false }

        // order GAP

        var req = URLRequest(url: HearthLink.base.appending(path: "app/health"), timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("Bearer \(m.token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }

        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}

struct HearthGate: View {

    @StateObject
    private var model = HearthGateModel()

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @Environment(\.scenePhase)
    private var scenePhase

    @ObservedObject
    private var reach = HearthReach.shared

    /// Order DQI: the closing screen (HearthStopEnd.swift).
    @ObservedObject
    private var stopEnd = HearthStopEnd.shared

    /// Order GAP: line 65 in place of the player.
    @ObservedObject
    private var seat = HearthSeat.shared

    var body: some View {
        ZStack {
            switch model.screen {
            case .loading:
                HearthCanvas()

            case .nameCard:
                HearthNameCard(model: model)
                    .screenTiming("name-card")

            case .asked:
                HearthAskedView(words: model.askWords)
                    .screenTiming("asked")

            case .outsideShut:
                HearthOutsideShutView()
                    .screenTiming("outside-shut")

            case .codeCard:
                HearthCodeCard(model: model)
                    .overlay(alignment: .topLeading) {
                        // order GAO: the way back to the name card (line 62)
                        HearthCodeBack { model.backToNameCard() }
                    }
                    .screenTiming("code-card")

            case .notOpen:
                HearthNotOpenView()
                    .screenTiming("not-open")

            case .open:
                if userSessionManager.state == .signedIn, stopEnd.closing != .none {
                    // order DQI: the closing screen in place of the whole app: no shelf, not even for a moment
                    HearthStopClosing()
                } else if userSessionManager.state == .signedIn {
                    UserSessionRootView()
                        .safeAreaInset(edge: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                HearthUnreachableLine()
                            }
                        }
                        .overlay(alignment: .bottomLeading) {
                            HearthPerfMark()
                        }
                        .fullScreenCover(isPresented: $seat.full) {
                            // order GAP: line 65 in place of the player; OK goes back to where Play was tapped
                            HearthFullView { seat.full = false }
                        }
                        .screenTiming("shelf")
                } else {
                    HearthCanvas()
                }
            }
        }
        .tint(HearthPalette.ember)
        .task {
            HearthPerf.mark("gate-task")
            HearthGateModel.startHealth()
            HearthOutsideWatch.start() // order GAQ: a film playing for a person outside the house, taken out (step 316)
            await model.run(why: "launch")
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }

            AppHealth.foreground()
            Task { await model.run(why: "foreground") }
        }
        .task(id: reach.unreachable) {
            // order CGI: while neither address answers, ask again every 10 s; the line goes by itself on an answer
            while reach.unreachable, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }

                await model.run(why: "recheck")
            }
        }
        .task(id: (model.screen == .asked || model.screen == .outsideShut) && scenePhase == .active) {
            // order GAP: lines 63 and 64 are read again every 20 s while they show
            guard model.screen == .asked || model.screen == .outsideShut, scenePhase == .active else { return }

            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(HearthOutsideRule.every))
                guard !Task.isCancelled else { return }

                await model.run(why: "every 20 s")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: HearthOutside.recheck)) { _ in
            Task { await model.run(why: "the house refused a call") } // order GAP
        }
        .onChange(of: userSessionManager.state) { _, state in
            guard state == .signedOut, model.screen == .open else { return }

            Task { await model.run(why: "media signed out") }
        }
        .task(id: model.screen == .open && scenePhase == .active) {
            // order CGK: GET /media/switch every 30 s while the shelf is on screen (the open and every return are the
            // gate's own reads); every 5 s once a return time has passed, until the house says Family
            guard model.screen == .open, scenePhase == .active else { return }

            while !Task.isCancelled {
                let r = HearthSwitch.shared.reading
                let wait = HearthSwitchRule.nextRead(now: Date(), mode: r?.mode, until: r?.until)
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }

                await HearthSwitch.shared.read(why: "every \(Int(wait)) s")
            }
        }
        .onOpenURL { url in
            // order CGK: hearthwatch://item/<id>, a film's page by its link, once the shelf is open
            HearthOpenLink.take(url)
            if !model.busy, model.screen == .open {
                HearthOpenLink.deliver()
            }
        }
    }
}

struct HearthCanvas: View {
    var body: some View {
        HearthPalette.canvas.ignoresSafeArea()
    }
}

/// Order CGF pick first-open-1: one card, the title, one field, the help line. Script section 4 line 14.
struct HearthCodeCard: View {

    @ObservedObject
    var model: HearthGateModel

    @ObservedObject
    private var household = HearthHousehold.shared

    @State
    private var typed = ""

    @State
    private var busy = false

    @FocusState
    private var focused: Bool

    var body: some View {
        ZStack {
            HearthCanvas()
            VStack(spacing: 22) {
                Text(HearthWords.codeTitle)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("hw.code.title")
                TextField("", text: $typed)
                    .font(.system(size: 26, weight: .medium, design: .monospaced))
                    .foregroundStyle(HearthPalette.ink)
                    .tint(HearthPalette.ember)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .textContentType(.oneTimeCode)
                    .focused($focused)
                    .disabled(busy)
                    .padding(.horizontal, 18)
                    .frame(height: 64)
                    .background(HearthPalette.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(HearthPalette.hairline, lineWidth: 1))
                    .accessibilityIdentifier("hw.code.field")
                    .onSubmit { send() }
                    .onChange(of: typed) { _, value in
                        if HearthCode.clean(value).count == 8 {
                            send()
                        }
                    }
                Text(household.refusal ?? HearthWords.codeHelp)
                    .font(.system(size: 17))
                    .foregroundStyle(household.refusal == nil ? HearthPalette.secondary : HearthPalette.ember)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(household.refusal == nil ? "hw.code.help" : "hw.code.refusal")
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 30)
            .background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(HearthPalette.hairline, lineWidth: 1))
            .shadow(color: HearthPalette.shadow, radius: 18, y: 8)
            .padding(.horizontal, 22)
        }
        .onAppear { focused = true }
    }

    private func send() {
        guard !busy, HearthCode.clean(typed).count == 8 else { return }

        busy = true
        let value = typed
        Task {
            await model.submit(value)
            // the field stays, empty, so a refused code is not left on the screen
            typed = ""
            busy = false
            focused = true
        }
    }
}

/// Order CGF pick not-open-2: the one calm screen of script step 8, nothing that leads anywhere.
struct HearthNotOpenView: View {
    var body: some View {
        ZStack {
            HearthCanvas()
            VStack(spacing: 18) {
                Text(HearthWords.notOpenTitle)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(HearthPalette.ink)
                    .accessibilityIdentifier("hw.notopen.title")
                Text(HearthWords.notOpenBody)
                    .font(.system(size: 18))
                    .foregroundStyle(HearthPalette.secondary)
                    .accessibilityIdentifier("hw.notopen.body")
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 44)
        }
    }
}
