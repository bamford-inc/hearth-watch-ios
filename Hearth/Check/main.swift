//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/Check: Hearth Watch's house rules as a plain check (order 2026-11-15-1914-CGH) [via Engineer]. Ours, MPL-2.0.
// The shape of Hearth and Home's tools/bikcheck: compiled with Hearth/App/HearthRules.swift by run.sh, no simulator.
//   run.sh [fork root] [user script]   prints one line per rule and "<n> checks, <p> passed, <f> failed"; exit 1 on a fail
//

import Foundation

var passed = 0
var failed = 0

func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    if ok {
        passed += 1
    } else {
        failed += 1
    }
    print("\(ok ? "PASS" : "FAIL") \(name)\(ok || detail.isEmpty ? "" : ": " + detail)")
}

let args = CommandLine.arguments
let root = args.count > 1 ? args[1] : FileManager.default.currentDirectoryPath
let scriptPath = args.count > 2 ? args[2] : NSString(string: "~/build/HearthWatch-tools/USER-SCRIPT.md").expandingTildeInPath

func read(_ rel: String) -> String {
    (try? String(contentsOfFile: root + "/" + rel, encoding: .utf8)) ?? ""
}

let appFiles = ((try? FileManager.default.contentsOfDirectory(atPath: root + "/Hearth/App")) ?? [])
    .filter { $0.hasSuffix(".swift") }
    .sorted()
let sources = Dictionary(uniqueKeysWithValues: appFiles.map { ($0, read("Hearth/App/" + $0)) })

/// The text of one function: from its signature to the next "static func", "func " or the end of its type.
func body(of signature: String, in text: String) -> String {
    guard let start = text.range(of: signature) else { return "" }

    let rest = text[start.upperBound...]
    let next = ["\n    static func ", "\n    func ", "\n    private func ", "\n}\n"]
        .compactMap { rest.range(of: $0)?.lowerBound }
        .min() ?? rest.endIndex
    return String(rest[..<next])
}

// 1. The gate's order: no household, not open, open.
let openAnswer = SwitchAnswer(tab: true, tabSetting: "admin")
// order GAO: no household now shows the name card first (line 62); the code card is one tap from it
check("gate: no household shows the name card (GAO)", HearthGateRule.screen(hasHousehold: false, answer: nil) == .nameCard)
check(
    "gate: no household shows the name card even when the house would open (GAO)",
    HearthGateRule.screen(hasHousehold: false, answer: openAnswer) == .nameCard
)
check(
    "gate: a household the house has not opened to sees the calm screen",
    HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer(tab: false, tabSetting: "admin")) == .notOpen
)
check(
    "gate: a household the house opened to sees the shelf",
    HearthGateRule.screen(hasHousehold: true, answer: openAnswer) == .open
)

// 2. The tab rule: off, admin and all against an admin-marked and a plain device; no answer is the calm screen.
func serverTab(_ setting: String, admin: Bool) -> Bool {
    setting == "all" || (setting == "admin" && admin)
}

for setting in ["off", "admin", "all"] {
    for admin in [true, false] {
        let json = "{\"tab\": \(serverTab(setting, admin: admin)), \"tab_setting\": \"\(setting)\"}"
        let got = HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer.parse(Data(json.utf8)))
        let want: HearthScreen = serverTab(setting, admin: admin) ? .open : .notOpen
        check(
            "tab \(setting), \(admin ? "admin-marked" : "plain") device: \(want == .open ? "shelf" : "calm screen")",
            got == want
        )
    }
}

check("tab: no answer is the calm screen", HearthGateRule.screen(hasHousehold: true, answer: nil) == .notOpen)
check(
    "tab: an answer with no tab field is the calm screen",
    HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer.parse(Data("{\"tab_setting\":\"all\"}".utf8))) == .notOpen
)
check(
    "tab: a tab that is not a boolean is the calm screen",
    HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer.parse(Data("{\"tab\":\"yes\"}".utf8))) == .notOpen
)
check(
    "tab: an answer that is not JSON is the calm screen",
    HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer.parse(Data("<html>".utf8))) == .notOpen
)
check(
    "tab: true with the setting off is the calm screen",
    HearthGateRule.screen(hasHousehold: true, answer: SwitchAnswer(tab: true, tabSetting: "off")) == .notOpen
)

// 3. The shared items are only read, never written or deleted by Hearth Watch.
let keychain = sources["HearthKeychain.swift"] ?? ""
let readShared = body(of: "static func readShared", in: keychain)
check("shared: HearthKeychain.readShared exists and asks the shared group", readShared.contains("HearthKeys.sharedGroup"))
check(
    "shared: readShared only reads (no SecItemAdd, SecItemUpdate or SecItemDelete)",
    !["SecItemAdd", "SecItemUpdate", "SecItemDelete"].contains { readShared.contains($0) }
)
var sharedUses: [String] = []
for (file, text) in sources {
    let n = text.components(separatedBy: "HearthKeys.sharedGroup").count - 1
    if n > 0 {
        sharedUses.append("\(file):\(n)")
    }
}

check("shared: the shared group is named only in readShared", sharedUses == ["HearthKeychain.swift:1"], sharedUses.joined(separator: " "))
check(
    "shared: no file of the app writes to Hearth and Home's service",
    !sources.contains { $0.value.contains("sharedService") && $0.key != "HearthKeychain.swift" && $0.key != "HearthRules.swift" }
)
let entitlements = read("Swiftfin/Resources/Swiftfin.entitlements")
let groups = entitlements.components(separatedBy: "<string>").dropFirst().map { $0.components(separatedBy: "</string>")[0] }
check(
    "entitlements: the app's own group first, the shared group second, nothing else",
    groups == ["$(AppIdentifierPrefix)$(HW_BUNDLE_ID)", "$(AppIdentifierPrefix)$(HW_HOUSEHOLD_GROUP)"],
    groups.joined(separator: ", ")
)
check(
    "entitlements: keychain-access-groups is the only key, no Wi-Fi name",
    entitlements.components(separatedBy: "<key>").count == 2 && !entitlements.contains("wifi-info")
)

// 4. A code-card household is kept in the app's own group.
let household = sources["HearthHousehold.swift"] ?? ""
let redeem = body(of: "func redeem(", in: household)
check("code card: the redeemed token is kept with setOwn", redeem.contains("HearthKeychain.setOwn(HearthKeys.tokenItem, token)"))
check(
    "code card: setOwn names the app's own group and service",
    body(of: "static func setOwn", in: keychain).contains("HearthKeys.ownGroup")
        && body(of: "static func setOwn", in: keychain).contains("HearthKeys.ownService")
)
check("code card: nothing in the app can write a shared item (no setShared)", !sources.values.contains { $0.contains("setShared") })
check(
    "code card: redeem posts auth/redeem with code, device, person and name",
    redeem.contains("\"auth/redeem\"") && ["\"code\"", "\"device\"", "\"person\"", "\"name\""].allSatisfy(redeem.contains)
)

// 5. A session is seeded only from a POST /media/token answer.
let signIns = sources.filter { $0.value.contains("signIn(userID:") }.map(\.key)
check("seed: the borrowed sign-in is called only by HearthSeed", signIns == ["HearthSeed.swift"], signIns.joined(separator: " "))
let gate = sources["HearthGate.swift"] ?? ""
let seedCalls = sources.filter { $0.value.contains("HearthSeed.seed(") }.map(\.key)
check("seed: HearthSeed.seed is called only by the gate", seedCalls == ["HearthGate.swift"], seedCalls.joined(separator: " "))
let gateSeed = body(of: "private func seed(", in: gate)
check(
    "seed: the gate seeds only after POST media/token and TokenAnswer.parse",
    gateSeed.contains("call(\"POST\", \"media/token\"") && gateSeed.contains("TokenAnswer.parse(data") // order GAP: parse(data, outside:)
        && gateSeed.range(of: "media/token")!.lowerBound < gateSeed.range(of: "HearthSeed.seed(")!.lowerBound
)
check("seed: a TokenAnswer can only be made by parse (private init)", (sources["HearthRules.swift"] ?? "").contains("private init(userID"))
let full = "{\"user_id\":\"u\",\"access_token\":\"t\",\"lan_url\":\"http://192.0.2.10:8096\",\"public_url\":\"https://media.house.example\",\"server_id\":\"s\"}"
check("seed: a whole answer parses", TokenAnswer.parse(Data(full.utf8)) != nil)
for field in ["user_id", "access_token", "lan_url", "public_url", "server_id"] {
    var obj = try! JSONSerialization.jsonObject(with: Data(full.utf8)) as! [String: Any]
    obj.removeValue(forKey: field)
    let data = try! JSONSerialization.data(withJSONObject: obj)
    check("seed: an answer without \(field) seeds nothing", TokenAnswer.parse(data) == nil)
}

check("seed: an error answer seeds nothing", TokenAnswer.parse(Data("{\"error\":\"This phone is not set up for Watch.\"}".utf8)) == nil)

// 6. The words of steps 8, 58 and 60, letter for letter with the script.
let script = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
check("script: read \(scriptPath)", !script.isEmpty)
func quotes(_ line: String) -> [String] {
    let rx = try! NSRegularExpression(pattern: "\"([^\"]+)\"")
    return rx.matches(in: line, range: NSRange(line.startIndex..., in: line)).map { String(line[Range($0.range(at: 1), in: line)!]) }
}

let walk5c = script.components(separatedBy: "### 5c.").dropFirst().joined()
func stepLine(_ n: Int) -> String {
    walk5c.components(separatedBy: "\n").first { $0.hasPrefix("\(n). ") } ?? ""
}

check(
    "words: step 8, the calm screen",
    quotes(stepLine(8)) == [HearthWords.notOpenTitle, HearthWords.notOpenBody],
    quotes(stepLine(8)).joined(separator: " | ")
)
check(
    "words: step 58, the code card",
    quotes(stepLine(58)) == [HearthWords.codeTitle, HearthWords.codeHelp],
    quotes(stepLine(58)).joined(separator: " | ")
)
check("words: step 60, a wrong code", quotes(stepLine(60)) == [HearthWords.codeWrong], quotes(stepLine(60)).joined(separator: " | "))
let line13 = script.components(separatedBy: "\n").first { $0.hasPrefix("13. **A phone the house has not opened") } ?? ""
let line14 = script.components(separatedBy: "\n").first { $0.hasPrefix("14. **The first open on a device without") } ?? ""
check(
    "words: section 4 line 13 holds both calm-screen sentences",
    line13.contains(HearthWords.notOpenTitle) && line13.contains(HearthWords.notOpenBody)
)
check(
    "words: section 4 line 14 holds the card's three sentences",
    [HearthWords.codeTitle, HearthWords.codeHelp, HearthWords.codeWrong].allSatisfy(line14.contains)
)
let banned = ["Jellyfin", "Swiftfin", "server", "token", "transcode", "policy"]
let words = [
    HearthWords.notOpenTitle,
    HearthWords.notOpenBody,
    HearthWords.codeTitle,
    HearthWords.codeHelp,
    HearthWords.codeWrong,
    HearthWords.codeOffline
]
check(
    "words: no house sentence carries Jellyfin, Swiftfin, server, token, transcode or policy",
    !words.contains { w in banned.contains { w.lowercased().contains($0.lowercased()) } }
)

// 7. A token, a code or a key never appears in a log line.
let samples = [
    "code ABCD-EFGH typed",
    "code K7MN2PQR typed",
    "key " + String(repeating: "a1", count: 32),
    "media " + String(repeating: "f", count: 32),
    "household " + String(repeating: "Zx_9-", count: 8)
]
for s in samples {
    let out = HearthLog.scrub(s)
    check("log: scrubbed (\(s.prefix(9))...)", out.contains("<hidden>") && out.count < s.count + 9)
}

check("log: a plain line passes unchanged", HearthLog.scrub("gate (launch): open") == "gate (launch): open")
let interp =
    try! NSRegularExpression(pattern: "(HearthLog\\.line|print|NSLog)\\(.*\\\\\\([^)]*\\b(token|code|typed|accessToken|key|k|t)\\b")
var leaks: [String] = []
for (file, text) in sources where file != "AppHealth.swift" && file != "HouseProof.swift" {
    for (i, line) in text.components(separatedBy: "\n").enumerated()
        where interp.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    {
        leaks.append("\(file):\(i + 1)")
    }
}

check("log: no log line in the house code interpolates a token, a code or a key", leaks.isEmpty, leaks.joined(separator: " "))
let rawPrints = sources.filter { $0.key != "AppHealth.swift" && $0.key != "HouseProof.swift" && $0.key != "HearthRules.swift" }
    .flatMap { f in
        f.value
            .components(separatedBy: "\n")
            .filter { $0.range(of: "\\b(print|NSLog)\\(", options: .regularExpression) != nil }
            .map { "\(f.key): \($0.trimmingCharacters(in: .whitespaces))" }
    }

check(
    "log: the only raw prints are the Debug HWPERF, HWPROOF, (order CGJ) HWPLAY, (order CGK) HWSWITCH and (order CGL) HWHOUSE and (order CJJ) HWFILTER and (order CPV) HWLIVE and (order DAZ) HWOFFLINE and (order DQC) HWSTOP and (order DQG) HWFIT and (order DQI) HWEND and (order GAO) HWASK and (order GAP) HWOUT and HWNET and (order GAS) HWHELD lines",
    rawPrints.allSatisfy {
        $0.contains("HWPERF") || $0.contains("HWPROOF") || $0.contains("HWPLAY") || $0.contains("HWSWITCH") || $0.contains("HWHOUSE") || $0
            .contains("HWFILTER") || $0.contains("HWLIVE") || $0.contains("\"HWOFFLINE \"") || $0.contains("\"HWSTOP ") || $0
            .contains("\"HWFIT ") || $0.contains("\"HWEND ") || $0.contains("\"HWASK sent status=") || $0.contains("\"HWOUT ")
            || $0.contains("\"HWNET ") || $0.contains("\"HWHELD ")
    },
    rawPrints.joined(separator: " | ")
)

// 8. The ways back to a sign-in are closed; the identity is ours.
let root0 = read("Shared/Coordinators/Root/RootView.swift")
check(
    "closed: the root shows the house gate, not the server and user screens",
    root0.contains("HearthGate()") && !root0.contains("UserSessionRootView()")
)
let settings = read("Shared/Views/SettingsView/SettingsView.swift")
check(
    "closed: Settings has no user, server, dashboard or Switch User rows (serverSection declared, never shown)",
    settings.components(separatedBy: "serverSection").count - 1 == 1
)
check("closed: Settings has no Logs row", !settings.contains("router.route(to: .log)"))
let plist = read("Swiftfin/Resources/Info.plist")
check(
    "identity: the one URL scheme is hearthwatch",
    plist.contains("<string>hearthwatch</string>") && !plist.contains("<string>swiftfin</string>") && !plist
        .contains("<string>jellyfin</string>")
)
check("identity: ITSAppUsesNonExemptEncryption is false", plist.contains("<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>"))
check(
    "identity: no usage line a person reads says Jellyfin, Swiftfin or server",
    !plist.components(separatedBy: "UsageDescription</key>").dropFirst().contains { chunk in
        let s = chunk.components(separatedBy: "</string>")[0]
        return s.contains("Jellyfin") || s.contains("Swiftfin") || s.contains("server") || s.contains("PRODUCT_NAME")
    }
)
let xc = read("XcodeConfig/Hearth.xcconfig")
check(
    "identity: bundle id and team from the house file, never tracked, its stand-ins tracked beside it (GKB)",
    xc.contains("PRODUCT_BUNDLE_IDENTIFIER = $(HW_BUNDLE_ID)") && !xc.contains("DEVELOPMENT_TEAM")
        && xc.contains("#include \"House.example.xcconfig\"" + "\n#include? \"House.xcconfig\"")
        && read(".gitignore").components(separatedBy: "\n").contains("XcodeConfig/House.xcconfig")
)
// Order GKB [via Engineer]: every value the app reads from the build is a key of Info.plist made from its setting, and the
// tracked example file is HearthConfig's stand-ins word for word.
let gkbExample = HearthConfig.parse(xcconfig: read("XcodeConfig/House.example.xcconfig"))
check(
    "house file: the example file holds every setting, and its values are HearthConfig's stand-ins (GKB)",
    HearthConfig.settings.allSatisfy { key, setting in gkbExample[setting] == HearthConfig.standIns[key] }
        && Set(gkbExample.keys) == Set(HearthConfig.settings.values),
    HearthConfig.settings.filter { gkbExample[$0.value] != HearthConfig.standIns[$0.key] }.map(\.value).sorted().joined(separator: " ")
)
check(
    "house file: Info.plist makes each HW key from its setting; the background task id from the bundle id (GKB)",
    HearthConfig.settings.allSatisfy { key, setting in plist.contains("<key>\(key)</key>\n\t<string>$(\(setting))</string>") }
        && plist.contains("<string>$(HW_BUNDLE_ID).offline.end</string>")
)
check(
    "house file: the UI tests read the adults and the bundle id from their own Info.plist, made from the same settings (GKB)",
    ["HWAdultNames": "HW_ADULT_NAMES", "HWAdults": "HW_ADULTS", "HWBundleID": "HW_BUNDLE_ID"].allSatisfy { key, setting in
        read("Hearth/UITests-Info.plist").contains("<key>\(key)</key>\n\t<string>$(\(setting))</string>")
    } && read("Swiftfin.xcodeproj/project.pbxproj").components(separatedBy: "INFOPLIST_FILE = \"Hearth/UITests-Info.plist\";").count == 3
)
check(
    "house file: the names the house sentences print are the house file's, in its order (GKB)",
    HearthConfig.adults.count == HearthConfig.adultNames.count && HearthConfig.adults.count >= 2
        && zip(HearthConfig.adults, HearthConfig.adultNames).allSatisfy { HearthSwitchRule.person($0) == $1 }
        && HearthFiltersRule.adults == Set(HearthConfig.adults)
)

// 9. Order CGI [via Ultra]: the cache rule (Hearth/App/HearthShelfRules.swift and the home's hook).
let cgiT0 = Date(timeIntervalSince1970: 1_000_000)
let cgiItem = KeptItem(id: "a", name: "A", year: 2019, poster: "a-p.jpg", json: nil)
let cgiRow = KeptRow(title: "Recently Added", landscape: false, items: [cgiItem])
let cgiFamPG = HearthShelfRule.modeKey(mode: "family", level: "PG") ?? "?"
let cgiFamG = HearthShelfRule.modeKey(mode: "family", level: "G") ?? "?"
let cgiUnf = HearthShelfRule.modeKey(mode: "unfiltered", level: "PG") ?? "?"
let cgiKept = KeptShelf(mode: cgiFamPG, savedAt: cgiT0, rows: [cgiRow])
check(
    "cache: the mode key is Unfiltered, or Family with its level; nothing when the house did not say",
    cgiUnf == "unfiltered" && cgiFamPG == "family-PG" && cgiFamG == "family-G"
        && HearthShelfRule.modeKey(mode: nil, level: "PG") == nil
)
check("cache: kept rows are drawn before any network answer", HearthShelfRule.source(kept: cgiKept, mode: cgiFamPG, liveRows: 0) == .kept)
check("cache: the answer's rows are drawn once they arrive", HearthShelfRule.source(kept: cgiKept, mode: cgiFamPG, liveRows: 3) == .live)
let cgiNewer = KeptShelf(
    mode: cgiFamPG,
    savedAt: cgiT0.addingTimeInterval(60),
    rows: [KeptRow(title: "Recently Added", landscape: false, items: [KeptItem(id: "b", name: "B")])]
)
check("cache: a kept row older than the answer is replaced", HearthShelfRule.replace(kept: cgiKept, with: cgiNewer) == cgiNewer)
check(
    "cache: rows kept while Unfiltered are never drawn in Family mode",
    HearthShelfRule.source(kept: KeptShelf(mode: cgiUnf, savedAt: cgiT0, rows: [cgiRow]), mode: cgiFamPG, liveRows: 0) == .nothing
)
check(
    "cache: rows kept in Family mode are never drawn in Unfiltered",
    HearthShelfRule.source(kept: cgiKept, mode: cgiUnf, liveRows: 0) == .nothing
)
check(
    "cache: rows kept at one Family level are never drawn at another",
    HearthShelfRule.source(kept: cgiKept, mode: cgiFamG, liveRows: 0) == .nothing
)
check("cache: with no mode known nothing kept is drawn", HearthShelfRule.source(kept: cgiKept, mode: nil, liveRows: 0) == .nothing)
check(
    "cache: an empty kept shelf draws nothing",
    HearthShelfRule.source(
        kept: KeptShelf(mode: cgiFamPG, savedAt: cgiT0, rows: [KeptRow(title: "x", landscape: false, items: [])]),
        mode: cgiFamPG,
        liveRows: 0
    ) == .nothing
)
check(
    "cache: rows are kept only under a mode the house said in this open",
    !HearthShelfRule.keepable(freshMode: nil, rows: [cgiRow]) && HearthShelfRule.keepable(freshMode: cgiFamPG, rows: [cgiRow])
)
let cgiHome = read("Shared/Views/ContentGroupView.swift")
check(
    "cache: the home draws the kept shelf in the wait and in the error, and keeps the rows it draws",
    cgiHome.components(separatedBy: "HearthKeptShelfGate(providerID: viewModel.provider.id)").count - 1 == 2
        && cgiHome.contains(".hearthKeepsShelf(viewModel)")
)
let cgiShelf = read("Hearth/App/HearthShelf.swift")
let cgiGate = read("Hearth/App/HearthGate.swift")
check(
    "cache: the kept rows draw from the root's first frame, only on a phone the house last opened to, and open nothing early",
    read("Shared/Coordinators/Root/RootView.swift").contains("HearthEarlyShelf {")
        && cgiShelf.contains("guard let device = reach.lastOpenDevice,")
        && cgiShelf.contains("guard !early else { return }")
)
check(
    "cache: the kept shelf is drawn only through the rule, and kept only under the mode said in this open",
    cgiShelf.contains("HearthShelfRule.source(kept: shelf, mode: reach.mode, liveRows: 0) == .kept")
        && cgiShelf.contains("guard let mode = reach.freshMode else { return }")
        && cgiShelf.contains("HearthShelfRule.keepable(freshMode: mode, rows: rows)")
)
check(
    "cache: a closed tab or a household sign-out forgets every kept row",
    cgiShelf.contains("HearthKept.forgetAll()") && cgiGate.contains("HearthReach.shared.forget()")
        && cgiGate.contains("reach.answered(answer, open: next == .open, device: m.device)")
)

// 10. The unreachable rule.
check(
    "reach: neither address answering is unreachable (nothing back, or only the tunnel's 5xx)",
    HearthReachRule.unreachable(lanStatus: 0, tunnelStatus: 0) && HearthReachRule.unreachable(lanStatus: nil, tunnelStatus: 0)
        && HearthReachRule.unreachable(lanStatus: nil, tunnelStatus: 502)
)
check(
    "reach: one address answering is not unreachable",
    !HearthReachRule.unreachable(lanStatus: 0, tunnelStatus: 200) && !HearthReachRule.unreachable(lanStatus: nil, tunnelStatus: 200)
        && !HearthReachRule.unreachable(lanStatus: nil, tunnelStatus: 401)
)
check(
    "reach: unreachable keeps a phone the house last opened to on its kept shelf",
    HearthReachRule.screen(lastOpen: true, unreachable: true, answer: nil) == .open
)
check(
    "reach: unreachable never opens a phone the house never opened to",
    HearthReachRule.screen(lastOpen: false, unreachable: true, answer: nil) == .notOpen
)
check(
    "reach: an answer decides afresh (a closed tab is the calm screen even with a kept shelf)",
    HearthReachRule.screen(lastOpen: true, unreachable: false, answer: SwitchAnswer(tab: false, tabSetting: "admin")) == .notOpen
        && HearthReachRule.screen(lastOpen: true, unreachable: false, answer: openAnswer) == .open
)
check(
    "reach: Play only while the house answers",
    !HearthReachRule.playAllowed(unreachable: true, hasIntent: true) && HearthReachRule.playAllowed(unreachable: false, hasIntent: true)
        && !HearthReachRule.playAllowed(unreachable: false, hasIntent: false)
)
let cgiPlay = read("Shared/Views/ItemView/Components/PlayButton.swift")
check(
    "reach: the film page's Play is disabled by the rule and greyed",
    // order DAZ: out of reach, Play stays on for a film on the device and is greyed on every other page (line 40)
    cgiPlay.contains("unreachable: hearthReach.unreachable && !hearthOffline.playable(provider.item.id)")
        && cgiPlay.contains(".hearthGreyed((hearthReach.unreachable && !hearthOffline.playable(provider.item.id))")
)
check(
    "reach: the line is over every page of the shelf, asked again every 10 s, and goes on an answer",
    cgiGate.contains("HearthUnreachableLine()") && cgiGate.contains("Task.sleep(for: .seconds(10))")
        && cgiShelf.contains("if reach.unreachable {") && cgiShelf.contains("unreachable = false")
)
let cgiUTC = TimeZone(identifier: "UTC") ?? .current
check(
    "reach: the time on the line is in the script's shape (7:42 PM)",
    HearthShelfRule.timeLabel(Date(timeIntervalSince1970: 0), timeZone: cgiUTC) == "12:00 AM"
        && HearthShelfRule.timeLabel(Date(timeIntervalSince1970: 19 * 3600 + 42 * 60), timeZone: cgiUTC) == "7:42 PM"
)

// 11. The words of the script's section 4, lines 2 and 4, letter for letter.
let cgiScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
check(
    "words: section 4 line 2 (a title with no rating), letter for letter",
    cgiScript.contains("\"\(HearthWords.noRating)\"")
)
check(
    "words: section 4 line 4 (the house unreachable), letter for letter",
    cgiScript.contains("\"\(HearthWords.unreachable(asOf: "7:42 PM"))\"")
)
check(
    "words: walk step 7 names the same line",
    cgiScript.contains("\"\(HearthWords.unreachable(asOf: "<time>"))\"")
)
let cgiAttr = read("Shared/Views/ItemView/Components/ItemView+AttributeHStack.swift")
check(
    "words: the no-rating line stands where the rating would be, only for a film with none",
    cgiAttr.contains("} else if item.type == .movie {") && cgiAttr.contains("HearthNoRating()")
        && cgiAttr.contains("HearthFixture.rating(item.officialRating)")
)
let cgiBanned = ["jellyfin", "swiftfin", "server", "token", "transcode", "policy"]
check(
    "words: neither line carries Jellyfin, Swiftfin, server, token, transcode or policy",
    !cgiBanned.contains { (HearthWords.noRating + HearthWords.unreachable(asOf: "7:42 PM")).lowercased().contains($0) }
)

// 12. The hidden list (Hearth/UITests/HearthHiddenTable.swift), each entry hidden by its file.
var cgiAllSwift: String?
func cgiUpstreamText() -> String {
    if let t = cgiAllSwift {
        return t
    }
    var parts: [String] = []
    for dir in ["Shared", "Swiftfin"] {
        let base = root + "/" + dir
        let files = FileManager.default.enumerator(atPath: base)?.compactMap { $0 as? String } ?? []
        for f in files where f.hasSuffix(".swift") {
            parts.append((try? String(contentsOfFile: base + "/" + f, encoding: .utf8)) ?? "")
        }
    }
    cgiAllSwift = parts.joined(separator: "\n")
    return cgiAllSwift ?? ""
}

for e in HearthHiddenTable.entries {
    if e.file == "none" {
        check("hidden: \(e.entry): none in 1.7.0 (no \(e.marker) anywhere)", !cgiUpstreamText().contains(e.marker))
    } else {
        check("hidden: \(e.entry): \(e.file)", read(e.file).contains(e.marker))
    }
}

check(
    "hidden: the table names every entry of the order's Build step 4",
    [
        "servers",
        "users",
        "admin dashboard",
        "editing",
        "deleting",
        "PIN",
        "password",
        "logs",
        "debug page",
        "experiments",
        "casting",
        "live TV",
        "downloads",
        "player-engine",
        "bitrate"
    ]
        .allSatisfy { w in HearthHiddenTable.entries.contains { $0.entry.contains(w) } }
)
check(
    "hidden: the film page hides edit, delete, refresh, subtitle files and record",
    cgiShelf.contains("[.refresh, .delete, .subtitles, .record]") && cgiShelf.contains("s.insert(.editMetadata)")
)
check("hidden: the Settings header is the house's gear, not the borrowed app's mark", !settings.contains(".jellyfinBlobBlue"))
check(
    "hidden: casting is gone (no Cast package, switch, menu or local network service; order HGH, ledger A0674)",
    !read("Swiftfin.xcodeproj/project.pbxproj").contains("google-cast-ios-sdk")
        && !read("Swiftfin/Resources/Info.plist").contains("NSBonjourServices")
        && !read("Shared/Services/SwiftfinDefaults.swift").lowercased().contains("cast")
        && !read("Shared/Objects/VideoPlayerActionButton.swift").contains("playbackDestination")
)
let cgiDebugOnly = cgiShelf.components(separatedBy: "#if DEBUG").dropFirst().first?.components(separatedBy: "#else").first ?? ""
check(
    "release: this order's launch arguments exist only inside #if DEBUG",
    cgiDebugOnly.contains("\"-hwUnreachable\"") && cgiDebugOnly.contains("\"-hwFixtureUnrated\"")
        && cgiDebugOnly.contains("\"-hwAtHome\"") // order CVW: the walk's play at home from the build Mac
        && cgiDebugOnly.contains("\"-hwSeedAtHome\"") // order DUM: the seed as on the house's Wi-Fi
        && cgiShelf.components(separatedBy: "\"-hw").count - 1 == 4
)

// 13. Play, resume and the away cap (order CGJ, W7) [via Ultra]: Hearth/App/HearthPlayRules.swift.
let sid = "4f6e2a10b7c94d1e8a3b5c6d7e8f9012"
check("home: the same id answering is at home", HearthHomeRule.isHome(answerID: sid, serverID: sid))
check(
    "home: the same id written with dashes or capitals is the same house",
    HearthHomeRule.isHome(answerID: "4F6E2A10-B7C9-4D1E-8A3B-5C6D7E8F9012", serverID: sid)
)
check("home: another id at the same address is away", !HearthHomeRule.isHome(answerID: "0123456789abcdef0123456789abcdef", serverID: sid))
check("home: no answer inside the limit is away", !HearthHomeRule.isHome(answerID: nil, serverID: sid))
check("home: no id from the token is away", !HearthHomeRule.isHome(answerID: sid, serverID: nil))
check("home: an empty id is away", !HearthHomeRule.isHome(answerID: "", serverID: ""))
check("home: the limit on the LAN's answer is 1 s", HearthHomeRule.limit == 1)
check(
    "home: the id is read from GET /System/Info/Public's Id",
    HearthHomeRule.answerID(Data("{\"ServerName\":\"x\",\"Id\":\"\(sid)\"}".utf8)) == sid && HearthHomeRule.answerID(nil) == nil
)
let playSrc = sources["HearthPlay.swift"] ?? ""
check(
    "home: asked on every open (the gate), every return to the foreground (the gate) and every network change",
    read("Hearth/App/HearthGate.swift").contains("await HearthHome.shared.check(why: why, opening: true)")
        && playSrc.contains("NWPathMonitor()") && playSrc.contains("check(why: \"network change\"")
)
check(
    "home: it sets which of the stored server's two addresses the session uses",
    playSrc.contains("session.server.activeServerConnection = c")
)

check(
    "cap: at home upstream's own ask, never under the film's own rate (DFT)",
    HearthCapRule.maxBitrate(home: true, upstream: 120_000_000, film: 32_670_581, serverCap: 7) == 120_000_000
        && HearthCapRule.maxBitrate(home: true, upstream: 20_000_000, film: 32_670_581, serverCap: nil) == 32_670_581
)
check(
    "cap: away the house's figure only as a ceiling: today's 120 Mbps binds no film, a figure under a film's rate would (DFT)",
    HearthCapRule.maxBitrate(home: false, upstream: 398_000_000, film: 32_917_610, serverCap: 120_000_000) == 398_000_000
        && HearthCapRule.maxBitrate(home: false, upstream: 20_000_000, film: 32_917_610, serverCap: 120_000_000) == 32_917_610
        && HearthCapRule.maxBitrate(home: false, upstream: 120_000_000, film: 32_917_610, serverCap: 2_500_000) == 2_500_000
)
check(
    "cap: away with no figure from the house, the film's own ask (DFT; was: nothing is asked)",
    HearthCapRule.maxBitrate(home: false, upstream: 60_000_000, film: 8_000_000, serverCap: nil) == 60_000_000
        && HearthCapRule.maxBitrate(home: false, upstream: 5_000_000, film: nil, serverCap: nil) == 5_000_000
)
let dftAsks: [(Int, Int?)] = [(398_000_000, 32_917_610), (20_000_000, 32_670_581), (8_000_000, 500_000), (60_000_000, nil)]
check(
    "cap: away and home ask the same for a film when no stall has happened, never under its own rate, and no height limit (DFT)",
    [Int?(120_000_000), nil].allSatisfy { cap in
        dftAsks.allSatisfy { up, film in
            let h = HearthCapRule.maxBitrate(home: true, upstream: up, film: film, serverCap: cap)
            let w = HearthCapRule.maxBitrate(home: false, upstream: up, film: film, serverCap: cap)
            return h == w && w >= (film ?? 0)
        }
    } && HearthCapRule.maxHeight(home: true, upstream: nil) == HearthCapRule.maxHeight(home: false, upstream: nil)
)
check(
    "cap: the number is read from GET /media/server's away_max_bitrate",
    HearthCapRule.serverCap(Data("{\"away_max_bitrate\": 4000000, \"server_id\": \"x\"}".utf8)) == 4_000_000
        && HearthCapRule.serverCap(Data("{\"away_max_bitrate\": 3000000}".utf8)) == 3_000_000
        && HearthCapRule.serverCap(Data("{}".utf8)) == nil
)
let capLiterals = (appFiles.map { sources[$0] ?? "" } + [
    read("Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift"),
]).joined()
check(
    "cap: never a number in the build (no 4 Mbps literal in the house's code or its hook)",
    !capLiterals.contains("4_000_000") && !capLiterals.contains("4000000") && !capLiterals.contains("4000_000")
)
check(
    "cap: away no height limit, as at home (DFT; was 720 lines at most)",
    HearthCapRule.maxHeight(home: false, upstream: nil) == nil && HearthCapRule.maxHeight(home: false, upstream: 1080) == 1080
        && !(sources["HearthPlayRules.swift"] ?? "").contains("awayMaxHeight")
)
check("cap: at home no height limit", HearthCapRule.maxHeight(home: true, upstream: nil) == nil)
let resolver = read("Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift")
check(
    "cap: hooked where the player reads its maximum bitrate, with the film's own rate (DFT)",
    resolver.contains("let maxBitrate = try await HearthCap.maxBitrate(film: initialMediaSource.bitrate) {")
        && resolver.contains("configuration.maxResolution = HearthCap.maxResolution(configuration.maxResolution)")
)

check("ladder: a stall of 8 s steps down", HearthLadder.stallSeconds == 8)
check(
    "ladder: the steps start from the film's own rate, each half the one before (DFT; was 4, then 2, then 1 Mbps from the cap)",
    (1 ... 5).map { HearthLadder.rate(playing: 32_000_000, rung: $0) } == [16_000_000, 8_000_000, 4_000_000, 2_000_000, 1_000_000]
        && HearthLadder.rate(playing: 6_000_000, rung: 1) == 3_000_000
)
check(
    "ladder: never below the smallest step, 1 Mbps, order CGJ's last rung (DFT)",
    HearthLadder.smallest == 1_000_000 && HearthLadder.rate(playing: 500_000, rung: 1) == 1_000_000
        && HearthLadder.rate(playing: 32_917_610, rung: 9) == 1_000_000
)
check(
    "ladder: the too-slow line after the smallest step; a film at or under it gets one step (DFT; was after the third rung)",
    HearthLadder.next(after: 0, playing: 4_000_000) == 1 && HearthLadder.next(after: 1, playing: 4_000_000) == 2
        && HearthLadder.next(after: 2, playing: 4_000_000) == nil
        && HearthLadder.next(after: 0, playing: 500_000) == 1 && HearthLadder.next(after: 1, playing: 500_000) == nil
        && HearthLadder.next(after: 5, playing: 32_917_610) == 6 && HearthLadder.next(after: 6, playing: 32_917_610) == nil
)
check(
    "ladder: each step is below the rate the film was playing at, its own under the ask or what the meter counted (DFT)",
    playSrc.contains("playing = film.flatMap { $0 > 0 ? min($0, rate) : nil }")
        && playSrc.contains("let rate = HearthLadder.rate(playing: playing, rung: rung)")
        && playSrc.contains("HearthCap.playing = counted > 0 ? counted : HearthLadder.smallest")
)
check(
    "ladder: the step down asks again from the same second (upstream's reload resumes at the player's second)",
    playSrc.contains("s.reload(item)") && read("Shared/Objects/MediaPlayerManager/MediaSession.swift")
        .contains("resolve(item.resumingIntent(at: seconds))")
)

check("away: the megabytes the player counted, to one place", HearthAwayRule.megabytes(bytes: 37_549_999) == 37.5)
check("away: the minutes watched, to one place", HearthAwayRule.minutes(seconds: 600) == 10.0 && HearthAwayRule.minutes(seconds: 93) == 1.6)
check("away: the average in megabits a second", HearthAwayRule.averageMbps(bytes: 37_500_000, seconds: 600) == 0.5)
let awayBody = HearthAwayRule.body(itemID: "abc", seconds: 600, bytes: 37_500_000)
    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
check(
    "away: one POST /media/away body with the film, the minutes and the megabytes",
    awayBody["item_id"] as? String == "abc" && awayBody["minutes"] as? Double == 10 && awayBody["megabytes"] as? Double == 37.5
)
check("away: an away open that never played posts nothing", HearthAwayRule.body(itemID: "abc", seconds: 0, bytes: 9) == nil)
check(
    "away: posted once per away play, never at home",
    playSrc.contains("guard !home, !posted") && playSrc.contains("appending(path: \"media/away\")")
)

let s4 = script.components(separatedBy: "5. **A slow signal away from home.**")
    .dropFirst()
    .first?
    .components(separatedBy: "7. **The pill")
    .first ?? ""
check("words: section 4 lines 5 and 6 found in the script", !s4.isEmpty)
for (name, words) in [
    ("line 5, a stall of eight seconds", HearthPlayWords.slow),
    ("line 5, the smallest picture still stalls", HearthPlayWords.tooSlow(at: HearthClock.text(seconds: 41 * 60 + 10))),
    ("line 6, from the first second, its first sentence only (DFL)", HearthPlayWords.ready),
    ("line 6, past thirty seconds", HearthPlayWords.stillReady),
] {
    check("words: section 4 \(name), letter for letter", s4.contains("\"\(words)\""), words)
}

check(
    "words: the place in the script's shape (41:10, 1:02:03)",
    HearthClock.text(seconds: 2470) == "41:10" && HearthClock.text(seconds: 3723) == "1:02:03"
)
check(
    "words: \"Resume from 20:14\" and Continue watching, as Job 2 writes them",
    script.contains("\"\(HearthPlayWords.resume(from: HearthClock.text(seconds: 20 * 60 + 14)))\"")
        && script.contains(HearthPlayWords.continueWatching)
        && read("Shared/Objects/Libraries/ResumeItemsLibrary.swift").contains("HearthPlayWords.continueWatching")
        && read("Shared/Views/ItemView/Components/PlayButton.swift").contains("HearthResume.label(")
)
check(
    "words: no line on opening Watch, and thirty seconds before the second getting-ready line (DFL)",
    HearthPlayWords.stillAfter == 30 && !read("Hearth/App/HearthGate.swift").contains("HearthAwayLine")
        && !read("Hearth/App/HearthPlay.swift").contains("awayLineUntil")
)

// order DFL: neither old sentence is in the app. The Release binary is read when the newest Hearth Watch archive
// is of the project's own build (after archive.sh); before that, every source compiled into the app is read.
let dflOld = ["a smaller picture, to save data", "Away from home a film takes"]
var dflSourceHits = 0
for dir in ["Hearth/App", "Shared", "Swiftfin"] {
    let base = (root as NSString).appendingPathComponent(dir)
    let files = (FileManager.default.enumerator(atPath: base)?.allObjects as? [String]) ?? []
    for f in files where f.hasSuffix(".swift") || f.hasSuffix(".strings") || f.hasSuffix(".xcstrings") {
        let text = (try? String(contentsOfFile: (base as NSString).appendingPathComponent(f), encoding: .utf8)) ?? ""
        dflSourceHits += dflOld.count(where: { text.contains($0) })
    }
}

let dflBuilds = Set(read("Swiftfin.xcodeproj/project.pbxproj")
    .components(separatedBy: "\n")
    .filter { $0.contains("CURRENT_PROJECT_VERSION = ") }
    .map { $0.components(separatedBy: "= ").last?.trimmingCharacters(in: CharacterSet(charactersIn: "; \t")) ?? "" })
let dflArchives = NSString(string: "~/work/archives").expandingTildeInPath
var dflBinary = "no archive of this build yet"
var dflBinaryHits = 0
if let newest = ((try? FileManager.default.contentsOfDirectory(atPath: dflArchives)) ?? [])
    .filter({ $0.hasPrefix("HearthWatch-") && $0.hasSuffix(".xcarchive") })
    .sorted()
    .last
{
    let apps = (dflArchives as NSString).appendingPathComponent(newest + "/Products/Applications")
    if let app = ((try? FileManager.default.contentsOfDirectory(atPath: apps)) ?? []).first(where: { $0.hasSuffix(".app") }),
       let plist = NSDictionary(contentsOfFile: (apps as NSString).appendingPathComponent(app + "/Info.plist")),
       let build = plist["CFBundleVersion"] as? String, let exe = plist["CFBundleExecutable"] as? String,
       dflBuilds.contains(build),
       let bin = FileManager.default.contents(atPath: (apps as NSString).appendingPathComponent(app + "/" + exe))
    {
        dflBinaryHits = dflOld.count(where: { bin.contains(Data($0.utf8)) })
        dflBinary = "\(newest) build \(build): \(dflBinaryHits) of 2"
    }
}

check(
    "release: the Release binary holds neither old sentence, the away line nor the away half of the getting-ready line (DFL)",
    dflSourceHits == 0 && dflBinaryHits == 0,
    "sources \(dflSourceHits) of 2; binary: \(dflBinary)"
)

check(
    "line: at home no getting-ready line",
    HearthPlayLine.line(home: true, sincePlay: 1, moved: false, slowUntil: nil, floorAt: nil) == nil
)
check(
    "line: away the first getting-ready line from the first second",
    HearthPlayLine.line(home: false, sincePlay: 0.5, moved: false, slowUntil: nil, floorAt: nil) == HearthPlayWords.ready
)
check(
    "line: away past thirty seconds the second",
    HearthPlayLine.line(home: false, sincePlay: 31, moved: false, slowUntil: nil, floorAt: nil) == HearthPlayWords.stillReady
)
check("line: gone when the picture moves", HearthPlayLine.line(home: false, sincePlay: 3, moved: true, slowUntil: nil, floorAt: nil) == nil)
check(
    "line: the slow-signal line after a step down",
    HearthPlayLine.line(home: false, sincePlay: 50, moved: true, slowUntil: 55, floorAt: nil) == HearthPlayWords.slow
)
check(
    "line: at the floor the place is saved",
    HearthPlayLine.line(home: false, sincePlay: 90, moved: true, slowUntil: nil, floorAt: 2470)
        == "The signal is too slow to play right now. Your place is saved at 41:10."
)
check(
    "player: the line sits on upstream's player, the meter on its default engine",
    read("Shared/Views/VideoPlayer/VideoPlayer.swift").contains("HearthPlayerLine(mediaSession: mediaSession)")
        && read("Shared/Objects/MediaPlayerManager/Players/MPVMediaPlayer.swift")
        .contains("HearthMeter.sample(rate: value.buffer.inputRate)")
)
check(
    "player: upstream's default engine is kept (MPV)",
    read("Shared/Services/SwiftfinDefaults.swift").contains("UserKey(\"videoPlayerType\", default: .mpv)")
)
check(
    "hidden: the player's own bitrate and resolution choosers (its menu) stay hidden",
    playSrc.contains("static let shown = false")
        && read("Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/PlaybackSettingsActionButton.swift")
        .components(separatedBy: "HearthPlayerChoosers.shown {")
        .count == 3
)
let playLines = playSrc.components(separatedBy: "\n")
let hwplay = playLines.indices.filter { playLines[$0].contains("HWPLAY") }
check(
    "release: every HWPLAY line of the player is inside #if DEBUG",
    !hwplay.isEmpty && hwplay.allSatisfy { i in
        let marks = playLines[..<i]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("#if") || $0 == "#else" || $0 == "#endif" }
        return marks.last == "#if DEBUG"
    }
)

// 14. The switch (order 2026-11-15-1914-CGK, W8) [via Ultra]: the pill, the picker, which moves ask for a PIN, the rhythm,
// no PIN kept or logged, and the not-armed sentence the app's own. Rules: Hearth/App/HearthSwitchRules.swift.
let switchScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
let swSrc = sources["HearthSwitch.swift"] ?? ""
let swRules = sources["HearthSwitchRules.swift"] ?? ""
check(
    "switch: the pill reads \"Family: up to PG\" at the house level",
    HearthSwitchRule.pill(mode: "family", level: "PG", until: nil) == "Family: up to PG"
)
check(
    "switch: the pill's level word changes with the level",
    HearthSwitchRule.pill(mode: "family", level: "G", until: nil) == "Family: little kids"
        && HearthSwitchRule.pill(mode: "family", level: "PG-13", until: nil) == "Family: up to PG-13"
        && HearthSwitchRule.pill(mode: "family", level: "R", until: nil) == "Family: up to R"
)
check(
    "switch: the pill reads \"Unfiltered until 05:00\" with a return time",
    HearthSwitchRule.pill(mode: "unfiltered", level: nil, until: 1_763_298_000) == "Unfiltered until 05:00"
)
check(
    "switch: the pill reads \"Unfiltered\" with no time only when the house gives none (before a house PIN)",
    HearthSwitchRule.pill(mode: "unfiltered", level: nil, until: nil) == "Unfiltered"
)
check(
    "switch: the pill's three states are the script's section 4 line 7, letter for letter (as order CJK left it)",
    switchScript.contains(
        "**The pill, in every state.** \"Family: up to PG\" (the level word changes with the level); \"Unfiltered until 05:00\"; \"Unfiltered\" with no time before a house PIN exists, and for good on a profile the house keeps Unfiltered ("
    ) && switchScript.contains("own since 2026-11-16), which has no return time.")
)
check(
    "switch: the picker lists five lines in the plan's order",
    HearthSwitchRule.ladder.map(\.word) == ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]
        && switchScript.contains("The picker lists five: Little kids, Up to PG, Up to PG-13, Up to R, Unfiltered")
)
check(
    "switch: the tick sits on the person's line",
    HearthSwitchRule.ticked(mode: "family", level: "PG") == "Up to PG"
        && HearthSwitchRule.ticked(mode: "unfiltered", level: nil) == "Unfiltered"
        && HearthSwitchRule.ticked(mode: "family", level: "G") == "Little kids"
)
check(
    "switch: Unfiltered and every level above the house level ask for the PIN",
    HearthSwitchRule.needsPIN(HearthSwitchRule.ladder[4]) && HearthSwitchRule.needsPIN(HearthSwitchRule.ladder[3])
        && HearthSwitchRule.needsPIN(HearthSwitchRule.ladder[2])
)
check(
    "switch: Family at the house level or lower never asks for it",
    !HearthSwitchRule.needsPIN(HearthSwitchRule.ladder[0]) && !HearthSwitchRule.needsPIN(HearthSwitchRule.ladder[1])
)
check(
    "switch: a move that asks for no PIN never sends one, even if handed one",
    HearthSwitchRule.body(HearthSwitchRule.ladder[1], pin: "1234") == ["mode": "family", "level": "PG"]
        && HearthSwitchRule.body(HearthSwitchRule.ladder[4], pin: "1234")["mode"] == "unfiltered"
        && HearthSwitchRule.body(HearthSwitchRule.ladder[4], pin: "1234")["level"] == nil
)
check(
    "switch: read every 30 s on screen",
    HearthSwitchRule.every == 30 && HearthSwitchRule.nextRead(now: Date(), mode: "family", until: nil) == 30
)
check(
    "switch: a return time due before the next read is read one second after it, then every 5 s for two minutes",
    abs(HearthSwitchRule.nextRead(now: Date(timeIntervalSince1970: 1000), mode: "unfiltered", until: 1010) - 11) < 0.01
        && HearthSwitchRule.nextRead(now: Date(timeIntervalSince1970: 1020), mode: "unfiltered", until: 1010) == 5
        && HearthSwitchRule.nextRead(now: Date(timeIntervalSince1970: 1200), mode: "unfiltered", until: 1010) == 30
        && HearthSwitchRule.nextRead(now: Date(timeIntervalSince1970: 1000), mode: "unfiltered", until: 1100) == 30
)
let gateSrc = sources["HearthGate.swift"] ?? ""
check(
    "switch: the gate hands every open's and return's answer to the switch, and reads it on the rhythm while on screen",
    gateSrc.contains("HearthSwitch.shared.took(data, why: why)")
        && gateSrc.contains("HearthSwitchRule.nextRead(now: Date(), mode: r?.mode, until: r?.until)")
        && gateSrc.contains(".task(id: model.screen == .open && scenePhase == .active)")
)
check(
    "switch: the not-armed sentence is the script's (section 4 line 3), with the app's own path",
    HearthSwitchWords.notArmed == "Set the house PIN first: the gear in Hearth Watch, then House."
        && switchScript.contains("Before a PIN exists: \"\(HearthSwitchWords.notArmed)\"")
)
check(
    "switch: a 409 reads the app's sentence, never the server's",
    HearthSwitchRule.answer(status: 409, server: "Set the house PIN first: the gear on Today, Household, Watch.")
        == .sentence(HearthSwitchWords.notArmed)
        && !(swSrc + swRules).contains("gear on Today")
)
let lockLine = "Too many wrong PINs. This phone can try again at 9:42 PM. Family mode stays on."
check(
    "switch: a wrong PIN and the lock-out read the server's words (the script's)",
    HearthSwitchRule.answer(status: 403, server: "Wrong PIN. 4 tries left.") == .wrong("Wrong PIN. 4 tries left.")
        && HearthSwitchRule.answer(status: 429, server: lockLine) == .locked(lockLine)
        && switchScript.contains("One wrong: \"Wrong PIN. 4 tries left.\"")
        && switchScript.contains("\"\(lockLine)\"")
)
check(
    "switch: no answer reads the script's unreachable line (section 4 line 4)",
    HearthSwitchRule.answer(status: 0, server: nil) == .sentence(HearthSwitchWords.unreachable)
        && switchScript.contains("A tap on the pill while unreachable: \"\(HearthSwitchWords.unreachable)\"")
)
check(
    "switch: a pinned person's tap answers the server's sentence and opens nothing",
    HearthSwitchRule.answer(status: 403, server: "Family mode stays on.") == .sentence("Family mode stays on.")
        && swSrc.contains("guard r.pinned else")
)
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let at = cal.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 20, minute: 42))!
    let until = HearthSwitchRule.lockedUntil(lockLine, now: at, calendar: cal)
    check("switch: the lock-out holds the pad until the time the server gives", until.timeIntervalSince(at) == 3600)
}

check(
    "switch: the line under the pad is section 4 line 8, the name the person's",
    HearthSwitchWords.reaches(HearthSwitchRule.person(
        HearthConfig.adults[0]
    )) == "This changes every screen signed in as \(HearthConfig.owner), the TV included."
        && switchScript
        .contains("\"This changes every screen signed in as \(HearthConfig.owner), the TV included.\" (the name is the person's)")
)
check(
    "switch: Family mode's search and link sentences are section 4 line 1's",
    switchScript.contains("\"\(HearthSwitchWords.nothingFor("alien"))\" and under it \"\(HearthSwitchWords.familySearch)\"")
        && switchScript.contains("\"\(HearthSwitchWords.familyLink)\" No title, no poster, no Play.")
)
let swLines = swSrc.components(separatedBy: "\n")
check(
    "switch: a PIN is in no log line",
    !swLines.contains { l in
        (l.contains("HearthLog.line") || l.contains("NSLog")) && (l.lowercased().contains("pin") || l.contains("digits"))
    }
)
check(
    "switch: no PIN is kept after the call (no stored PIN, the digits emptied when the call returns)",
    !swSrc.contains("var pin:") && !swSrc.contains("var pin =") && !swSrc.contains("let pin:") && !swSrc.contains("forKey: \"pin")
        && swSrc.contains("digits = \"\" // the PIN is not kept past the call")
)
let hwswitch = swLines.indices.filter { swLines[$0].contains("HWSWITCH") }
check(
    "release: every HWSWITCH line is inside #if DEBUG",
    !hwswitch.isEmpty && hwswitch.allSatisfy { i in
        swLines[..<i]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("#if") || $0 == "#else" || $0 == "#endif" }
            .last == "#if DEBUG"
    }
)
check(
    "switch: upstream's empty search and its failed item page say Family mode's sentences; the pill is on the home (DQG: through HearthStopSearch)",
    (read("Shared/Views/SearchView.swift").contains("HearthSearchNothing(query: searchQuery)")
        || read("Shared/Views/SearchView.swift").contains("query: searchQuery,") && read("Shared/Views/SearchView.swift")
        .contains("HearthStopSearch(")
        && body(of: "struct HearthStopSearch", in: read("Hearth/App/HearthStopShelf.swift")).contains("HearthSearchNothing(query: query)"))
        && read("Shared/Views/ItemView/ItemView.swift").contains("HearthHiddenPage(itemID: provider.item.id) {")
        && read("Shared/Views/ContentGroupView.swift").contains(".hearthSwitchOnHome(viewModel)")
)
check(
    "switch: the hidden page asks the bar for an empty title (no 'Unknown'), on the same rule as its sentence; other pages keep upstream's (order CKB)",
    read("Shared/Views/ItemView/ItemView.swift").contains(".navigationTitle(HearthHiddenBar.title(")
        && read("Shared/Views/ItemView/ItemView.swift").contains("pageFailed: viewModel.state == .error || hearthCloses,")
        && read("Shared/Views/ItemView/ItemView.swift").contains("kept: HearthKept.showsKeptPage(provider.item)")
        && !read("Shared/Views/ItemView/ItemView.swift").contains(".navigationTitle(provider.item.displayTitle)")
        && swSrc.contains("pageFailed && !kept && (HearthSwitch.shared.reading?.family ?? true) ? \"\" : upstream")
        && swSrc.contains("if sw.reading?.family ?? true {")
)
check(
    "switch: after a switch the mode key moves before the home asks again (no kept rows of the other mode)",
    (swSrc.range(of: "HearthReach.shared.answered")?.lowerBound ?? swSrc.endIndex)
        < (swSrc.range(of: "generation += 1")?.lowerBound ?? swSrc.startIndex)
        && swSrc.contains("viewModel.refresh()")
)
check(
    "switch: the picker and the pad report through AppHealth",
    swSrc.contains(".screenTiming(\"picker\")") && swSrc.contains(".screenTiming(\"pin-pad\")")
        && swSrc.contains("AppHealth.begin(\"switch\")") && swSrc.contains("AppHealth.finish(\"switch\")")
)
let swQuoted = (swRules + "\n" + body(of: "static func lockedLine", in: swSrc))
    .components(separatedBy: "\n")
    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "words: no string of the switch says Jellyfin, Swiftfin, server, token, transcode or policy",
    !["jellyfin", "swiftfin", "server", "token", "transcode", "policy"].contains { swQuoted.contains($0) }
)

// MARK: - 15. House, the house's page in Settings (order 2026-11-15-1914-CGL, W9) [via Engineer]

let houseSrc = sources["HearthHouse.swift"] ?? ""
let houseRules = sources["HearthHouseRules.swift"] ?? ""
let houseScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
check(
    "house: an admin-marked phone has four rows in the script's order (step 29)",
    HearthHouseRule.rows(admin: true) == [.pin, .level, .unrated, .away]
        && houseScript.contains("the rows House PIN, Family level, films with no rating, Away from home this month")
)
check(
    "house: a phone without the admin mark has the Family level and one line, and no row of it opens anything (step 36)",
    HearthHouseRule.rows(admin: false) == [.level, .plainLine]
        && [HearthHouseRow.pin, .level, .unrated, .away, .plainLine].allSatisfy { !HearthHouseRule.opens($0, admin: false, unrated: 3) }
)
check(
    "house: on the admin-marked phone House PIN and Family level open, the no-rating row only with films to list",
    HearthHouseRule.opens(.pin, admin: true, unrated: 0) && HearthHouseRule.opens(.level, admin: true, unrated: 0)
        && HearthHouseRule.opens(.unrated, admin: true, unrated: 3) && !HearthHouseRule.opens(.unrated, admin: true, unrated: 0)
        && !HearthHouseRule.opens(.away, admin: true, unrated: 3)
)
check(
    "house: the PIN pad and the picker are reached only through a row that opens (no pad on a plain phone)",
    houseSrc.contains("if HearthHouseRule.opens(r, admin: house.admin, unrated: house.unrated)")
        && houseSrc.components(separatedBy: "pinOpen = true").count == 2
        && houseSrc.components(separatedBy: "levelOpen = true").count == 2
)
check(
    "house: the admin mark is read from the house's answer only (away_month_gb, given to the admin-marked phone)",
    HearthHouseRule.admin(["away_month_gb": 0.1]) && !HearthHouseRule.admin(["mode": "family", "pin_set": true])
)
check(
    "house: the plain phone's line, after and before a PIN exists",
    HearthHouseRule.plainLine(pinSet: true) == "The house PIN is set on \(HearthConfig.owner)'s phone."
        && HearthHouseRule.plainLine(pinSet: false) == "The house PIN is set from \(HearthConfig.owner)'s phone."
        && houseScript.contains("\"\(HearthHouseWords.plainSet)\"")
)
check(
    "house: the PIN row reads \"not set\" and then \"House PIN: set\" (steps 29 and 32)",
    HearthHouseWords.pinLabel(false) == "House PIN: not set" && HearthHouseWords.pinLabel(true) == "House PIN: set"
        && houseScript.contains("the row reads \"House PIN: set\"")
)
do {
    var f = HearthPinFlow(pinSet: false)
    var outs: [HearthPinFlow.Outcome] = []
    for c in "1234" {
        outs.append(f.press(c))
    }
    let afterFirst = f.phase
    var mid: [HearthPinFlow.Outcome] = []
    for c in "1235" {
        mid.append(f.press(c))
    }
    check(
        "house: two entries that differ change nothing and go back to the first entry (step 30)",
        outs.allSatisfy { $0 == .none } && afterFirst == .again && mid.last == .mismatch && f.phase == .first && f.isEmpty
            && HearthHouseWords.mismatch == "Those two didn't match. Nothing changed."
            && houseScript.contains("\"\(HearthHouseWords.mismatch)\"")
    )
    var g = HearthPinFlow(pinSet: false)
    for c in "4821" {
        _ = g.press(c)
    }
    var shown: [Bool] = [g.showsArming]
    for c in "482" {
        _ = g.press(c)
        shown.append(g.showsArming)
    }
    let last = g.press("1")
    check(
        "house: the arming sentence is drawn for the whole second entry, so before its last digit can be typed (step 31)",
        shown == [true, true, true, true] && last == .submit(old: nil, new: "4821") && !g.showsArming && g.isEmpty
    )
    var h = HearthPinFlow(pinSet: true)
    let before = h.showsArming
    var ho: [HearthPinFlow.Outcome] = []
    for c in "111122222222" {
        ho.append(h.press(c))
    }
    check(
        "house: changing a PIN that exists asks for the one there is first, and sends it with the new one",
        h.phase == .old && !before && ho.last == .submit(old: "1111", new: "2222")
            && HearthHouseRule.body(old: "1111", new: "2222") == ["old": "1111", "new": "2222"]
            && HearthHouseRule.body(old: nil, new: "2222") == ["new": "2222"]
    )
    var k = HearthPinFlow(pinSet: false)
    for c in "12345" {
        _ = k.press(c)
    }
    _ = k.press("x")
    k.clear()
    check("house: the pad takes digits only, and Cancel keeps nothing", k.isEmpty && k.phase == .first && !k.showsArming)
}

check(
    "house: the arming sentence letter for letter (section 4 line 9 and section 2b), with Cancel beside it",
    HearthHouseWords.arming == "From now on Family mode is on for \(HearthConfig.adultNames[0]) and \(HearthConfig.adultNames[1]), and Unfiltered asks for this PIN."
        && houseScript.contains("On the House PIN screen before the last digit: \"\(HearthHouseWords.arming)\"")
        && houseSrc.contains("Text(HearthHouseWords.arming)") && houseSrc.contains("\"hw.house.cancel\"")
)
check(
    "house: the no-rating row's words for 0, 1 and 3 films (section 4 line 2)",
    HearthHouseWords.unrated(0) == "Every film has a rating."
        && HearthHouseWords.unrated(1) == "1 film has no rating and is hidden in Family mode"
        && HearthHouseWords.unrated(3) == "3 films have no rating and are hidden in Family mode"
        && houseScript
        .contains("\"\(HearthHouseWords.unrated(3))\", and a tap lists them by title. With none: \"\(HearthHouseWords.unrated(0))\"")
)
check(
    "house: the GB figure's rounding (a tenth; a whole figure without .0; ten and up whole)",
    HearthHouseWords.gb(0) == "0 GB" && HearthHouseWords.gb(0.1) == "0.1 GB" && HearthHouseWords.gb(0.14) == "0.1 GB"
        && HearthHouseWords.gb(0.16) == "0.2 GB" && HearthHouseWords.gb(2.0) == "2 GB" && HearthHouseWords.gb(9.96) == "10 GB"
        && HearthHouseWords.gb(12.4) == "12 GB" && HearthHouseWords.gb(-1) == "0 GB"
)
check(
    "house: POST /media/pin's answers (done, the house's words, no answer the script's unreachable line)",
    HearthHouseRule.answer(status: 200, server: nil) == .done
        && HearthHouseRule.answer(status: 403, server: "Wrong PIN. 4 tries left.") == .sentence("Wrong PIN. 4 tries left.")
        && HearthHouseRule.answer(status: 0, server: nil) == .sentence(HearthSwitchWords.unreachable)
)
let houseLines = (houseSrc + "\n" + houseRules).components(separatedBy: "\n")
check(
    "house: a PIN is in no log line",
    !houseLines.contains { l in
        (l.contains("HearthLog.line") || l.contains("NSLog") || l.contains("print("))
            && ["digits", "typed", "new", "old", "flow", "entry", "body"].contains { l.contains("\\(\($0)") }
    } && !houseLines.contains { $0.contains("HearthLog.line") && $0.lowercased().contains("pin") }
)
check(
    "house: no PIN is kept (no stored value; the flow cleared when the call returns and on Cancel)",
    !houseSrc.contains("UserDefaults") && !houseSrc.contains("HearthKeychain")
        && houseSrc.contains("flow.clear() // the PIN is not kept past the call")
        && houseSrc.contains("private func cancel() {\n        flow.clear()")
)
let houseAll = houseSrc.components(separatedBy: "\n")
let gateAll = (sources["HearthGate.swift"] ?? "").components(separatedBy: "\n")
func insideDebug(_ lines: [String], _ needle: String) -> Bool {
    let idx = lines.indices.filter { lines[$0].contains(needle) }
    return !idx.isEmpty && idx.allSatisfy { i in
        lines[..<i]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("#if") || $0 == "#else" || $0 == "#endif" }
            .last == "#if DEBUG"
    }
}

check(
    "release: HWHOUSE, the no-rating fixture and the open-here argument are inside #if DEBUG",
    insideDebug(houseAll, "HWHOUSE") && insideDebug(houseAll, "-hwFixtureNoRating") && insideDebug(houseAll, "Sample unrated film")
        && insideDebug(gateAll, "-hwOpenHere")
)
check(
    "house: the page, the pad and the list report through AppHealth",
    houseSrc.contains(".screenTiming(\"house\")") && houseSrc.contains(".screenTiming(\"house-pin\")")
        && houseSrc.contains(".screenTiming(\"house-unrated\")") && houseSrc.contains("AppHealth.begin(\"house-pin\")")
        && houseSrc.contains("AppHealth.finish(\"house-pin\")") && houseSrc.contains("AppHealth.failed(\"house-pin\"")
)
check(
    "house: upstream's Settings gains one section, House, by one added line",
    settings.components(separatedBy: "HearthHouseSection()").count == 2
)
let houseQuoted = (houseRules + "\n" + houseSrc)
    .components(separatedBy: "\n")
    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("forHTTPHeaderField") }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "words: no string of House says Jellyfin, Swiftfin, server, token, transcode or policy",
    !["jellyfin", "swiftfin", "server", "token", "transcode", "policy"].contains { houseQuoted.contains($0) }
)

// MARK: - 16. The gear at the top right of the shelf (order 2026-11-16-1728-CIT) [via Engineer]

let barButton = read("Swiftfin/Components/SettingsBarButton.swift")
let gearView = read("Hearth/App/HearthGear.swift")
check(
    "gear: the shelf's Settings control draws the house gear and not the person's picture (script section 6, a gear where the borrowed app draws a picture)",
    !barButton.contains("UserProfileImage") && barButton.contains("HearthGear()")
        && barButton.contains(".accessibilityLabel(L10n.settings)")
        && gearView.contains("Image(systemName: \"gearshape\")") && !gearView.contains("UserProfileImage")
)

// MARK: - 17. Words at play: the mute and the blank caption (order 2026-11-16-1943-CJJ, F11) [via Engineer]

let fw = { (s: Double, e: Double) in FilterWindow(start: s, end: e) }
let someWins = [fw(4.861, 6.161), fw(49.179, 50.949), fw(95.155, 95.835)]
check(
    "filter: the window in force at a position (start inside, end outside, between windows none)",
    HearthFilterRule.window(at: 50.0, in: someWins) == fw(49.179, 50.949)
        && HearthFilterRule.window(at: 49.179, in: someWins) == fw(49.179, 50.949)
        && HearthFilterRule.window(at: 50.949, in: someWins) == nil
        && HearthFilterRule.window(at: 20.0, in: someWins) == nil
        && HearthFilterRule.window(at: 0, in: []) == nil
)
var dragMute = HearthFilterRule.Mute()
let beforeDrag = HearthFilterRule.step(&dragMute, pos: 30.0, windows: someWins, playerMuted: false)
let intoDrag = HearthFilterRule.step(&dragMute, pos: 49.6, windows: someWins, playerMuted: false)
let outDrag = HearthFilterRule.step(&dragMute, pos: 70.0, windows: someWins, playerMuted: true)
check(
    "filter: a drag of the bar into a window mutes at once, and a drag out of it unmutes at once (by the position, no timer)",
    beforeDrag.isEmpty && intoDrag == [.on(fw(49.179, 50.949))] && outDrag == [.off(fw(49.179, 50.949))] && !dragMute.ours
)
var ownMute = HearthFilterRule.Mute()
let ownIn = HearthFilterRule.step(&ownMute, pos: 5.0, windows: someWins, playerMuted: true)
let ownOut = HearthFilterRule.step(&ownMute, pos: 7.0, windows: someWins, playerMuted: true)
var heldMute = HearthFilterRule.Mute()
_ = HearthFilterRule.step(&heldMute, pos: 5.0, windows: someWins, playerMuted: false)
let viewerUnmuted = HearthFilterRule.step(&heldMute, pos: 5.5, windows: someWins, playerMuted: false)
check(
    "filter: the viewer's own mute is kept (not claimed in a window, not lifted after it); inside the filter's window an unmute is muted again",
    ownIn.isEmpty && ownOut.isEmpty && !ownMute.ours && viewerUnmuted == [.hold]
        && HearthFilterRule.muted(after: [.on(fw(1, 2)), .off(fw(1, 2))], was: false) == false
)
check(
    "filter: on a converted stream each window is widened by pad_converted_ms each side; a direct stream is as answered",
    HearthFilterRule.widened([fw(10, 11)], padMs: 250, converted: true) == [fw(9.75, 11.25)]
        && HearthFilterRule.widened([fw(0.1, 1)], padMs: 250, converted: true) == [fw(0, 1.25)]
        && HearthFilterRule.widened([fw(10, 11)], padMs: 250, converted: false) == [fw(10, 11)]
)
let (blank1, blankN1) = HearthFilterRule.blank("A sleepy Porcupine wandered; porcupines did not.", entries: ["porcupine"])
let (blank2, blankN2) = HearthFilterRule.blank("the hall closet and the hall", entries: ["hall closet"])
check(
    "filter: a blank is the same length as its word, whole words only, case ignored; a spaced entry whole",
    blank1 == "A sleepy " + String(repeating: " ", count: 9) + " wandered; porcupines did not." && blankN1 == 1 && blank1.count == 48
        && blank2 == "the " + String(repeating: " ", count: 11) + " and the hall" && blankN2 == 1
        && HearthFilterRule.blank("nothing here", entries: []).1 == 0
)
func ans(_ state: String, on: Bool, muting: Bool = true, hold: Bool = false) -> FilterAnswer {
    FilterAnswer(
        state: state, on: on, muting: muting, hold: hold, mutes: someWins, cues: someWins, blank: ["porcupine"],
        padConvertedMs: 250, rev: "r", againS: 30
    )
}

check(
    "filter: the hold rule: a pinned profile waits on hold, on not_ready and on no answer; an adult plays whole on no answer",
    HearthFilterRule.pageLine(ans("not_ready", on: true, hold: true), status: 200, pinned: true) == .hold
        && HearthFilterRule.pageLine(ans("not_ready", on: true), status: 200, pinned: true) == .hold
        && HearthFilterRule.pageLine(nil, status: 0, pinned: true) == .hold
        && HearthFilterRule.pageLine(nil, status: 503, pinned: false) == .none
        && HearthFilterRule.pageLine(ans("not_ready", on: true), status: 200, pinned: false) == .notCleaned
        && HearthFilterRule.pageLine(ans("ready", on: true), status: 200, pinned: true) == .none
        && !HearthFilterRule.playAllowed(.hold) && HearthFilterRule.playAllowed(.notCleaned)
        && HearthFilterRule.text(.hold) == "This film isn't ready yet. Try again in a little while, or ask Mom or Dad."
        && HearthFilterRule.text(.notCleaned) == "This film hasn't been cleaned yet. It plays whole for now."
)
check(
    "filter: nothing drawn or muted when state is off, or the switch's filter is false",
    HearthFilterRule.pageLine(ans("off", on: true), status: 200, pinned: true) == .none
        && HearthFilterRule.pageLine(ans("not_ready", on: true), status: 200, pinned: true, filterOn: false) == .none
        && HearthFilterRule.mutes(ans("off", on: true), converted: true).isEmpty
        && HearthFilterRule.cues(ans("off", on: true)).isEmpty && HearthFilterRule.blankEntries(ans("off", on: true)).isEmpty
        && HearthFilterRule.mutes(ans("ready", on: true, muting: false), converted: false).isEmpty
        && HearthFilterRule.mutes(ans("ready", on: true), converted: false) == someWins
)
let filterSrc = read("Hearth/App/HearthFilter.swift")
let hiddenTable = read("Hearth/UITests/HearthHiddenTable.swift")
check(
    "filter: the observer refuses the other engine (one log line), and no screen can change the engine",
    HearthFilterRule.observerStarts(engine: "mpv") && !HearthFilterRule.observerStarts(engine: "native")
        && filterSrc.contains("HearthFilterRule.observerStarts(engine: session.player is MPVMediaPlayer ? \"mpv\" : \"other\")")
        && filterSrc.contains("HearthLog.line(\"filter: not started, the player is not the default engine\")")
        && hiddenTable.contains("the player-engine chooser")
)
check(
    "filter: the answer is read from its keys; unchanged changes nothing; ask again past 30 s; the reader past 50 ms; posts of 40 at most",
    FilterAnswer.parse([
        "state": "ready",
        "on": true,
        "muting": true,
        "hold": false,
        "mutes": [[1.5, 2.25]],
        "cues": [[1.0, 3.0]],
        "blank": ["x"],
        "pad_converted_ms": 250,
        "rev": "ab",
        "again_s": 30
    ])?.mutes == [fw(1.5, 2.25)]
        && FilterAnswer.parse(["item": "i", "rev": "ab", "unchanged": true]) == nil
        && FilterAnswer.isUnchanged(["unchanged": true])
        && HearthFilterRule.askAgain(age: nil) && HearthFilterRule.askAgain(age: 31) && !HearthFilterRule.askAgain(age: 10)
        && HearthFilterRule.addReader(gapMs: 51) && !HearthFilterRule.addReader(gapMs: 50)
        && HearthFilterRule.batches(81) == [0 ..< 40, 40 ..< 80, 80 ..< 81]
        && HearthFilterRule.medianGapMs([0, 0.1, 0.2, 0.35]) == 100
)
check(
    "filter: while muting a picture caption gives way to the text caption of its language; AirPlay is not offered while on",
    HearthFilterRule.preferText(muting: true, selectedIsText: false, selectedLanguage: "eng", texts: [(2, "eng")]) == 2
        && HearthFilterRule.preferText(muting: false, selectedIsText: false, selectedLanguage: "eng", texts: [(2, "eng")]) == nil
        && HearthFilterRule.preferText(muting: true, selectedIsText: true, selectedLanguage: "eng", texts: [(2, "eng")]) == nil
        && !HearthFilterRule.airPlayOffered(on: true) && HearthFilterRule.airPlayOffered(on: false)
)
let itemFile = read("Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItem.swift")
let captionFile = read("Shared/Objects/MediaPlayerManager/Players/TextSubtitlePresentation.swift")
let barFile = read("Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/VideoPlayer+ActionButtons.swift")
let playFile = read("Shared/Views/ItemView/Components/PlayButton.swift")
let actionBarFile = read("Shared/Views/ItemView/Components/ItemView+ActionBar.swift")
check(
    "filter: upstream holds one line each: the observer after the segment observer, the caption where it is stored, the line under Play; the bar offers no other screen (order HGH)",
    itemFile.contains("segmentObservation = segments.observe(mediaSession)\n            HearthFilterObserver.start(self, mediaSession)")
        && captionFile.contains("self?.snapshot = HearthFilterCaption.blanked(snapshot)")
        && !barFile.contains("playbackDestination")
        && playFile.contains("hearthFilter.playAllowed(provider.item.id)")
        && actionBarFile.components(separatedBy: "HearthFilterPageLine(itemID: provider.item.id)").count == 2
)
let filterAll = filterSrc.components(separatedBy: "\n")
let hwLines = filterAll.filter { $0.contains("HWFILTER") }
check(
    "release: every HWFILTER line and both launch arguments are inside #if DEBUG; no HWFILTER line carries an entry of blank",
    insideDebug(filterAll, "HWFILTER") && insideDebug(filterAll, "-hwFilterHold") && insideDebug(filterAll, "-hwFilterCaptions")
        && !hwLines.contains { $0.contains("blank)") || $0.contains("entries") || $0.contains(".text") || $0.contains("label") }
        && !filterSrc.contains("UserDefaults") && !filterSrc.contains("write(to")
)
let filterQuoted = (read("Hearth/App/HearthFilterRules.swift") + "\n" + filterSrc)
    .components(separatedBy: "\n")
    .filter {
        !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("forHTTPHeaderField") && !$0.contains("NSLog") && !$0
            .contains("media/filter") && !$0.contains("HearthLog")
    }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "words: no string a person can see in the filter says Jellyfin, Swiftfin, server, token, transcode, policy, track, span, tagger or whisper",
    !["jellyfin", "swiftfin", "server", "token", "transcode", "policy", "track", "span", "tagger", "whisper"]
        .contains { filterQuoted.contains($0) }
)
check(
    "words: the two lines are section 4 lines 18 and 20 of the script, letter for letter",
    script.contains(HearthFilterWords.notCleaned) && script.contains(HearthFilterWords.hold)
)

// MARK: - 18. Filters, the page at the gear, then House, then Filters (order 2026-11-16-1943-CJO, F12) [via Engineer]

func filtersAnswer(order: [String], positions: [String], pinSet: Bool, set: Bool, forList: [String], user: String = "walk") -> Data {
    let names = [
        "language": "Language",
        "violence": "Violence",
        "gore": "Gore",
        "sexual": "Sexual content",
        "nudity": "Nudity",
        "drugs": "Drugs"
    ]
    var lines: [String: String] = ["top": "T", "clean_to": "Clean to", "clean_to_line": "C", "reset": "R", "foot": "F"]
    if set {
        lines["set"] = "Your rows while Family mode is on. Unfiltered keeps its own."
    }
    let presetPairs: [(String, String)] = [
        ("Little kids", "Strict"),
        ("Up to PG", "Most"),
        ("Up to PG-13", "Some"),
        ("Up to R", "Off"),
        ("Unfiltered", "Off")
    ]
    let presets: [[String: Any]] = presetPairs.map { lv, p in
        ["level": lv, "line": "Every row \(p)", "rows": Dictionary(uniqueKeysWithValues: order.map { ($0, p) })]
    }
    let rows: [[String: Any]] = zip(order, positions).map { ["key": $0, "name": names[$0] ?? $0, "position": $1, "moved": false] }
    let o: [String: Any] = [
        "user": user, "in_force": "family", "rows": rows,
        "categories": order.map { ["key": $0, "name": names[$0] ?? $0, "line": "line of \($0)"] },
        "positions": ["Off", "Some", "Most", "Strict"].map { ["name": $0, "line": "l"] },
        "presets": presets, "lines": lines, "pin_set": pinSet, "for": forList, "pinned": false, "filter": true,
    ]
    return try! JSONSerialization.data(withJSONObject: o)
}

let sixKeys = ["language", "violence", "gore", "sexual", "nudity", "drugs"]
let allOff = Array(repeating: "Off", count: 6)
let someFirst = ["Some", "Off", "Off", "Off", "Off", "Off"]
let fa = HearthFiltersAnswer.parse(filtersAnswer(order: sixKeys, positions: allOff, pinSet: true, set: true, forList: ["walkpinned"]))!
let faRev = HearthFiltersAnswer.parse(filtersAnswer(order: sixKeys.reversed(), positions: allOff, pinSet: true, set: true, forList: []))!
check(
    "filters: the six rows are drawn in the order of the house's answer, with the names and lines it sends",
    HearthFiltersRule.pageRows(fa).map(\.key) == sixKeys && HearthFiltersRule.pageRows(faRev).map(\.key) == sixKeys.reversed()
        && HearthFiltersRule.pageRows(fa).map(\.name) == ["Language", "Violence", "Gore", "Sexual content", "Nudity", "Drugs"]
        && HearthFiltersRule.pageRows(fa).first?.line == "line of language"
        && read("Hearth/App/Filter/HearthFiltersPage.swift").contains("HearthSixRows(rows: HearthFiltersRule.pageRows(a))")
)
let faSome = HearthFiltersAnswer.parse(filtersAnswer(order: sixKeys, positions: someFirst, pinSet: true, set: true, forList: []))!
let faMost = HearthFiltersAnswer.parse(filtersAnswer(
    order: sixKeys,
    positions: Array(repeating: "Most", count: 6),
    pinSet: true,
    set: true,
    forList: []
))!
let faFree = HearthFiltersAnswer.parse(filtersAnswer(order: sixKeys, positions: someFirst, pinSet: false, set: false, forList: []))!
check(
    "filters: taking more out asks for nothing (a row, Clean to, Reset of rows already Off)",
    !HearthFiltersRule.asks(.move(key: "language", position: "Some"), fa, other: false)
        && !HearthFiltersRule.asks(.cleanTo(level: "Up to PG"), fa, other: false)
        && !HearthFiltersRule.asks(.cleanTo(level: "Little kids"), faSome, other: false)
        && !HearthFiltersRule.asks(.reset, fa, other: false)
)
check(
    "filters: taking less out asks for the PIN once one exists (a row back to Off, Reset from Most, Clean to lower)",
    HearthFiltersRule.asks(.move(key: "language", position: "Off"), faSome, other: false)
        && HearthFiltersRule.asks(.reset, faMost, other: false)
        && HearthFiltersRule.asks(.cleanTo(level: "Up to PG-13"), faMost, other: false)
)
check(
    "filters: before a PIN exists nothing asks; a boy's rows ask both ways once one exists",
    !HearthFiltersRule.asks(.move(key: "language", position: "Off"), faFree, other: false)
        && !HearthFiltersRule.asks(.reset, faFree, other: true)
        && HearthFiltersRule.asks(.move(key: "gore", position: "Strict"), faMost, other: true)
)
let faNoPin = HearthFiltersAnswer.parse(filtersAnswer(order: sixKeys, positions: allOff, pinSet: false, set: true, forList: []))!
check(
    "filters: the mode line shows only once a PIN exists, and never over a boy's rows",
    HearthFiltersRule.modeLine(fa, other: false) == "Your rows while Family mode is on. Unfiltered keeps its own."
        && HearthFiltersRule.modeLine(faNoPin, other: false) == nil && HearthFiltersRule.modeLine(fa, other: true) == nil
)
let faFor = HearthFiltersAnswer.parse(filtersAnswer(
    order: sixKeys,
    positions: allOff,
    pinSet: true,
    set: true,
    forList: ["boy1"] + HearthConfig.adults + ["walk", "boy2"]
))!
check(
    "filters: For lists Me and the pinned profiles by first name, never an adult or the person; the stand-in reads Walk",
    HearthFiltersRule.people(faFor).map(\.name) == ["Me", "Boy1", "Boy2"] && HearthFiltersRule.people(faFor).first?.key == nil
        && HearthFiltersRule.people(fa).map(\.name) == ["Me", "Walk"]
        && HearthFiltersRule.named("<name>'s rows are set behind the house PIN.", "Walk") == "Walk's rows are set behind the house PIN."
)
let pinnedRows: [[String: Any]] = sixKeys.map { ["key": $0, "position": "Most"] }
let pinnedData = try! JSONSerialization
    .data(withJSONObject: ["user": "boy1", "in_force": "family", "filter": true, "rows": pinnedRows] as [String: Any])
let filterPageSrc = read("Hearth/App/Filter/HearthFiltersPage.swift")
// a boy's rows opened from an adult's phone: the house marks them pinned (the boy's), and the page draws all six
var boyObject = (try! JSONSerialization.jsonObject(with: filtersAnswer(
    order: sixKeys,
    positions: Array(repeating: "Most", count: 6),
    pinSet: true,
    set: false,
    forList: [],
    user: "walkpinned"
))) as! [String: Any]
boyObject["pinned"] = true
let boyRowsOpened = HearthFiltersAnswer.parse(try! JSONSerialization.data(withJSONObject: boyObject))!
check(
    "filters: a pinned profile is drawn no Filters row (House draws the row through showsRow on the switch's pinned mark); a boy's rows opened by an adult are drawn",
    !HearthFiltersRule.showsRow(pinned: true) && !HearthFiltersRule.showsRow(pinned: nil) && HearthFiltersRule.showsRow(pinned: false)
        && HearthFiltersAnswer.parse(pinnedData).map { $0.pinned && HearthFiltersRule.pageRows($0).isEmpty } == true
        && HearthFiltersRule.pageRows(boyRowsOpened).count == 6
        && filterPageSrc.contains("if HearthFiltersRule.showsRow(pinned: sw.reading?.pinned)")
        && (sources["HearthHouse.swift"] ?? "").contains("HearthFiltersHouseRow()")
)
let filterRulesSrc = read("Hearth/App/Filter/HearthFiltersRules.swift")
let filterPair = filterRulesSrc + "\n" + filterPageSrc
check(
    "filters: no row is kept on the device (no UserDefaults, AppStorage, SceneStorage, file write or archive in the page)",
    !["UserDefaults", "AppStorage", "SceneStorage", "write(to", "FileManager", "NSKeyedArchiver", "Keychain"]
        .contains { filterPair.contains($0) }
)
let houseSentences = [
    "Nothing is taken out.",
    "Takes out the strongest.",
    "Takes out the strong and the strongest.",
    "Takes out all of it, the mild included.",
    "Mutes words. The picture plays on.",
    "Skips scenes.",
    "Catches most of it, not all. A short flash can be missed.",
    "These rows change what plays inside a film. They do not change which films are on the shelf.",
    "A shortcut. It sets all six rows at once. Each row can still be moved by itself.",
    "Every row Strict",
    "Every row Most",
    "Puts all six rows back to Off.",
    "Taking less out of a film asks for the house PIN.",
    "Muting and skipping work in Hearth Watch on a phone or an iPad. The living room TV plays films whole for now.",
    "\"Language\"",
    "\"Violence\"",
    "\"Gore\"",
    "\"Nudity\"",
    "\"Drugs\"",
    "\"Strict\"",
    "\"Up to PG\""
]
check(
    "filters: every row, position, level word and line comes from the house's answer; the app holds no copy of one",
    !houseSentences.contains { filterPair.contains($0) },
    houseSentences.filter { filterPair.contains($0) }.joined(separator: " | ")
)
check(
    "filters: the app's own words are the script's (the unreachable line of section 4 line 16; the gear, then House, then Filters)",
    script.contains(HearthFiltersWords.unreachable) && script.contains("then House, then Filters")
)
let filtersAll = filterPageSrc.components(separatedBy: "\n")
let filtersQuoted = filterPair.components(separatedBy: "\n")
    .filter {
        !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("forHTTPHeaderField") && !$0.contains("NSLog")
            && !$0.contains("media/filter") && !$0.contains("HearthLog") && !$0.contains("AppHealth") && !$0.contains("Timing(")
    }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "filters: every HWFILTERS line is inside #if DEBUG and carries no PIN; no string a person can see says a barred word",
    insideDebug(filtersAll, "HWFILTERS") && !filtersAll.filter { $0.contains("HWFILTERS") }.contains { $0.lowercased().contains("pin") }
        && !["jellyfin", "swiftfin", "server", "token", "transcode", "policy", "track", "span", "tagger", "whisper"]
        .contains { filtersQuoted.contains($0) }
)

// MARK: the player's Filters (order 2026-11-16-1943-CJP) [via Ultra]

let pfSrc = read("Hearth/App/Filter/HearthPlayerFilters.swift")
let pfRulesSrc = read("Hearth/App/Filter/HearthPlayerFiltersRules.swift")
let pfButtonsSrc = read("Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/VideoPlayer+ActionButtons.swift")
let pfEnumSrc = read("Shared/Objects/VideoPlayerActionButton.swift")
let pfFilterSrc = sources["HearthFilter.swift"] ?? ""
let pfPlaySrc = sources["HearthPlay.swift"] ?? ""
let upstreamMenu = ["audio", "subtitles", "playbackSettings"]
check(
    "player filters: the menu's Filters is offered on an adult's phone and never to a pinned profile (a boy's, the wall, the stand-in) nor before the house's reading",
    HearthPlayerFiltersRule.menu(upstreamMenu, entry: "filters", pinned: false) == upstreamMenu + ["filters"]
        && HearthPlayerFiltersRule.menu(upstreamMenu + ["filters"], entry: "filters", pinned: true) == upstreamMenu
        && HearthPlayerFiltersRule.menu(upstreamMenu, entry: "filters", pinned: nil) == upstreamMenu
        && HearthPlayerFiltersRule.menu(["filters"] + upstreamMenu, entry: "filters", pinned: false) == upstreamMenu + ["filters"]
        && pfSrc.contains("HearthPlayerFiltersRule.menu(resolved, entry: .hearthFilters, pinned: HearthSwitch.shared.reading?.pinned)")
        && pfButtonsSrc.contains("HearthPlayerFiltersMenu.with(resolvedActionButtons(rawMenuActionButtons))")
        && pfButtonsSrc.contains("case .hearthFilters:\n                HearthPlayerFiltersEntry()")
        && pfEnumSrc.contains("case hearthFilters")
)
let pfRunBody = body(of: "private func run(_ steps: [HearthPlayerFiltersRule.Step]) async", in: pfSrc)
check(
    "player filters: the film is paused while the rows are open (the tap pauses first; only Done plays it again)",
    HearthPlayerFiltersRule.onOpen().first == .pause && !HearthPlayerFiltersRule.onOpen().contains(.play)
        && pfRunBody.contains("case .pause:\n                session?.setPlaybackRequestStatus(status: .paused)")
        && pfSrc.components(separatedBy: "status: .playing").count == 2
        && pfRunBody
        .contains("case .play:\n                isOpen = false\n                session?.setPlaybackRequestStatus(status: .playing)")
        && pfSrc.contains("await run(HearthPlayerFiltersRule.onOpen())")
)
check(
    "player filters: Done asks the house for the film's moments again, and applies them, before the film goes on",
    HearthPlayerFiltersRule.onDone(wasPlaying: true) == [.ask, .play] && HearthPlayerFiltersRule.onDone(wasPlaying: false) == [.ask]
        && pfRunBody.contains("for s in steps")
        && pfRunBody.contains("case .ask:\n                let ms = await HearthFilterObserver.current?.askNow()")
        && pfFilterSrc.contains(
            "func askNow() async -> Int {\n        let ms = await HearthFilter.shared.ask(itemID, rev: true)\n        apply(HearthFilter.shared.held[itemID]?.answer)"
        )
        && pfSrc.contains("await run(HearthPlayerFiltersRule.onDone(wasPlaying: wasPlaying))")
)
check(
    "player filters: step 82's measure: on within 2 seconds of the pause, and never from the start",
    HearthPlayerFiltersRule.wentOn(pausedAt: 10, goingOnAt: 10.2) && HearthPlayerFiltersRule.wentOn(pausedAt: 10, goingOnAt: 12)
        && !HearthPlayerFiltersRule.wentOn(pausedAt: 10, goingOnAt: 0.4) && !HearthPlayerFiltersRule.wentOn(pausedAt: 10, goingOnAt: 12.5)
)
check(
    "player filters: its words are the script's (section 4 line 18), over the six rows and the positions sheet the Filters page draws",
    script.contains(HearthPlayerFiltersWords.top) && script.contains(HearthPlayerFiltersWords.foot)
        && script.contains("One button, \"\(HearthPlayerFiltersWords.done)\"")
        && script.contains("In the player's menu, on an adult's phone: \"\(HearthFiltersWords.filters)\"")
        && pfSrc.contains("HearthSixRows(rows: HearthFiltersRule.pageRows(a))")
        && pfSrc.contains("HearthFiltersSheetView(sheet: s, store: store)")
        && pfPlaySrc.contains(".overlay { HearthPlayerFiltersPanel() }")
)
let pfPair = pfSrc + "\n" + pfRulesSrc
let pfAll = pfSrc.components(separatedBy: "\n")
let pfQuoted = pfPair.components(separatedBy: "\n")
    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("NSLog") }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "player filters: nothing kept on the device or per film; every HWFILTER line inside #if DEBUG; no barred word on its screen",
    !["UserDefaults", "AppStorage", "SceneStorage", "write(to", "FileManager", "NSKeyedArchiver", "Keychain", "Defaults["]
        .contains { pfPair.contains($0) }
        && insideDebug(pfAll, "HWFILTER")
        && !["jellyfin", "swiftfin", "server", "token", "transcode", "policy", "track", "span", "tagger", "whisper"]
        .contains { pfQuoted.contains($0) }
)

// MARK: - 19. Words, the list Language mutes (order 2026-11-16-1943-CJQ, F13) [via Engineer]

let wSrc = read("Hearth/App/Filter/HearthWordsPage.swift")
let wRulesSrc = read("Hearth/App/Filter/HearthWordsRules.swift")
let wFiltersSrc = read("Hearth/App/Filter/HearthFiltersPage.swift")
let wPair = wSrc + "\n" + wRulesSrc
let wAll = wSrc.components(separatedBy: "\n")
check(
    "words: the Words row is drawn on an adult's phone, on the person's own rows, and never for a pinned profile (a boy's, the wall, the stand-in), before the house's reading, or on a boy's rows opened from For",
    HearthWordsRule.showsRow(pinned: false, other: false) && !HearthWordsRule.showsRow(pinned: true, other: false)
        && !HearthWordsRule.showsRow(pinned: nil, other: false) && !HearthWordsRule.showsRow(pinned: false, other: true)
        && wSrc.contains("if HearthWordsRule.showsRow(pinned: sw.reading?.pinned, other: other) {")
        && wFiltersSrc.components(separatedBy: "HearthWordsRow(other: store.other != nil)").count == 2
        && wFiltersSrc.contains("if HearthFiltersRule.showsRow(pinned: sw.reading?.pinned) {")
)
check(
    "words: the counts' words, \"Strongest: 12 words\" for many, \"Mild: 1 word\" for one, \"Strong: 0 words\" for none",
    HearthWordsRule.countLine("Strongest", 12) == "Strongest: 12 words" && HearthWordsRule.countLine("Mild", 1) == "Mild: 1 word"
        && HearthWordsRule.countLine("Strong", 0) == "Strong: 0 words" && HearthWordsRule.countLine("Mild", 2) == "Mild: 2 words"
        && script.contains("(\"\(HearthWordsRule.countLine("Strongest", 12))\")")
        && wSrc.contains("Text(HearthWordsRule.countLine(g.name, g.count))")
)
let wLoad = body(of: "func load(why: String) async", in: wSrc)
let wUnlock = body(of: "func unlock(_ digits: String) async", in: wSrc)
let wToggle = body(of: "func toggle(_ key: String) async", in: wSrc)
check(
    "words: no entry is asked for before a group is tapped (the open and the pad ask the counts only; a group is asked only from its tap, or again after a change while it is the open one)",
    HearthWordsRule.query(group: nil).isEmpty && HearthWordsRule.query(group: "mild") == [URLQueryItem(name: "group", value: "mild")]
        && wLoad.contains("call(\"GET\", group: nil,") && wUnlock.contains("call(\"GET\", group: nil,")
        && wToggle.contains("await openGroup(key, why: \"group\")")
        && wSrc.components(separatedBy: "await openGroup(").count == 3
        && wSrc.contains("if let k = open {\n                await openGroup(k, why: \"after\")")
        && wSrc.components(separatedBy: "store.toggle(").count == 2
        && wSrc.contains(".onTapGesture {\n            if !busy {\n                Task { await store.toggle(g.key) }")
        && wSrc.contains(".task {\n            await store.load(why: \"open\")")
)
let wShown = ["trombone", "porcupine"]
check(
    "words: no entry is drawn before a group is tapped (a closed group draws its count only; entries only under the open group, dropped when it closes or the page does)",
    HearthWordsRule.shown(open: nil, key: "strongest", entries: wShown).isEmpty
        && HearthWordsRule.shown(open: "mild", key: "strongest", entries: wShown).isEmpty
        && HearthWordsRule.shown(open: "strongest", key: "strongest", entries: wShown) == wShown
        && wSrc.contains("if store.open == g.key {\n                    openGroup(g, a)")
        && wSrc.contains("let shown = HearthWordsRule.shown(open: store.open, key: g.key, entries: store.entries)")
        && wToggle.contains("entries = []\n        if open == key {\n            open = nil\n            return")
        && body(of: "func close()", in: wSrc).contains("entries = []")
        && wSrc.contains(".onDisappear {\n            store.close()")
)
let wLogLines = wAll.filter { l in ["NSLog", "HearthLog", "print(", "Logger", "os_log", "AppHealth.failed"].contains { l.contains($0) } }
let wInterp = wLogLines.flatMap { line in
    line.components(separatedBy: "\\(").dropFirst().map { String($0.prefix { $0 != ")" }) }
}

check(
    "words: nothing of a group is written to the device or to a log line (memory only, an ephemeral session, the Debug line counts and times only, inside #if DEBUG)",
    ![
        "UserDefaults",
        "AppStorage",
        "SceneStorage",
        "write(to",
        "FileManager",
        "NSKeyedArchiver",
        "Keychain",
        "Defaults[",
        "URLSession.shared",
        "URLCache"
    ]
        .contains { wPair.contains($0) }
        && wSrc.contains("URLSession(configuration: .ephemeral)")
        && !wInterp.isEmpty && Set(wInterp).isSubset(of: ["method", "why", "status", "counts", "n", "ms"])
        && insideDebug(wAll, "HWWORDS") && !wSrc.contains("HearthLog")
        && wSrc.contains("AppHealth.begin(\"words-change\")") && wSrc.contains("AppHealth.finish(\"words-change\")"),
    "log interpolations \(Set(wInterp).sorted())"
)
let wQuoted = wPair.components(separatedBy: "\n")
    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("NSLog") && !$0.contains("forHTTPHeaderField") }
    .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
    .joined(separator: " ")
    .lowercased()
check(
    "words: the page's own word is the script's (section 4 line 24: Words); its lines are the house's; no barred word on its screens",
    script.contains("The row \"\(HearthWordsWords.words)\" on the Filters page, adults only.")
        && wSrc.contains("a.lines[\"top\"]") && wSrc.contains("a.lines[\"add\"]") && wSrc.contains("a.lines[\"move\"]")
        && wSrc.contains("a.lines[\"remove\"]") && wSrc.contains("note = fresh.lines[\"saved\"]")
        && !["jellyfin", "swiftfin", "server", "token", "transcode", "policy", "track", "span", "tagger", "whisper"]
        .contains { wQuoted.contains($0) }
)
let wAdd = HearthWordsRule.body(.add(word: "marmalade", group: "mild"), pin: "0000")
let wMove = HearthWordsRule.body(.move(word: "trombone", to: "strong"), pin: nil)
let wRemove = HearthWordsRule.body(.remove(word: "marmalade", from: "mild"), pin: nil)
let wGroups = [
    HearthWordsGroup(key: "mild", name: "Mild", count: 4),
    HearthWordsGroup(key: "strong", name: "Strong", count: 4),
    HearthWordsGroup(key: "strongest", name: "Strongest", count: 4)
]
let wCounts = #"{"groups":[{"key":"mild","name":"Mild","count":4},{"key":"strong","name":"Strong","count":4},{"key":"strongest","name":"Strongest","count":4}],"pin_set":true,"lines":{"top":"T"}}"#
let wSaved = #"{"ok":true,"groups":[{"key":"mild","name":"Mild","count":5},{"key":"strong","name":"Strong","count":4},{"key":"strongest","name":"Strongest","count":4}],"line":"S"}"#
let wOne = #"{"group":"strong","entries":["a"]}"#
check(
    "words: a change is one POST in the route's shape (add: the group; move: where it goes; remove: where it is), the PIN in the body, a GET's in the header; the counts and Saved line read from the answer; a group's entries only from that group's answer",
    wAdd == ["action": "add", "word": "marmalade", "group": "mild", "pin": "0000"]
        && wMove == ["action": "move", "word": "trombone", "group": "strong"]
        && wRemove == ["action": "remove", "word": "marmalade", "group": "mild"]
        && HearthWordsAnswer.parse(Data(wCounts.utf8))?.groups == wGroups
        && HearthWordsAnswer.parse(Data(wCounts.utf8))?.counts == "4,4,4"
        && HearthWordsAnswer.parse(Data(wSaved.utf8))?.lines["saved"] == "S"
        && HearthWordsRule.entries(Data(wOne.utf8), group: "strongest") == nil
        && HearthWordsRule.entries(Data(wOne.utf8), group: "strong") == ["a"]
        && HearthWordsRule.targets(wGroups, from: "strongest").map(\.key) == ["mild", "strong"]
        && HearthWordsRule.cleaned(" Marmalade \u{2019}s  ") == "marmalade 's"
        && wSrc.contains("let header = method == \"GET\" ? pin : nil")
        && wSrc.contains("req.setValue(pin, forHTTPHeaderField: \"X-Hearth-Pin\")")
)
let wPadAnswer = #"{"error":"The word list is kept behind the house PIN.","pin_needed":true}"#
check(
    "words: the page opens behind the pad with the house's line once a PIN exists, and with nothing asked before one (the pad is drawn only on the house's pin_needed)",
    HearthFiltersRule.outcome(status: 403, data: Data(wPadAnswer.utf8)) == .pad("The word list is kept behind the house PIN.")
        && HearthFiltersRule.outcome(status: 200, data: Data(wCounts.utf8)) == .done
        && wSrc.contains("} else if let line = store.padLine {")
        && wSrc.contains("HearthFiltersPad(reason: line, count: digits.count, busy: busy, press: press)")
        && script.contains("Under its pad: \"The word list is kept behind the house PIN.\"")
)

check(
    "release: the probe's -hwForceConverted switch and the converted line are inside #if DEBUG (order CJR)",
    insideDebug(read("Hearth/App/HearthPlay.swift").components(separatedBy: .newlines), "-hwForceConverted")
        && insideDebug(read("Hearth/App/HearthPlay.swift").components(separatedBy: .newlines), "forced=converted")
        && insideDebug(read("Hearth/App/HearthFilter.swift").components(separatedBy: .newlines), "HWFILTER stream converted")
)

// Order CLB (house media C5) [via Engineer]: a film series, its page and the two lists that lead to it.
func clbDate(_ y: Int, _ m: Int, _ d: Int) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c.date(from: DateComponents(year: y, month: m, day: d))!
}

let clbRE: [HearthSeriesFilm] = [
    .init(id: "f6", title: "Resident Evil: The Final Chapter", premiere: clbDate(2016, 12, 23), year: 2016),
    .init(id: "f2", title: "Resident Evil: Apocalypse", premiere: clbDate(2004, 9, 10), year: 2004),
    .init(id: "f4", title: "Resident Evil: Afterlife", premiere: clbDate(2010, 9, 10), year: 2010),
    .init(id: "f1", title: "Resident Evil", premiere: clbDate(2002, 3, 15), year: 2002),
    .init(id: "f5", title: "Resident Evil: Retribution", premiere: clbDate(2012, 9, 14), year: 2012),
    .init(id: "f3", title: "Resident Evil: Extinction", premiere: clbDate(2007, 9, 21), year: 2007),
]
check(
    "series: the films first to last by release date, oldest first (Resident Evil 2002 at the top, 2016 at the foot)",
    HearthSeriesRule.ordered(clbRE).compactMap(HearthSeriesRule.year) == [2002, 2004, 2007, 2010, 2012, 2016]
        && HearthSeriesRule.ordered(clbRE).first?.title == "Resident Evil"
)
let clbTies: [HearthSeriesFilm] = [
    .init(id: "a", title: "Bravo", premiere: clbDate(2004, 3, 1), year: 2004),
    .init(id: "b", title: "Alpha", premiere: nil, year: 2004),
    .init(id: "c", title: "Delta", premiere: clbDate(2001, 6, 1), year: 2001),
    .init(id: "d", title: "Charlie", premiere: clbDate(2001, 6, 1), year: 2001),
    .init(id: "e", title: "Zulu", premiere: nil, year: 1999),
    .init(id: "f", title: "Echo", premiere: nil, year: 1999),
    .init(id: "g", title: "Undated", premiere: nil, year: nil),
]
check(
    "series: the tie rules: no date takes 1 January of its year; the same date by title; none and the same year by title; a film with neither last",
    HearthSeriesRule.ordered(clbTies).map(\.title) == ["Echo", "Zulu", "Charlie", "Delta", "Alpha", "Bravo", "Undated"]
)
check(
    "series: two films of one year go by their full dates",
    HearthSeriesRule.ordered([
        .init(id: "x", title: "A late one", premiere: clbDate(2010, 11, 1), year: 2010),
        .init(id: "y", title: "B early one", premiere: clbDate(2010, 2, 1), year: 2010),
    ])
    .map(\.id) == ["y", "x"]
)
let clbOne = [HearthSeriesFilm(id: "m1", title: "A Trip to the Moon", premiere: nil, year: 1902)]
check(
    "series: one film a person may see shows alone, none shows nothing, two or more is a series with its count",
    HearthSeriesRule.shape(clbOne) == .film(id: "m1") && HearthSeriesRule.shape([]) == .nothing
        && HearthSeriesRule.shape(clbRE) == .series(count: 6)
        && HearthSeriesRule.shape(Array(clbRE.prefix(2))) == .series(count: 2)
)
let clbEntries = [
    HearthSeriesEntry(id: "re", houseName: "Resident Evil Collection", films: clbRE),
    HearthSeriesEntry(id: "lone", houseName: "Die Hard Collection", films: [.init(id: "dh", title: "Die Hard", premiere: nil, year: 1988)]),
    HearthSeriesEntry(id: "gone", houseName: "Hidden Collection", films: []),
]
let clbMap = HearthSeriesRule.map(clbEntries)
check(
    "series: the map of film to series holds only a series of two or more; a lone film stays a film in the list",
    clbMap.count == 6 && clbMap["f1"] == "re" && clbMap["dh"] == nil
        && HearthSeriesRule.shown(clbEntries) == ["re"]
)
check(
    "series: the name is the house's without a last word \"Collection\", nothing in its place",
    HearthSeriesRule.name("Resident Evil Collection") == "Resident Evil"
        && HearthSeriesRule.name("Hearth Watch trial series") == "Hearth Watch trial series"
        && HearthSeriesRule.name("Collection") == "Collection"
        && HearthSeriesRule.name("The Collection Box") == "The Collection Box"
        && HearthSeriesRule.name("Die Hard Collection ") == "Die Hard"
)
let clbVersions = clbRE + [
    .init(id: "f2", title: "Resident Evil: Apocalypse", premiere: clbDate(2004, 9, 10), year: 2004),
    .init(id: "f2b", title: "Resident Evil: Apocalypse", premiere: clbDate(2004, 9, 10), year: 2004),
]
check(
    "series: a film in several versions once: the same id once, one title and one year once, and the count is films, not versions",
    HearthSeriesRule.ordered(clbVersions).count(where: { $0.title == "Resident Evil: Apocalypse" }) == 1
        && HearthSeriesRule.shape(clbVersions) == .series(count: 6)
)
check(
    "series: the count reads \"<n> films\" (script section 4 line 28), never a part of a larger number",
    HearthSeriesRule.countWords(6) == "6 films" && HearthSeriesRule.countWords(2) == "2 films"
        && !HearthSeriesRule.countWords(2).contains(" of ")
        && script.contains("\"6 films\"") && script.contains("\"2 films\"")
)
var clbPlaced = Set<String>()
let clbPage1 = HearthSeriesRule.arrangeList(
    [.film("a1"), .film("dh"), .film("f1"), .film("f3"), .film("h1")],
    map: clbMap, shown: ["re"], placed: &clbPlaced
)
let clbPage2 = HearthSeriesRule.arrangeList([.film("f2"), .film("t1")], map: clbMap, shown: ["re"], placed: &clbPlaced)
check(
    "series: the Movies list shows a series once, at its first film's place, and none of its films beside it, across pages",
    clbPage1 == [.film("a1"), .film("dh"), .series("re"), .film("h1")] && clbPage2 == [.film("t1")]
)
check(
    "series: search lists the series before the films, each film by its own title; a lone film's series is never added",
    HearthSeriesRule.arrangeSearch(query: "res", entries: clbEntries, rows: [.film("f1"), .film("f2")])
        == [.series("re"), .film("f1"), .film("f2")]
        && HearthSeriesRule.arrangeSearch(query: "Die", entries: clbEntries, rows: [.film("dh")]) == [.film("dh")]
        && HearthSeriesRule.arrangeSearch(query: "zzz", entries: clbEntries, rows: []) == []
)
let clbSrc = read("Hearth/App/HearthSeries.swift")
check(
    "series: the one read is as the person signed in, and the count is the films in the answer, never a count field the house sends",
    clbSrc.contains("p.userID = session.user.id") && !clbSrc.contains("childCount") && !clbSrc.contains("recursiveItemCount")
        && clbSrc.contains("HearthSeriesRule.shape(rules)")
)
check(
    "series: the page, the Movies list and search are each one hook in upstream's own file (CLB)",
    read("Shared/Views/ItemContentGroupView/ItemContentGroupProvider.swift")
        .contains("return try await HearthSeriesPage.groups(for: fullItem, userSession: userSession)")
        && read("Shared/Views/ItemView/ItemView.swift").contains("if HearthSeriesPage.isSeries(provider.item) {")
        && read("Shared/Views/ItemView/ItemView.swift").contains("HearthSeriesPage.barTitle(provider.item)")
        && read("Shared/Objects/Libraries/ItemLibrary.swift").contains("return try await HearthSeriesList.arrange(")
        && !read("Shared/ViewModels/ContentGroupViewModel/SearchContentGroupProvider.swift").contains(".boxSet")
        && read("Shared/Extensions/JellyfinAPI/BaseItemDto/BaseItemDto.swift")
        .contains("type == .boxSet ? HearthSeriesRule.name(name ?? L10n.unknown) : name ?? L10n.unknown")
)
check(
    "series: the page's words are the name, the count and each film's title and year: no word of its own",
    !clbSrc.contains("Text(\"") && !clbSrc.lowercased().contains("box set")
)

// Order CLC (house media C6) [via Engineer]: a film series once on the home's rows, and the kept shelf per mode.
let clcMap = ["f1": "re", "f2": "re", "f3": "re"]
var clcPlaced = Set<String>()
let clcRecent = HearthSeriesShelfRule.collapse(
    [.film("a1"), .film("f3"), .film("dh"), .film("f1"), .film("f2"), .film("t1")],
    kind: .recentlyAdded, map: clcMap, placed: &clcPlaced
)
var clcPlacedL = Set<String>()
let clcLatest = HearthSeriesShelfRule.collapse([.film("f2"), .film("f1")], kind: .latest, map: clcMap, placed: &clcPlacedL)
check(
    "series on the home: a row draws a series once, at the place of its first film, none of its films beside it (CLC)",
    clcRecent == [.film("a1"), .series("re"), .film("dh"), .film("t1")] && clcLatest == [.series("re")]
)
var clcPage = Set<String>()
let clcP1 = HearthSeriesShelfRule.collapse([.film("a1"), .film("f1")], kind: .recentlyAdded, map: clcMap, placed: &clcPage)
let clcP2 = HearthSeriesShelfRule.collapse([.film("f2"), .film("t1")], kind: .recentlyAdded, map: clcMap, placed: &clcPage)
check(
    "series on the home: a row's later page draws no second tile and none of the series' films (CLC)",
    clcP1 == [.film("a1"), .series("re")] && clcP2 == [.film("t1")]
)
var clcR = Set<String>(), clcN = Set<String>(), clcO = Set<String>()
let clcResumeRows: [HearthSeriesRow] = [.film("f1"), .film("f2"), .film("a1")]
check(
    "series on the home: Continue watching and Next Up are never collapsed; each film under its own title (CLC)",
    HearthSeriesShelfRule.collapse(clcResumeRows, kind: .resume, map: clcMap, placed: &clcR) == clcResumeRows
        && HearthSeriesShelfRule.collapse(clcResumeRows, kind: .nextUp, map: clcMap, placed: &clcN) == clcResumeRows
        && HearthSeriesShelfRule.collapse(clcResumeRows, kind: .other, map: clcMap, placed: &clcO) == clcResumeRows
        && !HearthSeriesShelfRule.collapses(.resume) && !HearthSeriesShelfRule.collapses(.nextUp)
        && !read("Shared/Objects/Libraries/ResumeItemsLibrary.swift").contains("HearthSeries")
        && !read("Shared/Objects/Libraries/NextUpLibrary.swift").contains("HearthSeries")
)
check(
    "series on the home: a series of one film the person may see is that film alone, of none nothing; the tile's count is the answer's (CLC)",
    HearthSeriesShelfRule.counts(clbEntries) == HearthSeriesShelfRule.counts(clbEntries).filter { $0.value >= 2 }
        && HearthSeriesShelfRule.counts([
            HearthSeriesEntry(id: "t", houseName: "Trial", films: [
                HearthSeriesFilm(id: "m", title: "Moon", premiere: nil, year: 1902),
                HearthSeriesFilm(id: "c", title: "Copy", premiere: nil, year: nil),
            ]),
            HearthSeriesEntry(id: "x", houseName: "Above", films: []),
            HearthSeriesEntry(id: "y", houseName: "One", films: [HearthSeriesFilm(id: "o", title: "One", premiere: nil, year: 2001)]),
        ]) == ["t": 2]
        && HearthSeriesRule.countWords(2) == "2 films"
)
let clcTile = KeptItem(id: "re", name: "Resident Evil", year: nil, poster: nil, json: nil, films: 6)
let clcFilm = KeptItem(id: "a1", name: "A Trip to the Moon", year: 1902, poster: nil, json: nil)
let clcUnf = KeptShelf(
    mode: "unfiltered", savedAt: Date(), rows: [KeptRow(title: "Recently Added", landscape: false, items: [clcFilm, clcTile])],
    series: clcMap
)
check(
    "kept shelf: a tile kept in one mode is never drawn in another (CLC)",
    HearthSeriesShelfRule.drawable(clcUnf, mode: "family-PG") == nil
        && HearthSeriesShelfRule.drawable(clcUnf, mode: nil) == nil
        && HearthSeriesShelfRule.drawable(clcUnf, mode: "unfiltered").map(HearthSeriesShelfRule.tiles) == 1
        && read("Hearth/App/HearthShelf.swift").contains("let s = HearthSeriesShelfRule.drawable(read, mode: mode)")
)
let clcFam = KeptShelf(
    mode: "family-PG", savedAt: Date(), rows: [KeptRow(title: "Recently Added", landscape: false, items: [clcFilm, clcTile])],
    series: [:]
)
check(
    "kept shelf: a mode's folder holds no tile that mode may not show; a tile is kept only with the map it was drawn with (CLC)",
    HearthSeriesShelfRule.keptRows(clcFam.rows, map: [:]).flatMap(\.items) == [clcFilm]
        && HearthSeriesShelfRule.drawable(clcFam, mode: "family-PG").map(HearthSeriesShelfRule.tiles) == 0
        && HearthSeriesShelfRule.keptRows(clcUnf.rows, map: clcMap).flatMap(\.items) == [clcFilm, clcTile]
        && read("Hearth/App/HearthShelf.swift").contains("rows = HearthSeriesShelfRule.keptRows(rows, map: map)")
        && read("Hearth/App/HearthSeriesShelf.swift")
        .contains("guard let session, let read = try? await HearthSeriesStore.shared.read(session) else { return [:] }")
)
let clcOld = #"{"mode":"unfiltered","savedAt":0,"rows":[{"title":"Recently Added","landscape":false,"items":[{"id":"f1","name":"Resident Evil"}]}]}"#
let clcOldShelf = try? JSONDecoder().decode(KeptShelf.self, from: Data(clcOld.utf8))
check(
    "kept shelf: a shelf kept by an earlier build still opens, with no tile and no map (CLC)",
    clcOldShelf?.series == nil && clcOldShelf?.rows.first?.items.first?.films == nil
        && clcOldShelf.flatMap { HearthSeriesShelfRule.drawable($0, mode: "unfiltered") }.map(HearthSeriesShelfRule.tiles) == 0
)
let clcSrc = read("Hearth/App/HearthSeriesShelf.swift")
check(
    "series on the home: Recently Added and Latest Movies are each one hook in upstream's file; the tile's count and edges one line each (CLC)",
    read("Shared/Objects/Libraries/ItemLibrary.swift")
        .contains("HearthSeriesShelf.recentlyAdded(\n                pageState.items(from: response),")
        && read("Shared/Objects/Libraries/ItemLibrary.swift").contains("return try await HearthSeriesList.arrange(")
        && read("Shared/Objects/Libraries/LatestInLibrary.swift").contains("return try await HearthSeriesShelf.latest(")
        && read("Shared/Extensions/JellyfinAPI/BaseItemDto/BaseItemDto+PosterSubtitle.swift")
        .contains("if let words = HearthSeriesTiles.words(self) {\n            return words\n        }")
        && read("Shared/Components/PosterButton.swift").contains(".hearthSeriesEdges(item)")
        && read("Shared/Components/PosterButton.swift").contains(".hearthSeriesTileID(item)")
)
check(
    "series on the home: the tile reads the one read as the person, its count from the answer; no word of its own (CLC)",
    clcSrc.contains("HearthSeriesStore.shared.read(pageState.userSession)") && clcSrc.contains("HearthSeriesShelfRule.counts(read.entries)")
        && !clcSrc.contains("Text(\"") && !clcSrc.lowercased().contains("box set")
        && !clcSrc.contains("recursiveItemCount")
)

// Order CPV [via Archiver]: live TV, row 7 of the live TV plan (the sample in the app).
let cpvResolver = read("Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift")
let cpvLive = read("Hearth/App/HearthLive.swift")
let cpvViews = read("Shared/Objects/Libraries/UserViewLibrary.swift")
check(
    "live: a live channel never plays direct, so the house carries it; a film keeps upstream's choice (CPV)",
    !HearthLiveRule.directPlayAllowed(isLive: true) && HearthLiveRule.directPlayAllowed(isLive: false)
        && cpvResolver
        .contains(
            "if !HearthLiveRule.directPlayAllowed(isLive: HearthLive.isLive(item)) {\n            playbackInfo.enableDirectPlay = false\n        }"
        )
)
check(
    "live: a channel is live by upstream's own reading or by its kind (CPV)",
    cpvLive.contains("return item.isLiveStream || item.type == .tvChannel")
)
check(
    "live: the Media list no longer drops the Live TV view; the server alone decides who gets the row (CPV)",
    !cpvViews.contains("patch.value.collectionType != .livetv")
        && cpvViews.contains("!excludedLibraryIDs.contains(patch.value.id ?? \"\")\n            }")
)
check(
    "live: Live TV is not in the hidden table; On Now and Record are (CPV)",
    !HearthHiddenTable.entries.contains { $0.entry == "live TV on the Media tab" }
        && HearthHiddenTable.entries.contains { $0.entry == "live TV on the home (On Now)" && $0.labels == ["On Now"] }
        && HearthHiddenTable.entries.contains { $0.entry == "recording (live TV) on a film's page" && $0.labels == ["Record"] }
        && read("Shared/ViewModels/ContentGroupViewModel/DefaultContentGroupProvider.swift")
        .contains("// Hearth Watch (order CGI): no live TV row (On Now)")
)
check(
    "live: the row opens the channels, hearted first then by name, never the landing with guide, recordings and schedule (CPV)",
    cpvViews.contains("router.route(to: .library(library: HearthLiveChannels()), in: namespace)")
        && !cpvViews.contains("router.route(to: .liveTV")
        && cpvViews.contains(".hearthLiveLast { $0.value.collectionType == .livetv }")
        && [1, 2, 3, 4].hearthLiveLast { $0 == 2 } == [1, 3, 4, 2]
        && cpvLive.contains("parameters.enableFavoriteSorting = true") && cpvLive.contains("parameters.sortBy = [.sortName]")
)
check(
    "live: not answering: a failed channel at once, a silent one at 42 s home and 57 s away from the player opening; never once it moved, never a film (CPV, times CVW)",
    HearthLiveRule.notAnswering(isLive: true, moved: false, failed: true, sinceOpen: 1, home: true)
        && !HearthLiveRule.notAnswering(isLive: true, moved: false, failed: false, sinceOpen: 41.9, home: true)
        && HearthLiveRule.notAnswering(isLive: true, moved: false, failed: false, sinceOpen: 42, home: true)
        && !HearthLiveRule.notAnswering(isLive: true, moved: false, failed: false, sinceOpen: 56.9, home: false)
        && HearthLiveRule.notAnswering(isLive: true, moved: false, failed: false, sinceOpen: 57, home: false)
        && !HearthLiveRule.notAnswering(isLive: true, moved: true, failed: true, sinceOpen: 99, home: true)
        && !HearthLiveRule.notAnswering(isLive: false, moved: false, failed: true, sinceOpen: 99, home: true)
        && HearthLiveRule.giveUp(home: true) < Double(HearthLiveRule.scriptSeconds(home: true))
        && HearthLiveRule.giveUp(home: false) < Double(HearthLiveRule.scriptSeconds(home: false))
)
check(
    "live: a channel that starts is not cut off: the at-home wait is above the slowest at-home first picture measured (28.2 s, a channel the house had not read) with 10 s to spare, at most 45 s; away at least 15 s more, at most 60 s (CVW)",
    HearthLiveRule.giveUp(home: true) >= 28.2 + 10 && HearthLiveRule.scriptSeconds(home: true) <= 45
        && HearthLiveRule.scriptSeconds(home: false) >= HearthLiveRule.scriptSeconds(home: true) + 15
        && HearthLiveRule.scriptSeconds(home: false) <= 60
        && !HearthLiveRule.notAnswering(isLive: true, moved: false, failed: false, sinceOpen: 38.2, home: true)
)
check(
    "live: upstream's error alert stays for a film and is held for a live channel, whose line the player shows (CPV)",
    HearthLiveRule.upstreamAlert(failed: true, isLive: false) && !HearthLiveRule.upstreamAlert(failed: true, isLive: true)
        && !HearthLiveRule.upstreamAlert(failed: false, isLive: false)
        && read("Shared/Views/VideoPlayer/VideoPlayer.swift")
        .contains("isPresented: .constant(HearthLiveRule.upstreamAlert(")
        && read("Shared/Views/VideoPlayer/VideoPlayer.swift").contains("isLive: HearthLive.isLive(mediaSession.item)")
        && read("Hearth/App/HearthPlay.swift").contains("line = HearthLiveWords.notAnswering")
)
check(
    "live: a page that will not load in Family mode: a channel listed here reads the Live TV line; a film, or a pinned profile, the film's (CPV)",
    HearthLiveRule.hiddenPageLine(channelSeen: true, pinned: false) == HearthLiveWords.familyLink
        && HearthLiveRule.hiddenPageLine(channelSeen: false, pinned: false) == HearthSwitchWords.familyLink
        && HearthLiveRule.hiddenPageLine(channelSeen: true, pinned: true) == HearthSwitchWords.familyLink
        && read("Shared/Views/ItemView/ItemView.swift").contains("HearthHiddenPage(itemID: provider.item.id) {")
)
check(
    "live: an empty search in Family mode: the Family line for an adult, nothing under the shelf line on a pinned profile (CPV)",
    HearthLiveRule.familySearchLine(family: true, pinned: false) && !HearthLiveRule.familySearchLine(family: true, pinned: true)
        && !HearthLiveRule.familySearchLine(family: false, pinned: false)
        && read("Hearth/App/HearthSwitch.swift")
        .contains("if HearthLiveRule.familySearchLine(family: sw.reading?.family ?? true, pinned: sw.reading?.pinned ?? false) {")
)
let cpvScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
check(
    "live: the words are the script's, letter for letter (section 4, lines 29 and 30) (CPV)",
    cpvScript.contains("\"\(HearthLiveWords.notAnswering)\"") && cpvScript.contains("\"\(HearthLiveWords.familyLink)\"")
)
check(
    "live: line 30 of the script carries the rule's figures, from the tap, at home and away (CVW)",
    cpvScript
        .contains(
            "At home the line is up inside \(HearthLiveRule.scriptSeconds(home: true)) seconds of the tap; away from home, inside \(HearthLiveRule.scriptSeconds(home: false))."
        )
)
let cpvBanned = ["jellyfin", "swiftfin", "server", "token", "transcode", "policy", "tuner", "playlist", "iptv", "m3u"]
check(
    "live: neither line carries a barred word (CPV)",
    !cpvBanned.contains { (HearthLiveWords.notAnswering + HearthLiveWords.familyLink).lowercased().contains($0) }
)

// 30. Offline films (order 2026-11-21-0902-DAZ) [via Engineer]: script section 4 lines 34 to 42, section 5f group Q.
let dazScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
let dazWords: [String] = [
    HearthOfflineWords.download, HearthOfflineWords.gettingReady, HearthOfflineWords.gettingReadyLine,
    HearthOfflineWords.downloading(42), HearthOfflineWords.paused(42), HearthOfflineWords.pausedLine,
    HearthOfflineWords.downloaded, HearthOfflineWords.stop, HearthOfflineWords.remove, HearthOfflineWords.couldNot,
    HearthOfflineWords.keepFor, HearthOfflineWords.removedByItself, HearthOfflineWords.about("2.8 GB"),
    HearthOfflineWords.noRoom(need: "2.8 GB", free: "1.9 GB"), HearthOfflineWords.except(2, device: "iPad"),
    HearthOfflineWords.except(1, device: "iPad"), HearthOfflineWords.removed("2.8 GB"), HearthOfflineWords.listEmpty,
    HearthOfflineWords.total(2, "5.1 GB"), HearthOfflineWords.total(1, "2.8 GB"),
] + HearthOfflineWords.lengths
let dazMissing = dazWords.filter { !dazScript.contains("\"\($0)\"") }
check(
    "offline: every word of the control, the lengths and the lines is the script's, in quotes (DAZ)",
    dazMissing.isEmpty,
    dazMissing.joined(separator: " | ")
)
check(
    "offline: the three lengths in order, 7 unless picked; anything else is 7 (DAZ)",
    HearthOfflineRule.lengths == [2, 7, 30] && HearthOfflineRule.days(nil) == 7 && HearthOfflineRule.days(2) == 2
        && HearthOfflineRule.days(30) == 30 && HearthOfflineRule.days(1) == 7 && HearthOfflineRule.days(31) == 7
        && HearthOfflineWords.lengths == ["2 days", "7 days", "30 days"]
)
check(
    "offline: sizes read to a tenth of a GB, never 0.0; two hours is about 2.8 GB (DAZ)",
    HearthOfflineRule.gb(2_800_000_000) == "2.8 GB" && HearthOfflineRule.gb(30_000_000) == "0.1 GB"
        && HearthOfflineRule.gb(HearthOfflineRule.estimateBytes(runTimeTicks: 2 * 3600 * 10_000_000)) == "2.8 GB"
)
check(
    "offline: room is checked before the house is asked; the walk's full device reads less than the film (DAZ)",
    !HearthOfflineRule.fits(need: 2_800_000_000, free: 1_900_000_000) && HearthOfflineRule.fits(need: 1, free: 1)
        && HearthOfflineRule.fullDeviceFree(need: 300_000_000) < 300_000_000
        && HearthOfflineRule.fullDeviceFree(need: 2_800_000_000) < 2_800_000_000
)
let dazP1 = HearthOfflineRule.percent(done: 42, total: 100, shown: 0, complete: false)
let dazP2 = HearthOfflineRule.percent(done: 30, total: 100, shown: dazP1, complete: false)
check(
    "offline: how far never falls, reads 99 at most until every byte is down, 100 when it is (DAZ)",
    dazP1 == 42 && dazP2 == 42 && HearthOfflineRule.percent(done: 100, total: 100, shown: 0, complete: false) == 99
        && HearthOfflineRule.percent(done: 0, total: 100, shown: 50, complete: true) == 100
)
let dazCover: (Int64) -> Bool = { total in
    let p = HearthOfflineRule.pieces(total)
    var next: Int64 = 0
    for r in p {
        if r.lowerBound != next {
            return false
        }
        next = r.upperBound + 1
    }
    return next == total && p.count <= 200
}

check(
    "offline: the pieces cover the copy exactly, end to end, at most 200 (DAZ)",
    dazCover(1) && dazCover(4_123_457) && dazCover(2_800_000_000) && HearthOfflineRule.pieces(0).isEmpty
)
var dazCal = Calendar(identifier: .gregorian)
dazCal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let dazNow = dazCal.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 10, minute: 0))!
let dazLate = dazCal.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 23, minute: 50))!
check(
    "offline: the time left in line 36's words (DAZ)",
    HearthOfflineRule.timeLeft(end: dazNow.addingTimeInterval(7 * 86400), now: dazNow, calendar: dazCal) == "7 days left"
        && HearthOfflineRule.timeLeft(end: dazNow.addingTimeInterval(25 * 3600), now: dazNow, calendar: dazCal) == "2 days left"
        && HearthOfflineRule.timeLeft(end: dazLate.addingTimeInterval(23 * 3600), now: dazLate, calendar: dazCal) == "23 hours left"
        && HearthOfflineRule.timeLeft(end: dazLate.addingTimeInterval(30 * 60), now: dazLate, calendar: dazCal) == "1 hour left"
        && HearthOfflineRule.timeLeft(end: dazNow.addingTimeInterval(11 * 3600 + 42 * 60), now: dazNow, calendar: dazCal)
        == "Leaves today at 9:42 PM"
        && HearthOfflineRule.timeLeft(end: dazNow.addingTimeInterval(-1), now: dazNow, calendar: dazCal) == nil
)
check(
    "offline: the floor, a film past its end has ended; the end is the length from Downloaded (DAZ)",
    HearthOfflineRule.expired(end: dazNow, now: dazNow) && HearthOfflineRule.expired(end: dazNow.addingTimeInterval(-60), now: dazNow)
        && !HearthOfflineRule.expired(end: dazNow.addingTimeInterval(60), now: dazNow) && !HearthOfflineRule.expired(
            end: nil,
            now: dazNow
        )
        && HearthOfflineRule.end(downloadedAt: dazNow, days: 7) == dazNow.addingTimeInterval(7 * 86400)
)
check(
    "offline: a film shows only while the pill reads its level or a higher one; unknown shows nothing (DAZ)",
    HearthOfflineRule.shows(downloadedUnder: "family-PG", pill: "unfiltered")
        && !HearthOfflineRule.shows(downloadedUnder: "unfiltered", pill: "family-PG")
        && HearthOfflineRule.shows(downloadedUnder: "family-PG", pill: "family-PG")
        && !HearthOfflineRule.shows(downloadedUnder: "unfiltered", pill: nil)
)
check(
    "offline: the control never on a pinned profile; greyed only out of reach with nothing on the device (DAZ)",
    !HearthOfflineRule.controlShown(pinned: true, onDevice: true) && HearthOfflineRule.controlShown(pinned: false, onDevice: false)
        && HearthOfflineRule.controlShown(pinned: nil, onDevice: true) && !HearthOfflineRule.controlShown(pinned: nil, onDevice: false)
        && HearthOfflineRule.downloadGreyed(unreachable: true, phase: .none)
        && !HearthOfflineRule.downloadGreyed(unreachable: true, phase: .downloaded)
        && !HearthOfflineRule.downloadGreyed(unreachable: false, phase: .none)
)
check(
    "offline: one choice behind the control: Stop while it comes, Remove once it is down (DAZ)",
    HearthOfflineRule.choice(.none) == nil && HearthOfflineRule.choice(.gettingReady) == "Stop the download"
        && HearthOfflineRule.choice(.downloading(3)) == "Stop the download" && HearthOfflineRule.choice(.paused(3)) == "Stop the download"
        && HearthOfflineRule.choice(.downloaded) == "Remove download"
)
check(
    "offline: Play takes the device's copy with nothing connected and away; at home with an answer, the house's (DAZ)",
    HearthOfflineRule.playsFromDevice(onDevice: true, unreachable: true, home: false)
        && HearthOfflineRule.playsFromDevice(onDevice: true, unreachable: false, home: false)
        && !HearthOfflineRule.playsFromDevice(onDevice: true, unreachable: false, home: true)
        && !HearthOfflineRule.playsFromDevice(onDevice: false, unreachable: true, home: false)
)
check(
    "offline: the house's ask answer is read only whole; the door's states (DAZ)",
    HearthOfflineRule.ask(["pass": "u=a&e=1&s=b", "end": 10, "now": 5, "days": 5]) == .init(pass: "u=a&e=1&s=b", end: 10, now: 5, days: 7)
        && HearthOfflineRule.ask(["end": 10, "now": 5]) == nil
        && HearthOfflineRule.door(status: 202, ["state": "waiting"]) == .making
        && HearthOfflineRule.door(status: 200, ["state": "ready", "bytes": 4000]) == .ready(4000)
        && HearthOfflineRule.door(status: 200, ["state": "failed"]) == .failed
        && HearthOfflineRule.door(status: 404, nil) == .failed && HearthOfflineRule.door(status: 410, nil) == .failed
)
let dazOff = sources["HearthOffline.swift"] ?? ""
let dazPlay = body(of: "    func playerItem(", in: dazOff)
check(
    "offline: the hooks: Play, the control under it, the resolver, the filter as on a converted stream, the gate (DAZ)",
    read("Shared/Views/ItemView/Components/PlayButton.swift")
        .contains("provider.playbackIntent ?? hearthOffline.intent(provider.item.id)")
        && read("Shared/Views/ItemView/Components/ItemView+ActionBar.swift").contains("HearthOfflineControl(item: provider.item)")
        && read("Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift")
        .contains("try HearthOffline.shared.playerItem(intent, profile: profile, userSession: userSession)")
        && (sources["HearthFilter.swift"] ?? "").contains("transcodingURL != nil || item.url.isFileURL")
        && (sources["HearthGate.swift"] ?? "").contains("HearthOffline.shared.start()")
)
check(
    "offline: a film past its end never starts: the resolver's hook removes it and refuses the play (DAZ)",
    dazPlay.contains("HearthOfflineRule.expired(end:") && dazPlay.contains("drop(id, why: \"ended\")") && dazPlay.contains("throw ")
)
check(
    "offline: the films are left out of the device's backup; the copy comes in pieces by a background session (DAZ)",
    dazOff.contains("isExcludedFromBackup = true") && dazOff.contains("URLSessionConfiguration.background(withIdentifier:")
        && dazOff.contains("forHTTPHeaderField: \"Range\"")
)
let dazDebug = body(of: "enum HearthOfflineDebug", in: dazOff)
check(
    "offline: the Debug switches exist only in Debug (DAZ)",
    dazDebug.contains("#if DEBUG") && dazDebug.contains("static let full = false") && dazDebug.contains("static let endPast = false")
        && dazDebug.contains("static let slow: TimeInterval? = nil")
)
let dazBanned = ["jellyfin", "swiftfin", "server", "token", "transcode", "policy"]
check(
    "offline: no word on screen carries a barred word (DAZ)",
    !dazWords.contains { w in dazBanned.contains { w.lowercased().contains($0) } }
)

// MARK: - offline films: the timer and renew (order 2026-11-21-0902-DBB) [via Engineer]

let dbbWords = [
    HearthOfflineTimerWords.ranOut, HearthOfflineTimerWords.renew, HearthOfflineTimerWords.renewed(7),
    HearthOfflineTimerWords.renewFoot, HearthOfflineTimerWords.gone,
]
let dbbMissing = dbbWords.filter { !dazScript.contains("\"\($0)\"") }
check(
    "timer: every word of the timer and renew is the script's, in quotes (DBB)",
    dbbMissing.isEmpty && !dbbWords.contains { w in dazBanned.contains { w.lowercased().contains($0) } },
    dbbMissing.joined(separator: " | ")
)
let dbbT: Double = 1_795_000_000 // a moment in 2026-11
let dbbBoot = "boot-a"
check(
    "timer: the end is the start plus the days (2, 7, 30; anything else 7), a minute a day on the short clock (DBB)",
    HearthOfflineTimer.end(from: dbbT, days: 2) == dbbT + 2 * 86400 && HearthOfflineTimer.end(from: dbbT, days: 7) == dbbT + 7 * 86400
        && HearthOfflineTimer.end(from: dbbT, days: 30) == dbbT + 30 * 86400 && HearthOfflineTimer
        .end(from: dbbT, days: 5) == dbbT + 7 * 86400
        && HearthOfflineTimer.end(from: dbbT, days: 2, dayLength: HearthOfflineTimer.dayLength(short: true)) == dbbT + 120
        && HearthOfflineTimer.dayLength(short: false) == 86400
)
// kept at T with the running time at 1000; 100 s later the device's clock reads a week behind
let dbbKept = HearthOfflineClock(high: dbbT, running: 1000, boot: dbbBoot)
let dbbBackNow = HearthOfflineTimer.now(device: dbbT + 100 - 7 * 86400, kept: dbbKept, running: 1100, boot: dbbBoot)
let dbbEnd = HearthOfflineTimer.end(from: dbbT, days: 7)
var dbbCal = Calendar(identifier: .gregorian)
dbbCal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let dbbLeftBefore = HearthOfflineRule.timeLeft(
    end: Date(timeIntervalSince1970: dbbEnd),
    now: Date(timeIntervalSince1970: dbbT),
    calendar: dbbCal
)
let dbbLeftAfter = HearthOfflineRule.timeLeft(
    end: Date(timeIntervalSince1970: dbbEnd),
    now: Date(timeIntervalSince1970: dbbBackNow),
    calendar: dbbCal
)
// after a restart (another boot) the kept time is held, not carried, and still never lost
let dbbRestart = HearthOfflineTimer.now(device: dbbT - 86400, kept: dbbKept, running: 5, boot: "boot-b")
check(
    "timer: a clock set back a week adds no time; the kept time runs on by the device's running time (DBB)",
    dbbBackNow == dbbT + 100 && dbbEnd - dbbBackNow < dbbEnd - dbbT && dbbLeftBefore == "7 days left"
        && dbbLeftAfter == "7 days left" && dbbRestart == dbbT
        && HearthOfflineTimer.leave(end: dbbEnd, now: HearthOfflineTimer.now(
            device: dbbEnd - 86400,
            kept: dbbKept,
            running: 1000 + 7 * 86400,
            boot: dbbBoot
        ), playing: false) == .now,
    "\(dbbBackNow) \(dbbLeftBefore ?? "-") \(dbbLeftAfter ?? "-") \(dbbRestart)"
)
let dbbFwdNow = HearthOfflineTimer.now(device: dbbT + 8 * 86400, kept: dbbKept, running: 1100, boot: dbbBoot)
check(
    "timer: a clock set forward ends the film, and the kept time stays there once seen (DBB)",
    dbbFwdNow == dbbT + 8 * 86400 && HearthOfflineTimer.leave(end: dbbEnd, now: dbbFwdNow, playing: false) == .now
        && HearthOfflineTimer.raise(dbbKept, device: dbbT + 8 * 86400, running: 1100, boot: dbbBoot).high == dbbT + 8 * 86400
        && HearthOfflineTimer.leave(end: dbbEnd, now: dbbT + 100, playing: false) == .stays
)
let dbbHouse = HearthOfflineTimer.raise(dbbKept, device: dbbT + 100, running: 1100, boot: dbbBoot, house: dbbT + 3600)
check(
    "timer: the house's time raises the floor, and is carried on from there; an earlier house time lowers nothing (DBB)",
    dbbHouse.high == dbbT + 3600
        && HearthOfflineTimer.now(device: dbbT + 160, kept: dbbHouse, running: 1160, boot: dbbBoot) == dbbT + 3660
        && HearthOfflineTimer.raise(dbbKept, device: dbbT + 100, running: 1100, boot: dbbBoot, house: dbbT - 3600).high == dbbT + 100
        && HearthOfflineTimer.houseTime(["now": 1_795_000_000]) == 1_795_000_000 && HearthOfflineTimer.houseTime(["now": 5]) == nil
        && HearthOfflineTimer.houseTime(nil) == nil
)
check(
    "timer: a film playing at its end plays on and leaves when the player closes; one not playing leaves at once (DBB)",
    HearthOfflineTimer.leave(end: dbbEnd, now: dbbEnd + 1, playing: true) == .afterPlay
        && HearthOfflineTimer.leave(end: dbbEnd, now: dbbEnd, playing: false) == .now
        && HearthOfflineTimer.leave(end: dbbEnd, now: dbbEnd - 1, playing: true) == .stays
        && HearthOfflineTimer.leave(end: nil, now: dbbEnd, playing: false) == .stays
)
check(
    "timer: renew moves the end by the same length from now, the length picked at the download (DBB)",
    HearthOfflineTimer.renewed(now: dbbT + 500, days: 7) == dbbT + 500 + 7 * 86400
        && HearthOfflineTimer.renewed(now: dbbT + 500, days: 2) == dbbT + 500 + 2 * 86400
        && HearthOfflineTimer.renewed(now: dbbT + 500, days: 30, dayLength: 60) == dbbT + 500 + 1800
        && HearthOfflineRule.timeLeft(
            end: Date(timeIntervalSince1970: HearthOfflineTimer.renewed(now: dbbT, days: 7)),
            now: Date(timeIntervalSince1970: dbbT),
            calendar: dbbCal
        ) == "7 days left"
        && HearthOfflineTimerWords.renewed(7) == "Renewed. 7 days left."
)
// the short clock: a 2 day film read through its two minutes counts down in line 36's words
let dbbNoon = dbbCal.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 12, minute: 0))!.timeIntervalSince1970
let dbbShort: [String] = [0.0, 30, 70, 80, 100, 117, 119.9, 120].map { s in
    let w = HearthOfflineTimer.wordsClock(end: dbbNoon + 120, now: dbbNoon + s, days: 2, dayLength: 60)
    return HearthOfflineRule
        .timeLeft(end: Date(timeIntervalSince1970: w.end), now: Date(timeIntervalSince1970: w.now), calendar: dbbCal) ?? "-"
}

let dbbSame = HearthOfflineTimer.wordsClock(end: dbbT + 50, now: dbbT, days: 7)
check(
    "timer: on the short clock the words count down as if each minute were a day: days, hours, then Leaves today at one time (DBB)",
    dbbShort[0] == "2 days left" && dbbShort[1] == "2 days left" && dbbShort[2] == "20 hours left"
        && dbbShort[3] == "16 hours left" && dbbShort[4] == "Leaves today at 12:00 PM" && dbbShort[5] == "Leaves today at 12:00 PM"
        && dbbShort[6] == "Leaves today at 12:00 PM" && dbbShort[7] == "-" && dbbSame.end == dbbT + 50 && dbbSame.now == dbbT,
    dbbShort.joined(separator: " | ")
)
check(
    "timer: iOS's background time is asked for at the next end still to come, on the device's clock (DBB)",
    HearthOfflineTimer.wake(ends: [dbbT + 900, dbbT + 300, dbbT - 5], now: dbbT, device: dbbT - 86400) == dbbT - 86400 + 300
        && HearthOfflineTimer.wake(ends: [], now: dbbT, device: dbbT) == nil
        && HearthOfflineTimer.wake(ends: [dbbT - 5], now: dbbT, device: dbbT) == dbbT
)
check(
    "renew: shown only while the house answers, on a film on the device still on its shelf; the foot line out of reach (DBB)",
    HearthOfflineTimer.renewShown(reachable: true, onDevice: true, gone: false)
        && !HearthOfflineTimer.renewShown(reachable: false, onDevice: true, gone: false)
        && !HearthOfflineTimer.renewShown(reachable: true, onDevice: true, gone: true)
        && !HearthOfflineTimer.renewShown(reachable: true, onDevice: false, gone: false)
        && HearthOfflineTimer.footShown(reachable: false, films: 1) && !HearthOfflineTimer.footShown(reachable: true, films: 1)
        && !HearthOfflineTimer.footShown(reachable: false, films: 0)
)
check(
    "renew: the answer read only whole; gone from the shelf only on a 404 for a film the pill shows; no answer changes nothing (DBB)",
    HearthOfflineTimer.renewAnswer(["pass": "u=a&e=1&s=b", "end": 10, "now": 5, "days": 2])
        == .init(end: 10, now: 5, days: 2, pass: "u=a&e=1&s=b")
        && HearthOfflineTimer.renewAnswer(["end": 10, "now": 5]) == nil
        && HearthOfflineTimer.gone(status: 404, shows: true, was: false) && !HearthOfflineTimer.gone(status: 404, shows: false, was: false)
        && !HearthOfflineTimer.gone(status: 200, shows: true, was: true) && HearthOfflineTimer.gone(status: 0, shows: true, was: true)
        && !HearthOfflineTimer.gone(status: 503, shows: true, was: false)
)
check(
    "renew: a film on the device gone from the shelf opens its kept page and plays from the list; out of reach as before (DBB, step 180)",
    HearthOfflineTimer.keptPage(reachable: false, named: true, goneOnDevice: false)
        && HearthOfflineTimer.keptPage(reachable: true, named: true, goneOnDevice: true)
        && !HearthOfflineTimer.keptPage(reachable: true, named: true, goneOnDevice: false)
        && !HearthOfflineTimer.keptPage(reachable: false, named: false, goneOnDevice: true)
        && (sources["HearthShelf.swift"] ?? "").contains("goneOnDevice: HearthOffline.shared.gone(item.id)")
)
check(
    "timer: line 37's line is kept once per title until the list closes (DBB)",
    HearthOfflineTimer.ranOut([], adding: "A") == ["A"] && HearthOfflineTimer.ranOut(["A"], adding: "A") == ["A"]
        && HearthOfflineTimer.ranOut(["A"], adding: "B") == ["A", "B"]
)
let dbbOff = sources["HearthOffline.swift"] ?? ""
let dbbViews = sources["HearthOfflineViews.swift"] ?? ""
let dbbSweep = body(of: "    func sweep() {", in: dbbOff)
let dbbTick = body(of: "    private func tick() async {", in: dbbOff)
let dbbRenew = body(of: "    func renew(_ id: String) {", in: dbbOff)
let dbbPlist = read("Swiftfin/Resources/Info.plist")
check(
    "timer: the hooks: the sweep on the timer's clock at every open, every tick and before any Play, and after a play; iOS's background time registered at launch (DBB)",
    dbbSweep.contains("HearthOfflineTimer.leave(") && dbbSweep.contains("timerNow()") && dbbTick.contains("sweep()")
        && dbbTick.contains("raiseClock()") && body(of: "    func playerItem(", in: dbbOff).contains("now: timerNow()")
        && body(of: "    func playable(", in: dbbOff).contains("now: timerNow()")
        && (sources["HearthPlay.swift"] ?? "").contains("HearthOffline.shared.sweep()")
        && read("Swiftfin/App/SwiftfinApp.swift").contains("HearthOfflineWake.register()")
        && dbbPlist.contains("<string>$(HW_BUNDLE_ID).offline.end</string>") && dbbPlist.contains("<string>fetch</string>")
        && dbbOff.contains("BGAppRefreshTaskRequest(identifier:")
)
check(
    "renew: one ask to the house's renew route; the end from now on the timer's clock; the kept filter replaced; the house's time raised (DBB)",
    dbbRenew.contains("\"media/offline/renew\"") && dbbRenew.contains("endFromNow(days: now.days)")
        && dbbRenew.contains("keepFilter(id, fd)") && dbbRenew.contains("raiseClock(house: a.now)")
        && dbbRenew.contains("HearthOfflineTimerWords.renewed(now.days)")
)
check(
    "timer: the list shows line 37's line where the row was and lets it go when closed; Renew on the page and the row (DBB)",
    dbbViews.contains("ranOutRow(") && dbbViews.contains("offline.ranOutSeen()")
        && dbbViews.contains("UIApplication.didEnterBackgroundNotification") && dbbViews.contains("HearthOfflineRenewButton(id: id)")
        && dbbViews.contains("HearthOfflineRenewButton(id: r.item, onRow: true)") && dbbViews.contains("HearthOfflineTimerWords.gone")
        && dbbViews.contains("HearthOfflineTimerWords.renewFoot")
        && body(of: "    private func drop(", in: dbbOff).contains("HearthOfflineTimer.ranOut(")
)
let dbbDebug = body(of: "enum HearthOfflineDebug", in: dbbOff)
check(
    "timer: the walk's short clock, clock set back and list aid exist only in Debug (DBB)",
    dbbDebug.contains("static let shortMinute = false") && dbbDebug.contains("static let shortAt: Double? = nil")
        && dbbDebug.contains("static let clockBack: Double = 0") && dbbDebug.contains("static let openList = false")
        && dbbDebug.contains("#if DEBUG")
)

// MARK: - offline films: the list, its sizes, its total and take off (order 2026-11-21-0902-DBD) [via Engineer]

typealias DBDList = HearthOfflineList
check(
    "list: the row \"Downloads\" in Media on every profile that is not pinned; a pinned profile never, and no second line (DBD)",
    DBDList.rowShown(pinned: false, films: 0) && DBDList.rowShown(pinned: false, films: 2)
        && !DBDList.rowShown(pinned: true, films: 0) && !DBDList.rowShown(pinned: true, films: 1)
        && !DBDList.rowShown(pinned: nil, films: 0) && DBDList.rowShown(pinned: nil, films: 1)
        && DBDList.exceptShown(pinned: false, films: 1) && DBDList.exceptShown(pinned: nil, films: 1)
        && !DBDList.exceptShown(pinned: true, films: 1) && !DBDList.exceptShown(pinned: false, films: 0)
)
check(
    "list: the total is the rows' sizes added, as they read (\"2 films, 5.1 GB\", \"1 film, 2.8 GB\"); no total with no film (DBD)",
    DBDList.total([2_800_000_000, 2_300_000_000]) == "2 films, 5.1 GB"
        && DBDList.total([2_800_000_000]) == "1 film, 2.8 GB"
        && DBDList.total([51_000_000, 2_500_000]) == "2 films, 0.2 GB" // the walk's two small films: 0.1 GB each
        && DBDList.total([2_849_000_000, 2_349_000_000]) == "2 films, 5.1 GB" // the rows read 2.8 and 2.3 (the bytes' sum rounds to 5.2)
        && DBDList.total([]) == nil
)
check(
    "list: a row's size reads as the timer's and the control's own rounding (HearthOfflineRule.gb), at least 0.1 GB (DBD)",
    [Int64(0), 1, 49_999_999, 50_000_000, 2_500_000, 51_000_000, 2_849_999_999, 10_000_000_000]
        .allSatisfy { DBDList.gb(tenths: DBDList.tenths($0)) == HearthOfflineRule.gb($0) }
)
check(
    "take off: line 42's three-second line is the film's own size (\"Removed. 2.8 GB freed.\") (DBD)",
    DBDList.removed(2_800_000_000) == "Removed. 2.8 GB freed." && DBDList.removed(51_000_000) == "Removed. 0.1 GB freed."
)
check(
    "take off: the row's actions as the render draws them: Renew at the left while offered, Remove download always (DBD)",
    DBDList.actions(renew: true) == ["Renew", "Remove download"] && DBDList.actions(renew: false) == ["Remove download"]
)
// steps 182 to 185: both films downloaded Unfiltered; the pill to Up to PG; nothing connected; back to Unfiltered
let dbdTrip0: String? = nil
let dbdTest0: String? = nil
let dbdTrip1 = DBDList.houseLevel(was: dbdTrip0, kept: "unfiltered", status: 200, pill: "family-pg")
let dbdTest1 = DBDList.houseLevel(was: dbdTest0, kept: "unfiltered", status: 404, pill: "family-pg")
check(
    "list: with the house in reach its answer rules: in Family the film it shows is listed, the one above the level is not (steps 182, 183) (DBD)",
    DBDList.listed(kept: "unfiltered", houseLevel: nil, pill: "unfiltered")
        && dbdTrip1 == "family-pg" && dbdTest1 == nil
        && DBDList.listed(kept: "unfiltered", houseLevel: dbdTrip1, pill: "family-pg")
        && !DBDList.listed(kept: "unfiltered", houseLevel: dbdTest1, pill: "family-pg")
        // before the house answers in Family nothing above the download's level shows, not even for a moment
        && !DBDList.listed(kept: "unfiltered", houseLevel: nil, pill: "family-pg")
)
check(
    "list: with nothing connected the kept levels rule, so the list is as it was (step 184); back in Unfiltered both show (step 185) (DBD)",
    DBDList.listed(kept: "unfiltered", houseLevel: dbdTrip1, pill: "family-pg")
        && !DBDList.listed(kept: "unfiltered", houseLevel: dbdTest1, pill: "family-pg")
        && DBDList.listed(kept: "unfiltered", houseLevel: dbdTrip1, pill: "unfiltered")
        && DBDList.listed(kept: "unfiltered", houseLevel: dbdTest1, pill: "unfiltered")
        && !DBDList.listed(kept: "unfiltered", houseLevel: dbdTrip1, pill: "family-g") // allowed at PG, not at G
)
check(
    "list: the house's later answers: a lower allowance kept, one taken back, a film gone from the shelf left to DBB, no answer changes nothing (DBD)",
    DBDList.houseLevel(was: "family-g", kept: "unfiltered", status: 200, pill: "family-pg") == "family-g"
        && DBDList.houseLevel(was: "family-pg", kept: "unfiltered", status: 200, pill: "family-g") == "family-g"
        && DBDList.houseLevel(was: "family-pg", kept: "unfiltered", status: 404, pill: "family-pg") == nil
        && DBDList.houseLevel(was: "family-pg", kept: "family-pg", status: 404, pill: "family-pg") == "family-pg"
        && DBDList.houseLevel(was: "family-pg", kept: "unfiltered", status: 404, pill: "family-g") == "family-pg"
        && DBDList.houseLevel(was: "family-pg", kept: "unfiltered", status: 0, pill: "family-g") == "family-pg"
        && DBDList.houseLevel(was: "family-pg", kept: "unfiltered", status: 500, pill: "unfiltered") == "family-pg"
        && DBDList.houseLevel(was: nil, kept: "unfiltered", status: 200, pill: nil) == nil
)
let dbdWords = [HearthOfflineWords.listTitle, HearthOfflineWords.remove, HearthOfflineWords.listEmpty, DBDList.removed(2_800_000_000)]
check(
    "list: every word of the list and take off is the script's, in quotes (DBD)",
    dbdWords.allSatisfy { dazScript.contains("\"\($0)\"") } && dazScript.contains("\"2 films, 5.1 GB\"")
        && dazScript.contains("\"1 film, 2.8 GB\""),
    dbdWords.filter { !dazScript.contains("\"\($0)\"") }.joined(separator: " | ")
)
let dbdOff = sources["HearthOffline.swift"] ?? ""
let dbdViews = sources["HearthOfflineViews.swift"] ?? ""
let dbdUVL = read("Shared/Objects/Libraries/UserViewLibrary.swift")
let dbdRow = sources["HearthOfflineList.swift"] ?? ""
check(
    "list: the row \"Downloads\" is upstream Media's last row, after Movies, Shows and Live TV, routed to the list (DBD)",
    dbdUVL.contains(".appending(.hearthDownloads, if: HearthDownloadsRow.shown)")
        && dbdUVL.contains(".hearthLiveLast { $0.value.collectionType == .livetv }")
        && dbdUVL.contains("router.route(to: HearthDownloadsRow.route, in: namespace)")
        && dbdRow.contains("HearthOfflineList.rowShown(") && dbdRow.contains("HearthDownloadsPage()")
)
check(
    "list: sizes read from the films' files on the device, the total their sum, take off's line the file's size read before it goes (DBD)",
    dbdOff.contains("attributesOfItem(atPath: film(id).path)[.size]")
        && dbdViews.contains("HearthOffline.fileBytes($0.item)") && dbdViews.contains("HearthOfflineList.total(sizes)")
        && dbdViews.contains("HearthOffline.fileBytes(r.item)")
        && body(of: "    func remove(", in: dbdOff).contains("Self.fileBytes(id)")
        && body(of: "    func remove(", in: dbdOff).contains("drop(id, why: \"off\")")
)
check(
    "take off: \"Remove download\" on every row of the list; the house told by drop's release, now or at its next answer (DBD)",
    dbdViews.contains("offline.remove(r.item)") && dbdViews.contains("\"hw.offline.remove\"")
        && dbdViews.contains("HearthOfflineRenewButton(id: r.item, onRow: true)")
        && body(of: "    private func drop(", in: dbdOff).contains("pending.append(p)")
        && body(of: "    func houseAnswered(", in: dbdOff).contains("release(p)")
)
check(
    "list: the house's answer as the person keeps the film's level; a film the pill does not allow has no Play from the device and no kept page (DBD)",
    body(of: "    func askShelf(", in: dbdOff).contains("HearthOfflineList.houseLevel(")
        && body(of: "    func shown(", in: dbdOff).contains("HearthOfflineList.listed(")
        && body(of: "    func playsFromDevice(", in: dbdOff).contains("!hiddenOnDevice(id)")
        && (sources["HearthShelf.swift"] ?? "").contains("named: item.name != nil && !HearthOffline.shared.hiddenOnDevice(item.id)")
)
check(
    "list: nothing of it on a pinned profile: no list, no second line; the walk's pinned ask exists only in Debug (DBD)",
    dbdViews.contains("let films = sw.reading?.pinned == true ? [] : offline.shown(pill: reach.mode)")
        && dbdViews.contains("HearthOfflineList.exceptShown(pinned: sw.reading?.pinned, films: n)")
        && body(of: "enum HearthOfflineDebug", in: dbdOff).contains("static let askPinned = false")
        && dbdOff.contains("arguments.contains(\"-hwOfflineAskPinned\")")
)

// MARK: - a copy older than the rows, and a place told from the device (order 2026-11-22-0639-DKB) [via Engineer]

let dkbOff = read("Hearth/App/HearthOffline.swift")
let dkbViews = read("Hearth/App/HearthOfflineViews.swift")
check(
    "offline: a copy is older than the rows only when the rows moved here after its filter came (DKB)",
    HearthOfflineRule.olderThanRows(cleaned: 100, moved: 200) && !HearthOfflineRule.olderThanRows(cleaned: 300, moved: 200)
        && !HearthOfflineRule.olderThanRows(cleaned: 100, moved: 0)
)
let dkbLine = HearthOfflineWords.cleanedOn(Date(timeIntervalSince1970: 1_795_356_000))
check(
    "offline: the dated line reads plainly, a date and nothing of what is in the film, no dash (DKB)",
    dkbLine == "Plays as it was cleaned on November 22. Open Watch near the house to bring it up to date."
        && !dkbLine.contains("\u{2014}") && !dkbLine.contains("\u{2013}"),
    dkbLine
)
check(
    "offline: a row or word moved cleans every film on the device before the page draws the answer; each shelf ask too (DKB)",
    read("Hearth/App/Filter/HearthFiltersPage.swift").contains("await HearthOffline.shared.rowsMoved()")
        && read("Hearth/App/Filter/HearthWordsPage.swift").contains("await HearthOffline.shared.rowsMoved()")
        && dkbOff.contains("await refreshFilters(why: \"shelf\")")
        && dkbOff.contains("_ = await HearthFilter.shared.ask(id)")
)
check(
    "offline: the dated line on the film's page and on its row in Downloads (DKB)",
    dkbViews.contains("offline.cleanedLine(id)") && dkbViews.contains("offline.cleanedLine(r.item.id)")
)
check(
    "offline: a place told from the device is not played, so Continue watching holds it (step 173, DKB)",
    dkbOff.contains("UpdateUserItemDataDto(isPlayed: false, lastPlayedDate: Date(), playbackPositionTicks: ticks)")
)
check(
    "offline: the walk's stale copy switch exists only in Debug (DKB)",
    body(of: "enum HearthOfflineDebug", in: dkbOff).contains("static let staleFilter = false")
        && dkbOff.contains("arguments.contains(\"-hwOfflineStaleFilter\")")
)

// MARK: - Order DHA: the guide as a list on the phone (USER-SCRIPT.md Job 10, section 4 line 33, section 5e group U) [via Archiver]

let dhaTZ = TimeZone(identifier: "America/Los_Angeles")!
func dhaAt(_ h: Int, _ m: Int) -> Date {
    var c = DateComponents()
    c.year = 2026
    c.month = 11
    c.day = 22
    c.hour = h
    c.minute = m
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = dhaTZ
    return cal.date(from: c)!
}

func dhaP(_ t: String, _ e: String?, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int) -> HearthGuideProgramme {
    HearthGuideProgramme(title: t, episode: e, start: dhaAt(h1, m1), end: dhaAt(h2, m2))
}

let dhaGuide = read("Hearth/App/HearthGuide.swift")
let dhaLive = read("Hearth/App/HearthLive.swift")

check(
    "guide: the script's words, letter for letter (line 33: the two lines, the no-guide words, nothing listed yet) (DHA)",
    script.contains("\"\(HearthGuideWords.noGuide)\"") && script.contains("\"\(HearthGuideWords.nothingNext)\"")
        && script.contains("\"\(HearthGuideWords.now("<the programme>", until: "7:30 PM"))\"")
        && script.contains("\"\(HearthGuideWords.next("<the programme>", at: "7:30 PM"))\"")
)
check(
    "guide: a time reads 7:30 PM by the device's own clock (DHA)",
    HearthGuideRule.clock(dhaAt(19, 30), timeZone: dhaTZ) == "7:30 PM" && HearthGuideRule.clock(dhaAt(0, 5), timeZone: dhaTZ) == "12:05 AM"
        && HearthGuideRule.clock(dhaAt(12, 0), timeZone: dhaTZ) == "12:00 PM"
)
check(
    "guide: a row with a listing reads Now with its end and Next with its start (step 194, DHA)",
    HearthGuideRule.lines([dhaP("B", nil, 19, 30, 20, 0), dhaP("A", nil, 19, 0, 19, 30)], now: dhaAt(19, 12), timeZone: dhaTZ)
        == .lines(now: "Now: A, until 7:30 PM", next: "Next: B, 7:30 PM")
)
check(
    "guide: a channel with no listing reads the no-guide words, and keeps its row (step 197, DHA)",
    HearthGuideRule.lines([], now: dhaAt(19, 12), timeZone: dhaTZ) == .noGuide && HearthGuideLines.noGuide
        .texts == [HearthGuideWords.noGuide]
)
check(
    "guide: a listing run out reads the no-guide words, never an old listing (line 33, DHA)",
    HearthGuideRule.lines([dhaP("A", nil, 18, 0, 19, 0)], now: dhaAt(19, 0), timeZone: dhaTZ) == .noGuide
        && HearthGuideRule.lines([dhaP("A", nil, 18, 0, 19, 0)], now: dhaAt(19, 1), timeZone: dhaTZ) == .noGuide
)
check(
    "guide: nothing on now (a gap before a later programme) reads the no-guide words (DHA)",
    HearthGuideRule.lines([dhaP("A", nil, 20, 0, 21, 0)], now: dhaAt(19, 12), timeZone: dhaTZ) == .noGuide
)
check(
    "guide: a short listing reads Next: nothing listed yet. (step 198, DHA)",
    HearthGuideRule.lines([dhaP("A", nil, 19, 0, 19, 30)], now: dhaAt(19, 12), timeZone: dhaTZ)
        == .lines(now: "Now: A, until 7:30 PM", next: HearthGuideWords.nothingNext)
)
check(
    "guide: a channel of one series reads the episode's name where it has one, the title where not (step 199, DHA)",
    HearthGuideRule.lines([dhaP("S", "Ep one", 19, 0, 19, 30), dhaP("S", nil, 19, 30, 20, 0)], now: dhaAt(19, 12), timeZone: dhaTZ)
        == .lines(now: "Now: Ep one, until 7:30 PM", next: "Next: S, 7:30 PM")
)
check(
    "guide: a channel of many titles reads each programme's title, never its episode's name (DHA)",
    HearthGuideRule.lines([dhaP("S", "Ep one", 19, 0, 19, 30), dhaP("T", "Ep two", 19, 30, 20, 0)], now: dhaAt(19, 12), timeZone: dhaTZ)
        == .lines(now: "Now: S, until 7:30 PM", next: "Next: T, 7:30 PM")
        && !HearthGuideRule.oneSeries([dhaP("S", "Ep one", 19, 0, 19, 30)])
)
check(
    "guide: the list follows the clock: past a programme's end the Next line's programme reads Now (step 200, DHA)",
    HearthGuideRule.lines([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 0)], now: dhaAt(19, 30), timeZone: dhaTZ)
        == .lines(now: "Now: B, until 8:00 PM", next: HearthGuideWords.nothingNext)
        && HearthGuideRule.tickSeconds <= 30
)
check(
    "guide: twelve hours ahead at most (guide plan assumption 5, DHA)",
    HearthGuideRule.hoursAhead == 12 * 3600 && dhaGuide.contains("addingTimeInterval(HearthGuideRule.hoursAhead)")
        && dhaGuide.contains("parameters.minEndDate = started")
)
check(
    "guide: drawn only for a person the house says is Unfiltered, never pinned, never before an answer (line 29, DHA)",
    HearthGuideRule.shown(family: false, pinned: false) && !HearthGuideRule.shown(family: true, pinned: false)
        && !HearthGuideRule.shown(family: false, pinned: true) && !HearthGuideRule.shown(family: nil, pinned: nil)
)
check(
    "guide: in Family mode the list closes to line 29's sentence and lets go of every listing (step 203, DHA)",
    dhaGuide.contains("Text(HearthLiveWords.familyLink)") && dhaGuide.contains(".onAppear { guide.forget() }")
)
check(
    "guide: nothing of it is kept on the device: memory only, an ephemeral session, no defaults or files (line 33, DHA)",
    dhaGuide.contains("URLSessionConfiguration.ephemeral") && !dhaGuide.contains("UserDefaults") && !dhaGuide.contains("FileManager")
        && !dhaGuide.contains(".write(") && !dhaGuide.contains("StoredValues") && !dhaGuide.contains("Defaults[")
)
check(
    "guide: the house alone, by the fork's own programme request, asked as Live TV opens for each page (DHA)",
    dhaGuide.contains("Paths.getLiveTvPrograms(parameters: parameters)") && dhaLive.contains("await HearthGuide.shared.load(")
        && dhaLive.contains("replacing: pageState.pageOffset == 0")
)
check(
    "guide: the channels carry no programme of their own; hearted first, then by name, as before (DHA)",
    dhaLive.contains("parameters.isAddCurrentProgram = false") && dhaLive.contains("parameters.enableFavoriteSorting = true")
        && dhaLive.contains("parameters.sortBy = [.sortName]")
)
check(
    "guide: a tap anywhere on a row plays the channel, with no page or card first (step 196, DHA)",
    dhaGuide.contains(".onTapGesture(perform: tap)") && dhaGuide.contains("playMedia(intent: PlaybackIntent(item: item))")
        && dhaLive.contains("HearthLiveGuideList(viewModel: viewModel")
)
check(
    "guide: a hearted channel's logo carries the heart (render guide-list-1, DHA)",
    dhaGuide.contains("item?.userData?.isFavorite == true") && dhaGuide.contains("Image(systemName: \"heart.fill\")")
)
check(
    "guide: search finds channels and never a programme (step 201, DHA)",
    !read("Shared/ViewModels/ContentGroupViewModel/SearchContentGroupProvider.swift").contains(".liveTvProgram,")
)
check(
    "guide: a channel's page reads its Now and Next lines or the no-guide words, no row of programmes (step 151, DHA)",
    read("Shared/Views/ItemContentGroupView/ItemContentGroupProvider.swift").contains("HearthGuidePageGroup(channelID: item.id)")
        && !read("Shared/Views/ItemContentGroupView/ItemContentGroupProvider.swift").contains("ChannelScheduleLibrary(channel: item)")
)
check(
    "guide: the word Record is on no screen: the player's Record buttons are never drawn (step 202, DHA)",
    !HearthGuideRecord.shown
        && read("Shared/Objects/MediaPlayerManager/Supplements/MediaInfoSupplement.swift")
        .components(separatedBy: "item.canBeRecorded, HearthGuideRecord.shown")
        .count == 3
)
check(
    "guide: the Debug line carries counts and times only (DHA)",
    dhaGuide.contains("HWLIVE guide ask channels=") && !dhaGuide.contains("title=")
)

// MARK: - Order DQC: a stop time set from the pill and moved earlier (USER-SCRIPT.md Job 12, section 4 lines 43 to 48 and

// 54, section 5g group W) [via Alfred seat]

let dqcTZ = TimeZone(identifier: "America/Los_Angeles")!
func dqcAt(_ d: Int, _ h: Int, _ m: Int, _ s: Int = 0) -> TimeInterval {
    var c = DateComponents()
    c.year = 2026
    c.month = 11
    c.day = d
    c.hour = h
    c.minute = m
    c.second = s
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = dqcTZ
    return cal.date(from: c)!.timeIntervalSince1970
}

let dqcStop = read("Hearth/App/HearthStop.swift")
let dqcSwitch = read("Hearth/App/HearthSwitch.swift")
let dqcNow = dqcAt(22, 19, 30) // 7:30 PM
func dqcLines(_ family: Bool, _ pinned: Bool, _ s: HearthStopRule.Standing?, _ now: TimeInterval = dqcNow) -> [String] {
    HearthStopRule.lines(family: family, pinned: pinned, standing: s, houseNow: now, timeZone: dqcTZ).map(\.words)
}

check(
    "stop: the script's words, letter for letter (lines 43 to 48 and 54) (DQC)",
    [
        HearthStopWords.head,
        HearthStopWords.pick,
        HearthStopWords.none,
        HearthStopWords.set,
        HearthStopWords.rule,
        HearthStopWords.levelFirst,
        HearthStopWords.takeOff,
        HearthStopWords.more,
        HearthStopWords.staysToo,
        HearthStopWords.pinnedOut,
        HearthStopWords.stops("8:30 PM"),
        HearthStopWords.stopped("8:30 PM")
    ]
        .allSatisfy { script.contains("\"\($0)\"") }
        && HearthStopRule.lengths.allSatisfy { script.contains("\"\($0.words)\"") }
)
check(
    "stop: the four lengths in the script's order, 30, 60, 90 and 120 minutes (line 44) (DQC)",
    HearthStopRule.lengths.map(\.words) == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours"]
        && HearthStopRule.lengths.map(\.minutes) == [30, 60, 90, 120]
)
check(
    "stop: with none standing, the five lines in order and no sixth (step 225, DQC)",
    dqcLines(true, false, nil) == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"]
)
check(
    "stop: the time beside a length is that length on from now, to the minute: 1 hour at 7:30 PM reads 8:30 PM (step 225, DQC)",
    HearthStopRule.clock(HearthStopRule.at(minutes: 60, houseNow: dqcNow + 42), timeZone: dqcTZ) == "8:30 PM"
        && HearthStopRule.clock(HearthStopRule.at(minutes: 30, houseNow: dqcAt(22, 23, 45)), timeZone: dqcTZ) == "12:15 AM"
        && HearthStopRule.clock(dqcAt(22, 12, 5), timeZone: dqcTZ) == "12:05 PM"
)
check(
    "stop: a length past the next 05:00 is not listed; one that ends at exactly 05:00 is (line 44, DQC)",
    dqcLines(true, false, nil, dqcAt(23, 3, 30)) == ["30 minutes", "1 hour", "1 hour 30 minutes", "Pick a time"]
        && dqcLines(true, false, nil, dqcAt(23, 4, 45)) == ["Pick a time"]
        && HearthStopRule.nextFive(dqcAt(23, 5, 0), timeZone: dqcTZ) == dqcAt(24, 5, 0)
        && HearthStopRule.nextFive(dqcNow, timeZone: dqcTZ) == dqcAt(23, 5, 0)
)
let dqcS = HearthStopRule.Standing(at: dqcAt(22, 20, 30), ends: dqcAt(23, 5, 0))
check(
    "stop: with one standing, the same five lines and a sixth, No stop time, and the sentence under them (step 228, DQC)",
    dqcLines(true, false, dqcS) == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time", "No stop time"]
        && HearthStopRule.under(family: true, pinned: false, standing: dqcS) == HearthStopWords.rule
        && HearthStopRule.under(family: true, pinned: false, standing: nil) == nil
        && HearthStopRule.head(dqcS, houseNow: dqcNow, timeZone: dqcTZ) == "Stops at 8:30 PM"
        && HearthStopRule.head(nil, houseNow: dqcNow, timeZone: dqcTZ) == "Stop time"
)
check(
    "stop: none standing is a set, a sooner time is earlier, a later one later, No stop time a lift (lines 44 and 45, DQC)",
    HearthStopRule.move(to: dqcAt(22, 21, 0), standing: nil) == .set
        && HearthStopRule.move(to: dqcAt(22, 20, 0), standing: dqcS) == .earlier
        && HearthStopRule.move(to: dqcAt(22, 21, 0), standing: dqcS) == .later
        && HearthStopRule.move(to: nil, standing: dqcS) == .lift
        && HearthStopRule.move(to: dqcS.at, standing: dqcS) == .same
)
check(
    "stop: set and earlier are sent with nothing asked and no PIN; later and lift only from the PIN pad (DQC, DQE)",
    HearthStopRule.sends(.set) && HearthStopRule.sends(.earlier) && !HearthStopRule.sends(.later) && !HearthStopRule.sends(.lift)
        && !dqcStop.contains("pin:") && !dqcStop.contains("\"pin\"")
        && (HearthStopRule.body(at: dqcS.at)["at"] as? Int) == Int(dqcS.at) && HearthStopRule.body(at: dqcS.at).count == 1
)
check(
    "stop: the pill's second part reads Stops at, Stopped at once the time has come, nothing with none, in Unfiltered, or after its 05:00 (line 43, DQC)",
    HearthStopRule.pillPart(dqcS, houseNow: dqcNow, timeZone: dqcTZ) == "Stops at 8:30 PM"
        && HearthStopRule.pillPart(dqcS, houseNow: dqcAt(22, 20, 30), timeZone: dqcTZ) == "Stopped at 8:30 PM"
        && HearthStopRule.pillPart(nil, houseNow: dqcNow, timeZone: dqcTZ) == nil
        && HearthStopRule.standing(family: false, stopAt: Int(dqcS.at), stopEnds: Int(dqcAt(23, 5, 0)), houseNow: dqcNow) == nil
        && HearthStopRule.standing(family: true, stopAt: Int(dqcS.at), stopEnds: Int(dqcAt(23, 5, 0)), houseNow: dqcAt(23, 5, 0)) == nil
        && HearthStopRule.standing(family: true, stopAt: Int(dqcS.at), stopEnds: Int(dqcAt(23, 5, 0)), houseNow: dqcNow) == dqcS
)
check(
    "stop: the pill keeps its own words as its label, the stop part beside them as its value (steps 18 and 226, DQC)",
    dqcSwitch.contains(".accessibilityLabel(r.pill)") && dqcSwitch.contains("HearthStopPillPart(reading: r)")
        && dqcSwitch.contains(".accessibilityValue(HearthStopRule.pillPart(r.stop, houseNow: HearthStopClock.houseNow) ?? \"\")")
)
check(
    "stop: a pinned profile with none standing: the five choices and To take one off again, ask Mom or Dad. (step 231, DQC)",
    dqcLines(true, true, nil) == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"]
        && HearthStopRule.under(family: true, pinned: true, standing: nil) == HearthStopWords.takeOff
)
check(
    "stop: a pinned profile with one standing: only what ends before it, no No stop time, and For more time, ask Mom or Dad. (step 232, DQC)",
    dqcLines(true, true, dqcS) == ["30 minutes", "Pick a time"]
        && dqcLines(true, true, HearthStopRule.Standing(at: dqcNow + 20 * 60, ends: nil)).isEmpty == false
        && !dqcLines(true, true, HearthStopRule.Standing(at: dqcNow + 20 * 60, ends: nil)).contains("30 minutes")
        && HearthStopRule.under(family: true, pinned: true, standing: dqcS) == HearthStopWords.more
)
check(
    "stop: a pinned profile once the time has come: no choice, For more time, ask Mom or Dad. (line 48, DQC)",
    dqcLines(true, true, dqcS, dqcAt(22, 20, 31)).isEmpty
        && HearthStopRule.under(family: true, pinned: true, standing: dqcS) == HearthStopWords.more
)
check(
    "stop: Pick a time's clock runs from the next minute to the next 05:00; on a pinned profile it ends before the one standing (step 230, DQC)",
    HearthStopRule.pickRange(pinned: false, standing: nil, houseNow: dqcNow + 20, timeZone: dqcTZ) == dqcAt(22, 19, 31) ... dqcAt(23, 5, 0)
        && HearthStopRule.pickRange(pinned: true, standing: dqcS, houseNow: dqcNow, timeZone: dqcTZ) == dqcAt(22, 19, 31) ... dqcAt(
            22,
            20,
            29
        )
        && HearthStopRule.pickRange(pinned: false, standing: dqcS, houseNow: dqcNow, timeZone: dqcTZ)?.upperBound == dqcAt(23, 5, 0)
        && HearthStopRule.picked(dqcAt(22, 19, 40, 37)) == dqcAt(22, 19, 40)
)
check(
    "stop: in Unfiltered, and before a house PIN, no choice and Pick a level first. (line 44, step 259, DQC)",
    dqcLines(false, false, nil).isEmpty && HearthStopRule.under(family: false, pinned: false, standing: nil) == HearthStopWords.levelFirst
)
check(
    "stop: the house's clock, not the device's: a device ten minutes wrong holds the house's time left to the minute (DQC)",
    {
        let house = dqcNow
        let device = house + 600
        let off = HearthStopRule.offset(houseNow: Int(house), deviceNow: device)
        let later = HearthStopRule.houseNow(deviceNow: device + 125, offset: off)
        return off == -600 && later == house + 125
            && HearthStopRule.minutesLeft(dqcS, houseNow: later) == 58
            && HearthStopRule.minutesLeft(dqcS, houseNow: dqcAt(22, 20, 29, 59)) == 1
            && HearthStopRule.minutesLeft(dqcS, houseNow: dqcAt(22, 20, 30)) == 0
    }()
)
check(
    "stop: every read of the switch takes the house's clock and the stop time; the read rhythm is the switch's own (on open, 30 s, return) (DQC)",
    dqcSwitch.contains("HearthStopClock.took(houseNow: r.houseNow)") && dqcSwitch
        .contains("stopAt: (o[\"stop_at\"] as? NSNumber)?.intValue")
        && dqcSwitch.contains("houseNow: (o[\"now\"] as? NSNumber)?.intValue") && HearthSwitchRule.every == 30
)
check(
    "stop: the house out of reach: line 4's sentence and, under it, line 54's (adult with one standing; pinned) (DQC)",
    HearthStopRule.unreachableUnder(pinned: false, standing: true) == HearthStopWords.staysToo
        && HearthStopRule.unreachableUnder(pinned: false, standing: false) == nil
        && HearthStopRule.unreachableUnder(pinned: true, standing: false) == HearthStopWords.pinnedOut
        && dqcSwitch.contains("HearthStopRule.unreachableUnder(pinned: r.pinned, standing: r.stop != nil)")
)
check(
    "stop: a refusal reads the house's sentence; no answer reads line 4's (DQC)",
    HearthStopRule.refusal(status: 400, server: "Pick a time between now and 5:00 AM.", unreachable: "x") == "Pick a time between now and 5:00 AM."
        && HearthStopRule.refusal(status: 0, server: nil, unreachable: "x") == "x"
        && HearthStopRule.refusal(status: 400, server: "bad body", unreachable: "x") == "x"
)
check(
    "stop: a pinned profile's tap opens its sentence over the stop part, with no levels and no PIN pad (line 48, DQC)",
    dqcSwitch.contains("pinnedSentence = s") && dqcSwitch.contains("HearthStopPinnedSheet(sentence:")
        && !body(of: "struct HearthStopPinnedSheet", in: dqcStop).contains("HearthPicker")
        && !body(of: "struct HearthStopPinnedSheet", in: dqcStop).contains("hw.pad")
        && dqcStop.contains("HearthStopPart(pinned: true)")
)
check(
    "stop: the picker carries the stop part under the levels (render sheet-none-1) and closes on a set (DQC)",
    dqcSwitch.contains("HearthStopPart(pinned: false) { dismiss() }")
)
check(
    "stop: a player file reads the stop time only through HearthStopEnd (DQI); the shelf's places only through HearthStopFit (DQC, DQE, DQG)",
    sources.filter {
        ![
            "HearthStop.swift",
            "HearthStopRules.swift",
            "HearthSwitch.swift",
            "HearthStopPin.swift",
            "HearthStopShelf.swift",
            "HearthStopEnd.swift",
            "HearthGate.swift",
            "HearthSeries.swift",
            "HearthSeriesShelf.swift",
            "HearthShelf.swift",
            "HearthOfflineViews.swift"
        ].contains($0.key)
    }
    .allSatisfy { !$0.value.contains("HearthStop") && !$0.value.contains("stopAt") }
    && ["HearthSeries.swift", "HearthSeriesShelf.swift", "HearthShelf.swift", "HearthOfflineViews.swift"]
    .allSatisfy { !(sources[$0] ?? "").contains("stopAt") && !(sources[$0] ?? "").contains("HearthStopClock") }
)
check(
    "stop: the clock skew and the HWSTOP lines exist only in Debug (DQC)",
    {
        let blocks = dqcStop.components(separatedBy: "#if DEBUG").dropFirst().map { $0.components(separatedBy: "#endif").first ?? "" }
        let outside = dqcStop.components(separatedBy: "#if DEBUG")
            .enumerated()
            .map { i, part in
                i == 0 ? part : (part.components(separatedBy: "#endif").dropFirst().joined(separator: "#endif"))
            }
            .joined()
        let code = outside.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        return blocks.contains { $0.contains("\"hwClockSkew\"") } && blocks.contains { $0.contains("HWSTOP read") }
            && !code.contains("hwClockSkew") && !code.contains("HWSTOP")
    }()
)

// MARK: - Order DQE: later and lift ask the house PIN, on a parent's screen and never on a boy's (USER-SCRIPT.md Job 12,

// 1e, section 4 lines 45 to 48, section 5g group X) [via Engineer]

let dqePin = read("Hearth/App/HearthStopPin.swift")
let dqeStop = read("Hearth/App/HearthStop.swift")
let dqeSwitch = read("Hearth/App/HearthSwitch.swift")
let dqeHour = HearthStopRule.Standing(at: dqcAt(22, 20, 30), ends: dqcAt(23, 5, 0)) // stops at 8:30 PM, at 7:30 PM
let pg = HearthSwitchRule.ladder[1]
let unf = HearthSwitchRule.ladder[4]

check(
    "stop: line 46's and line 47's words, letter for letter (DQE)",
    [
        HearthStopWords.laterLine("9:30 PM", HearthConfig.owner),
        HearthStopWords.liftLine(HearthConfig.owner),
        HearthStopWords.alsoOff,
        HearthStopWords.otherScreens,
        HearthStopWords.otherRow("Walk", "8:30 PM", stopped: false),
        HearthStopWords.otherRow("Walk", "8:30 PM", stopped: true),
        HearthStopWords.laterLine("9:30 PM", "Walk"),
        HearthStopWords.liftLine("Walk"),
    ].allSatisfy { script.contains("\"\($0)\"") }
)
check(
    "stop: later and lift ask the house PIN; set and earlier never do (line 45, DQE)",
    HearthStopRule.asksPIN(.later) && HearthStopRule.asksPIN(.lift) && !HearthStopRule.asksPIN(.set)
        && !HearthStopRule.asksPIN(.earlier) && !HearthStopRule.asksPIN(.same)
)
check(
    "stop: a pinned profile never draws the pad, for any move; an adult's own screen does for later and lift (1e, line 48, DQE)",
    [HearthStopRule.Move.set, .earlier, .later, .lift, .same].allSatisfy { !HearthStopRule.padFor($0, pinned: true) }
        && HearthStopRule.padFor(.later, pinned: false) && HearthStopRule.padFor(.lift, pinned: false)
        && !HearthStopRule.padFor(.earlier, pinned: false)
        && dqeStop.contains("if let ask, pads.owner == padKey, HearthStopRule.padFor(ask.move, pinned: pinned) {")
        && body(of: "private func begin(", in: dqeStop).contains("guard HearthStopRule.padFor(move, pinned: pinned) else { return }")
        && dqeStop.components(separatedBy: "HearthStopAskPad(").count == 2
)
check(
    "stop: a pinned profile is offered nothing later and no lift, at any minute of the night (steps 232 and 239, DQE)",
    stride(from: 0, to: 600, by: 7).allSatisfy { m -> Bool in
        let now = dqcAt(22, 19, 0) + TimeInterval(m * 60)
        let st = HearthStopRule.Standing(at: dqcAt(22, 20, 30), ends: dqcAt(23, 5, 0))
        let ls = HearthStopRule.lines(family: true, pinned: true, standing: st, houseNow: now, timeZone: dqcTZ)
        return !ls.contains { $0.kind == .none } && ls.allSatisfy { l in
            if case let .length(mins) = l.kind {
                return HearthStopRule.move(to: HearthStopRule.at(minutes: mins, houseNow: now), standing: st) == .earlier
            }
            return true
        } && (HearthStopRule.pickRange(pinned: true, standing: st, houseNow: now, timeZone: dqcTZ).map { $0.upperBound < st.at } ?? true)
    }
)
check(
    "stop: the pad's line for later carries the new time and the name; for lifting the name; none for earlier (step 233, 235, DQE)",
    HearthStopRule.padLine(.later, at: HearthStopRule.at(minutes: 120, houseNow: dqcNow), name: HearthConfig.owner, timeZone: dqcTZ)
        == "Watching goes on until 9:30 PM on every screen signed in as \(HearthConfig.owner)."
        && HearthStopRule.padLine(.lift, at: nil, name: "Walk") == "This takes the stop time off every screen signed in as Walk."
        && HearthStopRule.padLine(.earlier, at: dqcNow, name: HearthConfig.owner) == nil
        && dqeStop.contains("other?.name ?? HearthSwitchRule.person(sw.reading?.user)")
)
check(
    "stop: the body: later {at, pin}, lift {lift, pin}, a pinned person's with for; no PIN on set or earlier (DQE)",
    {
        let later = HearthStopRule.body(at: dqcAt(22, 21, 30), for: nil, pin: "1234", move: .later)
        let lift = HearthStopRule.body(at: nil, for: "walkpinned", pin: "1234", move: .lift)
        let earlier = HearthStopRule.body(at: dqcAt(22, 20, 0), for: "walkpinned", pin: "1234", move: .earlier)
        return later.count == 2 && (later["at"] as? Int) == Int(dqcAt(22, 21, 30)) && later["pin"] as? String == "1234"
            && lift.count == 3 && lift["lift"] as? Bool == true && lift["for"] as? String == "walkpinned"
            && earlier.count == 2 && earlier["pin"] == nil && earlier["for"] as? String == "walkpinned"
    }()
)
check(
    "stop: the house's answers read as Unfiltered's: wrong PIN, lock-out, line 3, its own sentences, line 4 with no answer (DQE)",
    HearthStopRule.answer(status: 403, server: "Wrong PIN. 4 tries left.") == .wrong("Wrong PIN. 4 tries left.")
        && HearthStopRule.answer(status: 429, server: "Too many wrong PINs. This phone can try again at 9:42 PM. Family mode stays on.")
        == .locked("Too many wrong PINs. This phone can try again at 9:42 PM. Family mode stays on.")
        && HearthStopRule.answer(status: 409, server: "Set the house PIN first: the gear on Today, Household, Watch.")
        == .sentence(HearthSwitchWords.notArmed)
        && HearthStopRule.answer(status: 409, server: HearthStopWords.levelFirst) == .sentence(HearthStopWords.levelFirst)
        && HearthStopRule.answer(status: 403, server: HearthStopWords.more) == .sentence(HearthStopWords.more)
        && HearthStopRule.answer(status: 400, server: "Pick a time between now and 5:00 AM.")
        == .sentence("Pick a time between now and 5:00 AM.")
        && HearthStopRule.answer(status: 0, server: nil) == .sentence(HearthSwitchWords.unreachable)
        && HearthStopRule.answer(status: 200, server: nil) == .done
)
check(
    "stop: a wrong PIN leaves the stop time as it was (only a done answer is taken) and the lock-out is the one pad's (line 46, DQE)",
    {
        let b = body(of: "func stopMove(", in: dqePin)
        let done = b.range(of: "case .done:")?.lowerBound
        let took = b.range(of: "took(data, why: \"stop\")")?.lowerBound
        return done != nil && took != nil && done! < took! && b.components(separatedBy: "took(").count == 2
            && b.contains("lock(until: HearthSwitchRule.lockedUntil(sentence, now: Date()))")
            && dqePin.contains("disabled: busy || sw.locked") && dqePin.contains("line = HearthSwitchWords.lockedLine(until)")
            && dqeSwitch.contains("    func lock(until: Date) {")
    }()
)
check(
    "stop: no PIN is kept after the call and none is in a log line (DQE)",
    {
        let lines = dqePin.components(separatedBy: "\n")
        return dqePin.contains("digits = \"\" // the PIN is not kept past the call")
            && !dqePin.contains("var pin:") && !dqePin.contains("var pin =") && !dqePin.contains("forKey:")
            && !dqePin.contains("UserDefaults")
            && !lines.contains { l in
                (l.contains("HearthLog.line") || l.contains("NSLog")) &&
                    (l.lowercased().contains("pin") || l.contains("digits") || l.contains("typed"))
            }
    }()
)
check(
    "stop: going Unfiltered with a stop time standing, the pad says it also takes it off; the house clears it (line 46, step 237, DQE)",
    HearthStopRule.unfilteredAlso(unf, standing: true) == "It also takes off the stop time."
        && HearthStopRule.unfilteredAlso(unf, standing: false) == nil && HearthStopRule.unfilteredAlso(pg, standing: true) == nil
        && dqeSwitch.contains("HearthStopRule.unfilteredAlso(asking, standing: sw.reading?.stop != nil)")
        && HearthStopRule.standing(family: false, stopAt: Int(dqeHour.at), stopEnds: Int(dqcAt(23, 5, 0)), houseNow: dqcNow) == nil
)
check(
    "stop: the house's others: a pinned person with a stop time, by its name; a screen that is not a person is order DRF's (line 47, DQE)",
    {
        let rows: [[String: Any]] = [
            ["user": "walk-tv", "name": "Walk TV", "screen": true, "stop_at": NSNull()],
            ["user": "livingroom", "name": "Living room TV", "screen": true, "stop_at": 1_795_400_000],
            ["user": "walkpinned", "name": "Walk", "stop_at": Int(dqeHour.at), "stop_ends": Int(dqcAt(23, 5, 0))],
            ["user": "boy1", "stop_at": Int(dqeHour.at)],
            ["user": "boy2", "name": "Boy2", "stop_at": NSNull()],
        ]
        let o = HearthStopOther.parse(rows)
        return o.map(\.user) == ["walkpinned", "boy1"] && o[0].name == "Walk" && o[1].name == "Boy1"
            && o[0].stopEnds == Int(dqcAt(23, 5, 0)) && HearthStopOther.parse(nil).isEmpty
            && dqeSwitch.contains("others: HearthStopOther.parse(o[\"others\"])")
    }()
)
check(
    "stop: Other screens, one row a pinned person: stops at, stopped at, gone at its 05:00, none on a pinned profile (line 47, step 240, DQE)",
    {
        let o = [HearthStopOther(user: "walkpinned", name: "Walk", stopAt: Int(dqeHour.at), stopEnds: Int(dqcAt(23, 5, 0)))]
        return HearthStopRule.otherRows(o, pinned: false, houseNow: dqcNow, timeZone: dqcTZ).map(\.words) == ["Walk: stops at 8:30 PM"]
            && HearthStopRule.otherRows(o, pinned: false, houseNow: dqcAt(22, 20, 31), timeZone: dqcTZ)
            .map(\.words) == ["Walk: stopped at 8:30 PM"]
            && HearthStopRule.otherRows(o, pinned: false, houseNow: dqcAt(23, 5, 0), timeZone: dqcTZ).isEmpty
            && HearthStopRule.otherRows(o, pinned: true, houseNow: dqcNow, timeZone: dqcTZ).isEmpty
            && HearthStopRule.otherRows([], pinned: false, houseNow: dqcNow, timeZone: dqcTZ).isEmpty
    }()
)
check(
    "stop: the rows are under the adult's own part at any level and in Unfiltered, never on a pinned sheet (line 47, DQE)",
    dqeSwitch.contains("HearthStopOthers { dismiss() }")
        && !body(of: "struct HearthStopOthers", in: dqePin).contains("family")
        && !body(of: "struct HearthStopPinnedSheet", in: dqeStop).contains("HearthStopOthers")
        && !body(of: "struct HearthStopPinnedSheet", in: dqeStop).contains("HearthStopAskPad")
        && dqePin.contains("HearthStopPart(pinned: false, other: row.other, done: done)")
)
check(
    "stop: a pinned person's row lists the five choices and No stop time with line 45's sentence; earlier asks nothing (line 47, DQE)",
    HearthStopRule.lines(family: true, pinned: false, standing: dqeHour, houseNow: dqcNow, timeZone: dqcTZ).map(\.words)
        == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time", "No stop time"]
        && HearthStopRule.under(family: true, pinned: false, standing: dqeHour) == HearthStopWords.rule
        && dqeStop.contains("let family = other != nil || ((r?.family ?? false) && (r?.pinSet ?? false))")
        && dqeStop.contains("sw.stop(at: at, for: other?.user)") && dqePin.contains("for: who, pin: typed, move: ask.move")
)
check(
    "stop: one pad, the same pad: the picker and the stop part both draw HearthPinPad, one at a time (line 46, DQE)",
    dqeSwitch.components(separatedBy: "\"hw.pad.dots\"").count == 2 && !dqePin.contains("\"hw.pad.dots\"")
        && dqeSwitch.contains("HearthPinPad(count: digits.count, lines: padLines, disabled: busy || sw.locked)")
        && dqePin.contains("HearthPinPad(")
        && dqeSwitch.contains("if asking != nil, pads.owner == \"level\" {") && dqeSwitch.contains("pads.owner = \"level\"")
        && dqeStop.contains("pads.owner = padKey")
        && sources.filter { $0.value.contains("HearthPinPad(") }.keys.sorted() == ["HearthStopPin.swift", "HearthSwitch.swift"]
)
check(
    "stop: at its 05:00 it reads as none with no tap: the pill is drawn again each second on the house's clock (assumption 8, step 240, DQE)",
    HearthStopRule.standing(family: true, stopAt: Int(dqeHour.at), stopEnds: Int(dqcAt(22, 21, 0)), houseNow: dqcAt(22, 21, 0)) == nil
        && HearthStopRule.pillPart(
            HearthStopRule.standing(family: true, stopAt: Int(dqeHour.at), stopEnds: Int(dqcAt(22, 21, 0)), houseNow: dqcAt(22, 21, 0)),
            houseNow: dqcAt(22, 21, 0)
        ) == nil
        && dqeSwitch.contains("Timer.publish(every: 1, on: .main, in: .common)") && dqeSwitch.contains("second &+= 1")
)
check(
    "stop: the HWSTOP lines of the pad and the move exist only in Debug; no new Debug switch (DQE)",
    {
        let lines = dqePin.components(separatedBy: "\n")
        let hw = lines.indices.filter { lines[$0].contains("HWSTOP") }
        return hw.count == 2 && hw.allSatisfy { i in
            lines[..<i]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("#if") || $0 == "#else" || $0 == "#endif" }
                .last == "#if DEBUG"
        } && !dqePin.contains("UserDefaults") && !dqePin.contains("launchArguments")
    }()
)
check(
    "words: no string of the pad or the rows says Jellyfin, Swiftfin, server, token, transcode or policy (DQE)",
    {
        let q = dqePin.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.contains("NSLog") && !$0.contains("HearthLog") }
            .flatMap { $0.components(separatedBy: "\"").enumerated().filter { $0.offset % 2 == 1 }.map(\.element) }
            .joined(separator: " ")
            .lowercased()
        return !["jellyfin", "swiftfin", "server", "token", "transcode", "policy"].contains { q.contains($0) }
    }()
)

// MARK: - Order DQG: the shelf and search offer only what ends by the stop time (USER-SCRIPT.md Job 12 items 3 and 4,

// section 4 lines 49 to 51, section 5g group Y) [via Alfred seat]

let dqgShelf = read("Hearth/App/HearthStopShelf.swift")
let dqgNow = dqcAt(22, 19, 0)
let dqgTen = dqgNow + 600
func dqgTicks(_ s: Double) -> Int {
    Int(s * HearthStopFitRule.ticksPerSecond)
}

check(
    "stop fit: a film that ends on the minute fits (line 50, DQG)",
    HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(600), placeTicks: nil, stopAt: dqgTen, houseNow: dqgNow)
        && HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(3600), placeTicks: nil, stopAt: dqgNow + 3600, houseNow: dqgNow)
)
check(
    "stop fit: one minute over does not fit (line 50, DQG)",
    !HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(660), placeTicks: nil, stopAt: dqgTen, houseNow: dqgNow)
        && !HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(601), placeTicks: nil, stopAt: dqgTen, houseNow: dqgNow)
)
check(
    "stop fit: a half-watched film is counted from its place: forty minutes left of two hours fits in an hour (Job 12 item 3, DQG)",
    HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(7200), placeTicks: dqgTicks(4800), stopAt: dqgNow + 3600, houseNow: dqgNow)
        && !HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(7200), placeTicks: 0, stopAt: dqgNow + 3600, houseNow: dqgNow)
        && HearthStopFitRule.secondsLeft(runTimeTicks: dqgTicks(7200), placeTicks: dqgTicks(4800)) == 2400
        && HearthStopFitRule.secondsLeft(runTimeTicks: dqgTicks(7200), placeTicks: dqgTicks(9000)) == 0
        && HearthStopFitRule.secondsLeft(runTimeTicks: dqgTicks(7200), placeTicks: -5) == 7200
)
check(
    "stop fit: a film with no running time does not fit (order DQG step 1)",
    !HearthStopFitRule.endsInTime(runTimeTicks: nil, placeTicks: nil, stopAt: dqgTen, houseNow: dqgNow)
        && !HearthStopFitRule.endsInTime(runTimeTicks: 0, placeTicks: nil, stopAt: dqgTen, houseNow: dqgNow)
        && HearthStopFitRule.secondsLeft(runTimeTicks: nil, placeTicks: dqgTicks(60)) == nil
)
check(
    "stop fit: no stop time changes nothing: every film fits, with or without a running time (DQG)",
    [nil, 0, dqgTicks(60), dqgTicks(100_000)].allSatisfy {
        HearthStopFitRule.endsInTime(runTimeTicks: $0, placeTicks: nil, stopAt: nil, houseNow: dqgNow)
    }
)
check(
    "stop fit: once the time has come nothing fits (DQG)",
    !HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(1), placeTicks: nil, stopAt: dqgNow, houseNow: dqgNow)
        && !HearthStopFitRule.endsInTime(runTimeTicks: dqgTicks(60), placeTicks: dqgTicks(60), stopAt: dqgNow - 5, houseNow: dqgNow)
)
check(
    "stop fit: a series keeps its tile while one of its films fits and counts only those (line 50, as line 28, DQG)",
    HearthStopFitRule.seriesFitting(
        [(dqgTicks(300), nil), (dqgTicks(5000), nil), (dqgTicks(7000), dqgTicks(6800)), (nil, nil)],
        stopAt: dqgTen,
        houseNow: dqgNow
    ) == 2
        && HearthStopFitRule.seriesFitting([(dqgTicks(5000), nil)], stopAt: dqgTen, houseNow: dqgNow) == 0
        && HearthStopFitRule.seriesFitting([(dqgTicks(5000), nil)], stopAt: nil, houseNow: dqgNow) == 1
        && HearthStopFitRule.tileCount(2) == "2 films" && HearthStopFitRule.tileCount(6) == HearthSeriesRule.countWords(6)
        && HearthStopFitRule.tileCount(1) == nil && HearthStopFitRule.tileCount(0) == nil
)
check(
    "stop time left: line 49's words, hours and minutes, minutes down to 6, the last five, the last minute (DQG)",
    {
        let written = [
            (80, "1 hour 20 minutes left"), (61, "1 hour 1 minute left"), (60, "1 hour left"), (120, "2 hours left"),
            (45, "45 minutes left"), (6, "6 minutes left"), (5, "Last 5 minutes"), (2, "Last 2 minutes"), (1, "Last minute"),
        ]
        let walked = [(90, "1 hour 30 minutes left"), (89, "1 hour 29 minutes left"), (10, "10 minutes left"), (9, "9 minutes left")]
        return written.allSatisfy { HearthStopFitRule.timeLeftWords(minutes: $0.0) == $0.1 && script.contains("\"\($0.1)\"") }
            && walked.allSatisfy { HearthStopFitRule.timeLeftWords(minutes: $0.0) == $0.1 && script.contains("\"\($0.1)\"") }
            && HearthStopFitRule.timeLeftWords(minutes: 0) == nil
    }()
)
check(
    "stop time left: a part of a minute is a minute, so it never reads none while time is left; it falls as the house's clock moves (DQG)",
    {
        let s = HearthStopRule.Standing(at: dqgTen, ends: nil)
        let minutes = stride(from: 0.0, to: 600.0, by: 7).map { HearthStopRule.minutesLeft(s, houseNow: dqgNow + $0) ?? -1 }
        return HearthStopRule.minutesLeft(s, houseNow: dqgTen - 0.5) == 1
            && minutes.allSatisfy { $0 >= 1 && HearthStopFitRule.timeLeftWords(minutes: $0) != nil }
            && zip(minutes, minutes.dropFirst()).allSatisfy { $0 >= $1 }
            && HearthStopRule.minutesLeft(s, houseNow: dqgNow) == 10 && HearthStopRule.minutesLeft(s, houseNow: dqgNow + 60.5) == 9
    }()
)
check(
    "stop time left: the ribbon of render shelf-time-left-1: nearly full at 1 hour 20 minutes, half at 45, a dash at 5, never past the track (DQG)",
    HearthStopFitRule.ribbon(secondsLeft: 80 * 60) > 0.85 && abs(HearthStopFitRule.ribbon(secondsLeft: 45 * 60) - 0.5) < 0.01
        && HearthStopFitRule.ribbon(secondsLeft: 5 * 60) < 0.1 && HearthStopFitRule.ribbon(secondsLeft: 3 * 3600) == 1
        && HearthStopFitRule.ribbon(secondsLeft: -5) == 0
        && dqgShelf.contains("HearthPalette.done") && dqgShelf.contains("HearthPalette.hairline")
)
check(
    "stop words: line 50's and line 51's lines, letter for letter (DQG)",
    [HearthStopWords.nothingFits, HearthStopWords.askParent, HearthStopWords.tooLong].allSatisfy { script.contains("\"\($0)\"") }
        && HearthStopWords.nothingFits == "Nothing is short enough for the time left." && HearthStopWords.askParent == "Ask Mom or Dad."
        && HearthStopWords.tooLong == "This one is too long for the time left."
)
check(
    "stop fit: one rule, and each place asks it: the home's rows, Media, search, a series, the kept shelf, Downloads, a film's page (DQG)",
    body(of: "func fits(_ item: BaseItemDto)", in: dqgShelf).contains("HearthStopFitRule.endsInTime(")
        && body(of: "func fits(offline", in: dqgShelf).contains("HearthStopFitRule.endsInTime(")
        && body(of: "func seriesFitting(", in: dqgShelf).contains("HearthStopFitRule.seriesFitting(")
        && read("Shared/Components/PosterHStackLibrarySection.swift").contains("hearthFit.keep(viewModel.elements.elements")
        && read("Shared/Objects/PagingLibrary/PagingLibraryView/PagingLibraryView.swift")
        .contains("hearthFit.keep(viewModel.displayedElements")
        && read("Shared/Views/SearchView.swift").contains("HearthStopSearch(")
        && read("Shared/Views/ContentGroupView.swift").contains("HearthStopShelf(providerID:")
        && read("Shared/Views/ItemView/Components/ItemView+ActionBar.swift").contains("HearthStopPlayGate(item: provider.item)")
        && (sources["HearthSeries.swift"] ?? "").contains("fit.keep(self.films")
        && (sources["HearthShelf.swift"] ?? "").contains("fit.fits(kept:")
        && (sources["HearthOfflineViews.swift"] ?? "").contains("fit.fits(offline:")
        && (sources["HearthSeriesShelf.swift"] ?? "").contains("HearthStopFitRule.tileCount(")
)
check(
    "stop fit: what does not fit is absent: no mark, no count and no line of its own on any place; nothing fits draws line 50 (DQG)",
    {
        let code = dqgShelf.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let literals = code.filter { $0.contains("Text(\"") }
        return literals.isEmpty
            && body(of: "struct HearthStopShelf", in: dqgShelf).contains("HearthStopNothingFits()")
            && body(of: "struct HearthStopSearch", in: dqgShelf).contains("HearthSearchNothing(query: query)")
            && !dqgShelf.lowercased().contains("hidden\"") && !dqgShelf.contains("\"left out")
    }()
)
check(
    "stop fit: a poster that no longer fits is asked again within a minute, never while a finger is on the screen (line 50, DQG)",
    HearthStopFitRule.askEvery <= 30 && HearthStopFitRule.holdAtMost < 60
        && body(of: "func tick()", in: dqgShelf).contains("HearthTouchWatch.down")
        && dqgShelf.contains("g.cancelsTouchesInView = false")
)
check(
    "stop fit: with no stop time, and in Unfiltered, every place reads as before: keep returns every element unasked (DQG)",
    body(of: "func keep<C: Collection>", in: dqgShelf).contains("guard standing else { return Array(elements) }")
        && body(of: "func fits(_ item: BaseItemDto)", in: dqgShelf).contains("guard let stopAt else { return true }")
        && HearthStopRule.standing(family: false, stopAt: Int(dqgTen), stopEnds: nil, houseNow: dqgNow) == nil
)
check(
    "stop time left: once, at the top of the home only, not on a film's page (line 49, DQG)",
    sources.filter { $0.value.contains("HearthStopTimeLeft()") }.keys.sorted() == ["HearthShelf.swift", "HearthStopShelf.swift"]
        && body(of: "struct HearthStopShelf", in: dqgShelf).contains("if providerID == HearthKept.homeID")
        && !read("Shared/Views/ItemView/ItemView.swift").contains("HearthStopTimeLeft")
)
check(
    "stop fit: the HWFIT lines and the walk's row count exist only in Debug; no new launch argument (DQG)",
    {
        let lines = dqgShelf.components(separatedBy: "\n")
        let marks = lines.indices.filter { lines[$0].contains("HWFIT") || lines[$0].contains("hw.stop.drawn") }
        return marks.count >= 3 && marks.allSatisfy { i in
            lines[..<i]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("#if") || $0 == "#else" || $0 == "#endif" }
                .last == "#if DEBUG"
        } && !dqgShelf.contains("UserDefaults") && !dqgShelf.contains("launchArguments")
    }()
)

// MARK: - Order DRF: the living room TV's row on an adult's sheet (USER-SCRIPT.md Job 12, section 4 lines 55 to 57,

// section 5a steps TV-1 to TV-9) [via Engineer]

let drfPin = read("Hearth/App/HearthStopPin.swift")
let drfStop = read("Hearth/App/HearthStop.swift")
let drfSwitch = read("Hearth/App/HearthSwitch.swift")
let drfTV = "Living room TV"
let drfAt = Int(dqcAt(22, 20, 30)) // stops at 8:30 PM; the house's clock is 7:30 PM
let drfEnds = Int(dqcAt(23, 5, 0))
let drfHouse: [[String: Any]] = [
    ["user": "living-room-tv", "name": drfTV, "screen": true, "stop_at": NSNull(), "stop_ends": NSNull(), "line": NSNull()],
    [
        "user": "walk-tv",
        "name": "Walk TV",
        "screen": true,
        "stop_at": drfAt,
        "stop_ends": drfEnds,
        "line": "Can't reach the TV. It may still be on.",
    ],
    ["user": "nameless-tv", "screen": true, "stop_at": NSNull()],
    ["user": "walkpinned", "name": "Walk", "stop_at": drfAt, "stop_ends": drfEnds],
]
let drfScreens = HearthStopOther.screens(drfHouse)
let drfStanding = HearthStopOther(user: "living-room-tv", name: drfTV, stopAt: drfAt, stopEnds: drfEnds, screen: true)
let drfNone = HearthStopOther(user: "living-room-tv", name: drfTV, stopAt: nil, stopEnds: nil, screen: true)

check(
    "stop TV: line 55's and line 57's words, and line 3's before a PIN, letter for letter (DRF)",
    [
        HearthStopWords.screenRow(drfTV, "8:30 PM", stopped: false),
        HearthStopWords.screenRow(drfTV, "8:30 PM", stopped: true),
        HearthStopWords.screenLaterLine("9:30 PM", HearthStopWords.screenInSentence(drfTV)),
        HearthStopWords.screenLiftLine(HearthStopWords.screenInSentence(drfTV)),
        HearthSwitchWords.notArmed,
        HearthStopWords.rule,
    ].allSatisfy { script.contains("\"\($0)\"") }
        && script.contains("\"Other screens\" over one row, \"\(HearthStopWords.screenRow(drfTV, nil, stopped: false))\"")
        && HearthStopWords.screenInSentence(drfTV) == "the living room TV"
)
check(
    "stop TV: the house's screen rows, in its order, with or without a stop time, by the house's name and line as given (line 55, DRF)",
    drfScreens.map(\.user) == ["living-room-tv", "walk-tv"] && drfScreens.allSatisfy(\.screen)
        && drfScreens[0].name == drfTV && drfScreens[0].stopAt == nil && drfScreens[0].line == nil
        && drfScreens[1].name == "Walk TV" && drfScreens[1].stopAt == drfAt && drfScreens[1].stopEnds == drfEnds
        && drfScreens[1].line == "Can't reach the TV. It may still be on."
        && HearthStopOther.parse(drfHouse).map(\.user) == ["walkpinned"] && HearthStopOther.screens(nil).isEmpty
        && drfSwitch.contains("screens: HearthStopOther.screens(o[\"others\"])")
)
check(
    "stop TV: the row reads its name alone, then stops at, stopped at, and its name alone again at its 05:00; none on a pinned profile (line 55, steps TV-1, TV-2, TV-8, TV-9, DRF)",
    HearthStopRule.screenRows([drfNone], pinned: false, houseNow: dqcNow, timeZone: dqcTZ).map(\.words) == [drfTV]
        && HearthStopRule.screenRows([drfStanding], pinned: false, houseNow: dqcNow, timeZone: dqcTZ).map(\.words)
        == ["Living room TV: stops at 8:30 PM"]
        && HearthStopRule.screenRows([drfStanding], pinned: false, houseNow: dqcAt(22, 20, 31), timeZone: dqcTZ).map(\.words)
        == ["Living room TV: stopped at 8:30 PM"]
        && HearthStopRule.screenRows([drfStanding], pinned: false, houseNow: dqcAt(23, 5, 0), timeZone: dqcTZ).map(\.words) == [drfTV]
        && HearthStopRule.screenRows([drfStanding, drfNone], pinned: true, houseNow: dqcNow, timeZone: dqcTZ).isEmpty
        && HearthStopRule.otherRows([drfNone], pinned: false, houseNow: dqcNow, timeZone: dqcTZ).isEmpty
)
check(
    "stop TV: the row is first under Other screens, the pinned people's rows after it; a row of its own id, the house's line under it (line 55, DRF)",
    {
        let b = body(of: "struct HearthStopOthers", in: drfPin)
        let tv = b.range(of: "HearthStopRule.screenRows(")?.lowerBound
        let people = b.range(of: "HearthStopRule.otherRows(")?.lowerBound
        return tv != nil && people != nil && tv! < people! && b.contains("sw.reading?.screens ?? []")
            && b.contains("row.other.screen ? \"hw.stop.screen\" : \"hw.stop.other\"") && b.contains("if let line = row.other.line {")
            && b.contains("ForEach(rows, id: \\.other.user)") && !b.contains("family")
    }()
)
check(
    "stop TV: a tap on the row gives the five choices with none standing, and No stop time and line 45's sentence with one (line 56, steps TV-2, TV-5, DRF)",
    dqcLines(true, false, nil) == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time"]
        && dqcLines(true, false, drfStanding.standing(houseNow: dqcNow))
        == ["30 minutes", "1 hour", "1 hour 30 minutes", "2 hours", "Pick a time", "No stop time"]
        && HearthStopRule.under(family: true, pinned: false, standing: drfStanding.standing(houseNow: dqcNow)) == HearthStopWords.rule
        && HearthStopRule.under(family: true, pinned: false, standing: nil) == nil
        && drfStop.contains("let family = other != nil || ((r?.family ?? false) && (r?.pinSet ?? false))")
        && drfPin.contains("HearthStopPart(pinned: false, other: row.other, done: done)")
)
check(
    "stop TV: set and earlier ask nothing, later and lift draw the pad with line 57's line; the trial screen's the same way (line 57, steps TV-2 to TV-5, DRF)",
    {
        let st = drfStanding.standing(houseNow: dqcNow) // 8:30 PM
        let half = HearthStopRule.at(minutes: 30, houseNow: dqcNow) // 8:00 PM
        let two = HearthStopRule.at(minutes: 120, houseNow: dqcNow) // 9:30 PM
        return HearthStopRule.move(to: half, standing: nil) == .set && HearthStopRule.move(to: half, standing: st) == .earlier
            && HearthStopRule.move(to: two, standing: st) == .later
            && !HearthStopRule.padFor(.set, pinned: false) && !HearthStopRule.padFor(.earlier, pinned: false)
            && HearthStopRule.padFor(.later, pinned: false) && HearthStopRule.padFor(.lift, pinned: false)
            && HearthStopRule.padLine(.later, at: two, name: drfTV, screen: true, timeZone: dqcTZ)
            == "Watching goes on until 9:30 PM on the living room TV."
            && HearthStopRule.padLine(.lift, at: nil, name: drfTV, screen: true) == "This takes the stop time off the living room TV."
            && HearthStopRule.padLine(.lift, at: nil, name: "Walk TV", screen: true) == "This takes the stop time off the walk TV."
            && HearthStopRule.padLine(.earlier, at: half, name: drfTV, screen: true) == nil
            && HearthStopRule.padLine(.later, at: two, name: "Walk", screen: false, timeZone: dqcTZ)
            == "Watching goes on until 9:30 PM on every screen signed in as Walk."
            && drfStop.contains("HearthStopAskPad(ask: ask, who: other?.user, name: name, screen: other?.screen ?? false, done: done)")
            && drfPin.contains("HearthStopRule.padLine(ask.move, at: ask.at, name: name, screen: screen)")
    }()
)
check(
    "stop TV: each refusal is the house's own sentence, as given: line 3 before a PIN, a wrong PIN, the lock-out (line 57, steps TV-4, TV-7, DRF)",
    HearthStopRule.refusal(status: 409, server: HearthSwitchWords.notArmed, unreachable: HearthSwitchWords.unreachable)
        == "Set the house PIN first: the gear in Hearth Watch, then House."
        && HearthStopRule.answer(status: 403, server: "Wrong PIN. 4 tries left.") == .wrong("Wrong PIN. 4 tries left.")
        && drfStop.contains("let answer = await sw.stop(at: at, for: other?.user)")
        && drfPin.contains("for: who, pin: typed, move: ask.move")
)
check(
    "stop TV: a pinned profile's sheet never lists the TV and never draws a pad for it (line 55, step TV-6, DRF)",
    !body(of: "struct HearthStopPinnedSheet", in: drfStop).contains("HearthStopOthers")
        && !body(of: "struct HearthStopPinnedSheet", in: drfStop).contains("screens")
        && HearthStopRule.screenRows(drfScreens, pinned: true, houseNow: dqcNow, timeZone: dqcTZ).isEmpty
        && [HearthStopRule.Move.set, .earlier, .later, .lift].allSatisfy { !HearthStopRule.padFor($0, pinned: true) }
)
check(
    "stop TV: the app keeps neither the row nor its name: no screen name in an app file, nothing written (line 55, DRF)",
    sources.values.allSatisfy { src in
        let code = src.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        return !code.contains("\"Living room TV\"") && !code.contains("\"Walk TV\"") && !code.contains("living-room-tv")
            && !code.contains("walk-tv")
    } && !drfPin.contains("UserDefaults") && !drfPin.contains("write(to:") && !drfPin.contains("HearthKept")
)
check(
    "stop TV: the set's stop time is not the person's: the pill and the own part read the own stop time only (line 56, step TV-2, DRF)",
    drfStop.contains("let s = other.map { $0.standing(houseNow: houseNow) } ?? r?.stop")
        && !body(of: "struct HearthStopPillPart", in: drfStop).contains("screens")
)
check(
    "words: no string of the TV's row or pad says Jellyfin, Swiftfin, server, token, transcode or policy (DRF)",
    {
        let q = [
            HearthStopWords.screenRow(drfTV, "8:30 PM", stopped: false),
            HearthStopWords.screenLaterLine("9:30 PM", "the living room TV"),
            HearthStopWords.screenLiftLine("the living room TV"),
        ]
            .joined(separator: " ")
            .lowercased()
        return !["jellyfin", "swiftfin", "server", "token", "transcode", "policy"].contains { q.contains($0) }
    }()
)

// MARK: - Order DQI: the end. Nothing starts or plays past the stop time, nothing plays by itself, and the closing screen

// (USER-SCRIPT.md Job 12 items 5 and 6, section 4 lines 52 to 54, section 5g group Z) [via Archiver]

let dqiEnd = read("Hearth/App/HearthStopEnd.swift")
let dqiGate = read("Hearth/App/HearthGate.swift")
let dqiSession = read("Shared/Objects/MediaPlayerManager/MediaSession.swift")
let dqiAction = read("Shared/Coordinators/Navigation/PlayMediaAction.swift")
let dqiNow = dqcAt(22, 20, 0) // 8:00 PM
let dqiAt = dqiNow + 1800 // 8:30 PM
func dqiTicks(_ s: Double) -> Int {
    Int(s * HearthStopFitRule.ticksPerSecond)
}

check(
    "stop end: under a stop time nothing plays by itself, whatever the next-episode setting; with none, the setting rules as before (line 52, DQI)",
    !HearthStopEndRule.nextPlaysByItself(standing: true, setting: true)
        && !HearthStopEndRule.nextPlaysByItself(standing: true, setting: false)
        && HearthStopEndRule.nextPlaysByItself(standing: false, setting: true)
        && !HearthStopEndRule.nextPlaysByItself(standing: false, setting: false)
        && body(of: "func ended(from player: any MediaPlayer)", in: dqiSession)
        .contains(
            "guard HearthStopEnd.nextPlaysByItself(item, setting: userSession.userData.configuration?.enableNextEpisodeAutoPlay == true),"
        )
        && body(of: "func ended(from player: any MediaPlayer)", in: dqiSession)
        .contains("if let next, HearthStopEnd.nextPlaysByItself(")
        && !body(of: "func ended(from player: any MediaPlayer)", in: dqiSession)
        .contains("guard let queue, userSession.userData.configuration?.enableNextEpisodeAutoPlay == true else")
)
check(
    "stop end: nothing starts that would end past the stop time, counted from where it starts; no running time does not start; with none anything starts (DQI)",
    HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(7200), startTicks: dqiTicks(4800), stopAt: dqiNow + 3600, houseNow: dqiNow)
        && HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(1800), startTicks: 0, stopAt: dqiAt, houseNow: dqiNow)
        && !HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(1860), startTicks: 0, stopAt: dqiAt, houseNow: dqiNow)
        && !HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(1860), startTicks: nil, stopAt: dqiAt, houseNow: dqiNow)
        && !HearthStopEndRule.mayStart(runTimeTicks: nil, startTicks: nil, stopAt: dqiAt, houseNow: dqiNow)
        && !HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(60), startTicks: 0, stopAt: dqiAt, houseNow: dqiAt)
        && HearthStopEndRule.mayStart(runTimeTicks: nil, startTicks: nil, stopAt: nil, houseNow: dqiNow)
        && HearthStopEndRule.mayStart(runTimeTicks: dqiTicks(99999), startTicks: 0, stopAt: nil, houseNow: dqiNow)
)
check(
    "stop end: every way in goes through one gate: Play, resume, an episode, trailers, shuffle, the guide and a remote command (PlayMediaAction), the queue's next and previous (playNewItem) (DQI)",
    dqiAction.contains("guard let userSession = Container.shared.currentUserSession(), HearthStopEnd.mayStart(intent) else { return }")
        && body(of: "func playNewItem(intent: PlaybackIntent)", in: dqiSession)
        .contains("guard state != .stopped, HearthStopEnd.mayStart(intent) else { return nil }")
        && body(of: "static func mayStart(_ intent: PlaybackIntent)", in: dqiEnd).contains("HearthStopEndRule.mayStart(")
        && body(of: "static func mayStart(_ intent: PlaybackIntent)", in: dqiEnd).contains("guard me.closing == .none else")
        && !sources.contains(where: { $0.value.contains("mediaPlayerManager().play(") })
        && read("Shared/Services/UserSession/UserSessionManager+SocketCommands.swift").contains("let action = PlayMediaAction")
)
check(
    "stop end: the closing screen draws at the time, and when a film played under the stop time has ended and nothing else fits; not before, and not for nothing fits alone (line 53, step 248, DQI)",
    HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiAt, endedUnder: nil, nothingFits: false) == .time
        && HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiAt + 5, endedUnder: nil, nothingFits: false) == .time
        && HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiAt - 1, endedUnder: nil, nothingFits: false) == .none
        && HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiNow, endedUnder: nil, nothingFits: true) == .none
        && HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiNow, endedUnder: dqiAt, nothingFits: true) == .ended
        && HearthStopEndRule.closing(stopAt: dqiAt, houseNow: dqiNow, endedUnder: dqiAt, nothingFits: false) == .none
        && HearthStopEndRule.closing(stopAt: nil, houseNow: dqiAt + 99, endedUnder: dqiAt, nothingFits: true) == .none
)
check(
    "stop end: it gives way when the stop time is moved later, lifted, or its 05:00 comes (line 53, DQI)",
    HearthStopEndRule.closing(stopAt: dqiAt + 3600, houseNow: dqiAt + 60, endedUnder: dqiAt, nothingFits: true) == .none
        && HearthStopEndRule.closing(stopAt: nil, houseNow: dqiAt + 60, endedUnder: nil, nothingFits: false) == .none
        && HearthStopRule.standing(family: true, stopAt: Int(dqiAt), stopEnds: Int(dqcAt(23, 5, 0)), houseNow: dqcAt(23, 5, 0)) == nil
        && body(of: "func tick()", in: dqiEnd).contains("endedUnder: kept?.endedUnder.map(TimeInterval.init)")
)
check(
    "stop end: a film playing or paused at the time is paused, its place kept by the stopped report, the player closed, and the third line shows (line 53, DQI)",
    HearthStopEndRule.closesPlayer(stopAt: dqiAt, houseNow: dqiAt, playing: true)
        && !HearthStopEndRule.closesPlayer(stopAt: dqiAt, houseNow: dqiAt - 1, playing: true)
        && !HearthStopEndRule.closesPlayer(stopAt: dqiAt, houseNow: dqiAt + 9, playing: false)
        && !HearthStopEndRule.closesPlayer(stopAt: nil, houseNow: dqiAt, playing: true)
        && body(of: "private func closePlayer(", in: dqiEnd).contains("session.setPlaybackRequestStatus(status: .paused)")
        && body(of: "private func closePlayer(", in: dqiEnd).contains("placeSaved = true")
        && body(of: "private func closePlayer(", in: dqiEnd).contains("session.stop()")
        && read("Shared/Objects/MediaPlayerManager/MediaProgressReporter.swift")
        .contains("info.positionTicks = mediaSession?.observedSeconds.ticks")
        && HearthStopEndRule.watchEvery <= 1 && HearthStopEndRule.readEvery <= 15
)
check(
    "stop end: the device keeps the last stop time it read: it stands after a close and open and with nothing connected, on the device's clock, until its 05:00 (lines 53 and 54, DQI)",
    {
        let k = HearthStopEndRule.Kept(stopAt: Int(dqiAt), stopEnds: Int(dqcAt(23, 5, 0)), offset: 0)
        let skewed = HearthStopEndRule.Kept(stopAt: Int(dqiAt), stopEnds: Int(dqcAt(23, 5, 0)), offset: 120)
        let noEnd = HearthStopEndRule.Kept(stopAt: Int(dqiAt), stopEnds: nil, offset: 0)
        return HearthStopEndRule.keptStanding(k, deviceNow: dqiAt + 60, timeZone: dqcTZ)?.stopped(houseNow: dqiAt + 60) == true
            && HearthStopEndRule.keptStanding(k, deviceNow: dqcAt(23, 5, 0), timeZone: dqcTZ) == nil
            && HearthStopEndRule.keptStanding(skewed, deviceNow: dqcAt(23, 5, 0) - 120, timeZone: dqcTZ) == nil
            && HearthStopEndRule.keptStanding(noEnd, deviceNow: dqcAt(23, 4, 59), timeZone: dqcTZ) != nil
            && HearthStopEndRule.keptStanding(noEnd, deviceNow: dqcAt(23, 5, 0), timeZone: dqcTZ) == nil
            && HearthStopEndRule.next0500(after: dqiAt, timeZone: dqcTZ) == dqcAt(23, 5, 0)
            && HearthStopEndRule.next0500(after: dqcAt(23, 4, 0), timeZone: dqcTZ) == dqcAt(23, 5, 0)
            && HearthStopEndRule.keptStanding(nil, deviceNow: dqiAt) == nil
            && dqiEnd.contains("UserDefaults.standard.set(d, forKey: Self.keptKey)")
            && body(of: "var standing: HearthStopRule.Standing?", in: dqiEnd)
            .contains("HearthStopEndRule.keptStanding(kept, deviceNow: HearthStopClock.deviceNow)")
    }()
)
check(
    "stop end: what is kept follows the house: none with none standing and in Unfiltered; a film's end is kept under its own stop time only (DQI)",
    {
        let was = HearthStopEndRule.Kept(stopAt: Int(dqiAt), stopEnds: nil, offset: 0, endedUnder: Int(dqiAt))
        let same = HearthStopEndRule.keep(stopAt: Int(dqiAt), stopEnds: nil, family: true, offset: 3, houseNow: dqiNow, was: was)
        let moved = HearthStopEndRule.keep(stopAt: Int(dqiAt + 600), stopEnds: nil, family: true, offset: 3, houseNow: dqiNow, was: was)
        return same?.endedUnder == Int(dqiAt) && same?.offset == 3 && moved?.endedUnder == nil && moved?.stopAt == Int(dqiAt + 600)
            && HearthStopEndRule.keep(stopAt: nil, stopEnds: nil, family: true, offset: 0, houseNow: dqiNow, was: was) == nil
            && HearthStopEndRule.keep(stopAt: Int(dqiAt), stopEnds: nil, family: false, offset: 0, houseNow: dqiNow, was: was) == nil
            && (sources["HearthSwitch.swift"] ?? "").contains("HearthStopEnd.shared.forget()")
    }()
)
check(
    "stop words: line 53's three lines, letter for letter, and each in the script (DQI)",
    HearthStopWords.allDone == "All done for now." && HearthStopWords.askMore == "Ask Mom or Dad for more time."
        && HearthStopWords.placeSaved == "Your place is saved."
        && {
            let s = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
            return s.contains("\"All done for now.\"") && s.contains("\"Ask Mom or Dad for more time.\"") && s
                .contains("\"Your place is saved.\"")
        }()
)
check(
    "stop end: the closing screen holds no shelf, search, Play, PIN pad or button but the pill, and it is drawn in place of the whole app (line 53, DQI)",
    {
        let closing = body(of: "struct HearthStopClosing", in: dqiEnd)
        return closing.contains("HearthPill()") && closing.contains(".fixedSize()") && !closing.contains("Button") && !closing
            .contains("HearthPinPad")
            && !closing.contains("HearthPicker") && !closing.contains("Play") && !closing.contains("Search")
            && closing.contains("Text(HearthStopWords.allDone)") && closing.contains("Text(HearthStopWords.askMore)")
            && closing.contains("if end.placeSaved {") && closing.contains(".allowsHitTesting(false)")
            && closing.contains(".onTapGesture {}")
            && dqiGate.contains("if userSessionManager.state == .signedIn, stopEnd.closing != .none {") && dqiGate
            .contains("HearthStopClosing()")
    }()
)
check(
    "stop end: drawn to order DPZ's picked render closing-2: its house cut from the render, the cream ground, the pill at the top (DQI)",
    FileManager.default.fileExists(atPath: root + "/Shared/Resources/Assets.xcassets/HearthClosingHouse.imageset/HearthClosingHouse@3x.png")
        && body(of: "struct HearthStopClosing", in: dqiEnd).contains("Image(\"HearthClosingHouse\")")
        && body(of: "struct HearthStopClosing", in: dqiEnd).contains("HearthCanvas()")
        && dqiEnd.contains("closing-2")
)
check(
    "stop end: a refused Play swaps Play for line 51's lines at once; a film's end asks the rows again so nothing-fits is read (lines 51 and 52, DQI)",
    body(of: "private func refused(", in: dqiEnd).contains("HearthStopFit.shared.askNow()")
        && body(of: "static func nextPlaysByItself(", in: dqiEnd).contains("HearthStopFit.shared.askNow()")
        && dqgShelf.contains("HearthStopEnd.shared.shelfNothingFits = nothing")
)
check(
    "stop end: the HWEND lines exist only in Debug; no new launch argument (DQI)",
    {
        let outside = dqiEnd.components(separatedBy: "#if DEBUG")
            .enumerated()
            .map { i, part in i == 0 ? part : (part.components(separatedBy: "#endif").dropFirst().joined(separator: "#endif")) }
            .joined()
        return !outside.contains("HWEND") && dqiEnd.contains("HWEND") && !dqiEnd.contains("UserDefaults.standard.double(forKey: \"hw")
    }()
)

// Order DUM [via Ultra]: a fresh seed made on the house's Wi-Fi goes through the public name.
let dumSeed = sources["HearthSeed.swift"] ?? read("Hearth/App/HearthSeed.swift")
let dumNoLan = URL(string: "http://127.0.0.1:9")! // the house's lan_url placeholder since order CYT (NO_LAN)
let dumPublic = URL(string: "https://media.example.test")!
check(
    "seed: the placeholder as lan_url and home true, the seed's address is the public one; away the same (DUM)",
    HearthSeedRule.address(lan: dumNoLan, public: dumPublic, home: true) == dumPublic
        && HearthSeedRule.address(lan: dumNoLan, public: dumPublic, home: false) == dumPublic
        && HearthSeedRule.address(lan: URL(string: "http://10.0.0.2:8096")!, public: dumPublic, home: true) == dumPublic
)
check(
    "seed: HearthSeed asks the rule and never the LAN address; the LAN only by HearthHome.check's proof (DUM)",
    dumSeed.contains("HearthSeedRule.address(lan: a.lanURL, public: a.publicURL, home: home)")
        && !dumSeed.contains("home ? a.lanURL") && !dumSeed.contains("currentURL: a.lanURL")
        && (sources["HearthPlay.swift"] ?? read("Hearth/App/HearthPlay.swift"))
        .contains("HearthHomeRule.isHome(answerID: answerID, serverID: serverID)")
)
check(
    "seed: a failed seed drops the stored session the new token replaced (token, user row, seeded mark), the household kept (DUM)",
    {
        let d = body(of: "static func discardReplaced(", in: dumSeed)
        let s = body(of: "static func seed(_ a: TokenAnswer, home: Bool, device: String)", in: dumSeed)
        return s.contains("await discardReplaced(a)") && s.contains("throw error")
            && d.contains("-accessToken") && d.contains("users.removeAll") && d.contains("removeObject(forKey: seededForKey)")
            && !d.contains("household") && !d.contains("HearthHome.forget")
    }()
)

// MARK: order DVQ, the fixes of walk DVF

let dvqShelf = read("Hearth/App/HearthStopShelf.swift")
let dvqSwitch = read("Hearth/App/HearthSwitch.swift")
let dvqStop = read("Hearth/App/HearthStop.swift")
let dvqPin = read("Hearth/App/HearthStopPin.swift")
let dvqEnd = read("Hearth/App/HearthStopEnd.swift")
let dvqSearch = read("Shared/Views/SearchView.swift")
check(
    "stop DVQ: line 51's two lines stand on a card, the first in title type, both at the phone's text size and never cut (step 247, DVQ)",
    dvqShelf.contains(".font(.title2.weight(.bold))") && dvqShelf.contains(".font(.title3.weight(.medium))")
        && dvqShelf.contains(".background(HearthPalette.card, in: RoundedRectangle(cornerRadius: 14))")
        && dvqShelf.contains(".environment(\\.colorScheme, .light)")
)
check(
    "stop DVQ: Search's suggestions list only what fits the stop time (step 242, DVQ)",
    dvqSearch.contains("ForEach(viewModel.suggestions.filter { hearthFit.fits($0) })")
        && dvqSearch.contains("private var hearthFit = HearthStopFit.shared")
)
check(
    "stop DVQ: before a house PIN the stop part lists nothing and reads Pick a level first. (step 260, DVQ)",
    HearthStopRule.under(family: false, pinned: false, standing: nil) == HearthStopWords.levelFirst
        && dvqStop.contains("let family = other != nil || ((r?.family ?? false) && (r?.pinSet ?? false))")
)
check(
    "stop DVQ: with nothing connected the pill, the time left and the shelf read the kept stop time; a sign-out forgets the last answer (step 261, DVQ)",
    dvqSwitch.contains("if let r = sw.shown {") && dvqShelf.contains("let at = HearthSwitch.shared.shown?.stop?.at")
        && dvqShelf.contains("if let s = sw.shown?.stop,") && dvqSwitch.contains("HearthStopEnd.keptOnDisk()")
        && dvqSwitch.contains("UserDefaults.standard.removeObject(forKey: Self.lastKey)")
        && dvqEnd.contains("static func keptOnDisk()") && dvqStop.contains("static func seed(offset o: TimeInterval)")
)
check(
    "stop DVQ: the level pad, the stop pad and the clock each draw an anchor the sheet scrolls to (step 233, DVQ)",
    dvqPin.contains("struct HearthPadEnd: View") && dvqSwitch.contains("HearthPadEnd(id: \"level\")")
        && dvqStop.contains("HearthPadEnd(id: padKey + \".clock\")")
        && dvqStop.contains("HearthPadEnd(id: padKey + String(Int(ask.at ?? 0)))")
        && dvqSwitch.contains("proxy.scrollTo(id, anchor: .bottom)")
)

// MARK: - Order DHC: the guide as a time grid on the iPad (USER-SCRIPT.md Job 10 items 4 to 6, section 4 line 33, section

// 5e group V) [via Engineer]

var dhcCal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = dhaTZ
    return c
}()

func dhcRow(_ p: [HearthGuideProgramme], _ h: Int, _ m: Int, opened: Date = dhaAt(19, 18)) -> HearthGridRow {
    HearthGridRule.row(p, now: dhaAt(h, m), opened: opened, calendar: dhcCal)
}

func dhcBlocks(_ r: HearthGridRow) -> [HearthGridBlock] {
    if case let .blocks(b, _) = r {
        return b
    }
    return []
}

func dhcTail(_ r: HearthGridRow) -> Date?? {
    if case let .blocks(_, t) = r {
        return .some(t)
    }
    return nil
}

let dhcGrid = read("Hearth/App/HearthGuideGrid.swift")
let dhcGuide = read("Hearth/App/HearthGuide.swift")
let dhcLive = read("Hearth/App/HearthLive.swift")
let dhcOpened = dhaAt(19, 18)

check(
    "grid: the script's words, letter for letter (line 33: nothing listed yet, not on yet, a time to a time) (DHC)",
    script.contains("\"\(HearthGridWords.nothingListed)\"") && script.contains("\"\(HearthGridWords.notOnYet)\"")
        && script.contains("\"\(HearthGridWords.span(dhaAt(19, 30), dhaAt(21, 15), timeZone: dhaTZ))\"")
        && script.contains("\"\(HearthGuideWords.noGuide)\"")
)
check(
    "grid: it opens on the half hour that holds the clock, and nothing earlier can be reached (step 209, DHC)",
    HearthGridRule.start(opened: dhaAt(19, 18), calendar: dhcCal) == dhaAt(19, 0)
        && HearthGridRule.start(opened: dhaAt(19, 45), calendar: dhcCal) == dhaAt(19, 30)
        && HearthGridRule.start(opened: dhaAt(19, 30), calendar: dhcCal) == dhaAt(19, 30)
        && HearthGridRule.x(dhaAt(19, 0), opened: dhcOpened, calendar: dhcCal) == 0
)
check(
    "grid: the times across the top, one each half hour, the last no more than 12 hours past the clock (steps 208, 209, DHC)",
    HearthGridRule.times(opened: dhcOpened, calendar: dhcCal).first == dhaAt(19, 0)
        && HearthGridRule.times(opened: dhcOpened, calendar: dhcCal).count == 25
        && HearthGridRule.times(opened: dhcOpened, calendar: dhcCal).last! <= dhcOpened.addingTimeInterval(12 * 3600)
        && HearthGridRule.end(opened: dhcOpened) == dhcOpened.addingTimeInterval(12 * 3600)
        && zip(
            HearthGridRule.times(opened: dhcOpened, calendar: dhcCal),
            HearthGridRule.times(opened: dhcOpened, calendar: dhcCal).dropFirst()
        )
        .allSatisfy { $1.timeIntervalSince($0) == 1800 }
        && HearthGridRule.times(opened: dhcOpened, calendar: dhcCal).map { HearthGuideRule.clock($0, timeZone: dhaTZ) }.prefix(2) == [
            "7:00 PM",
            "7:30 PM"
        ]
)
check(
    "grid: a block is as wide as its time: half an hour 150 points, the grid 12 hours and the opening's minutes wide (DHC)",
    HearthGridRule.x(dhaAt(19, 30), opened: dhcOpened, calendar: dhcCal) == 150
        && HearthGridRule.width(opened: dhcOpened, calendar: dhcCal) == (12 * 60 + 18) * 5
)
check(
    "grid: which block is on now: the one the present time is inside plays, a later one opens its card (steps 211, 213, DHC)",
    dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 0)], 19, 18)).map(\.onNow) == [true, false]
        && HearthGridRule.tap(dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30)], 19, 18))[0], now: dhaAt(19, 18)) == .play
        && HearthGridRule.tap(
            dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 0)], 19, 18))[1],
            now: dhaAt(19, 18)
        ) == .card
)
check(
    "grid: a programme begun before the grid is drawn from its first half hour; one past the edge to the edge; none after it (DHC)",
    dhcBlocks(dhcRow([dhaP("A", nil, 18, 30, 19, 30)], 19, 18)).first?.from == dhaAt(19, 0)
        && dhcBlocks(dhcRow([dhaP("A", nil, 18, 30, 19, 30)], 19, 18)).first?.start == dhaAt(18, 30)
        && {
            let late = HearthGuideProgramme(
                title: "L",
                episode: nil,
                start: dhcOpened.addingTimeInterval(12 * 3600 - 60),
                end: dhcOpened.addingTimeInterval(13 * 3600)
            )
            let after = HearthGuideProgramme(
                title: "X",
                episode: nil,
                start: dhcOpened.addingTimeInterval(12 * 3600 + 60),
                end: dhcOpened.addingTimeInterval(14 * 3600)
            )
            let r = dhcRow([HearthGuideProgramme(title: "A", episode: nil, start: dhaAt(19, 0), end: late.start), late, after], 19, 18)
            return dhcBlocks(r).map(\.title) == ["A", "L"] && dhcBlocks(r).last?.to == HearthGridRule.end(opened: dhcOpened)
                && dhcTail(r) == .some(nil)
        }()
)
check(
    "grid: a channel with no listing, one run out, or nothing on now: the no-guide words across the whole row (steps 214, 218, DHC)",
    dhcRow([], 19, 18) == .noGuide && dhcRow([dhaP("A", nil, 18, 0, 19, 0)], 19, 18) == .noGuide
        && dhcRow([dhaP("A", nil, 20, 0, 21, 0)], 19, 18) == .noGuide
        && dhcGrid.contains("Text(HearthGuideWords.noGuide)") && dhcGrid.contains(".frame(width: visible)")
)
check(
    "grid: where a row's listing ends before the edge, Nothing listed yet. from its end; a tap there plays nothing (step 215, DHC)",
    dhcTail(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 45)], 19, 18)) == .some(dhaAt(20, 45))
        && dhcGrid.contains("Text(HearthGridWords.nothingListed)") && dhcGrid.contains(".onTapGesture {}")
)
check(
    "grid: the 12 hours: the house is asked twelve hours ahead and the grid draws no programme past them (guide plan assumption 5, DHC)",
    HearthGuideRule.hoursAhead == 12 * 3600 && HearthGridRule.end(opened: dhcOpened).timeIntervalSince(dhcOpened) == HearthGuideRule
        .hoursAhead
)
check(
    "grid: a channel of one series reads the episode's name on a block where it has one, the title where not (step 216, DHC)",
    dhcBlocks(dhcRow([dhaP("S", "Ep one", 19, 0, 19, 30), dhaP("S", nil, 19, 30, 20, 0)], 19, 18)).map(\.name) == ["Ep one", "S"]
)
check(
    "grid: a channel of many titles reads each title on its block, and the episode's name is on the card (DHC)",
    dhcBlocks(dhcRow([dhaP("S", "Ep one", 19, 0, 19, 30), dhaP("T", "Ep two", 19, 30, 20, 0)], 19, 18)).map(\.name) == ["S", "T"]
        && HearthGridRule.card(
            dhcBlocks(dhcRow([dhaP("S", "Ep one", 19, 0, 19, 30), dhaP("T", "Ep two", 19, 30, 20, 0)], 19, 18))[1],
            channel: "C",
            timeZone: dhaTZ
        )
        == ["T", "Ep two", "C", "7:30 PM to 8:00 PM", "Not on yet."]
)
check(
    "grid: a later block's card: the title, the channel, a time to a time and Not on yet., no button (step 213, DHC)",
    HearthGridRule.card(
        dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 21, 15)], 19, 18))[1],
        channel: "C",
        timeZone: dhaTZ
    )
        == ["B", "C", "7:30 PM to 9:15 PM", "Not on yet."]
        && !body(of: "private func cardView", in: dhcGrid).isEmpty && !body(of: "private func cardView", in: dhcGrid)
        .contains("Button(") && dhcGrid.components(separatedBy: "Button(").count == 2 && dhcGrid
        .contains(".onTapGesture { card = nil }")
)
check(
    "grid: it follows the clock: past a programme's end the next block is on now and plays, the ended one gone (step 217, DHC)",
    dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 0)], 19, 30)).map(\.title) == ["B"]
        && dhcBlocks(dhcRow([dhaP("A", nil, 19, 0, 19, 30), dhaP("B", nil, 19, 30, 20, 0)], 19, 30))[0].onNow
        && HearthGridRule.tickSeconds <= 30 && dhcGrid.contains("try? await Task.sleep(for: .seconds(HearthGridRule.tickSeconds))")
)
check(
    "grid: open, it asks the house again each minute and keeps what it has when an ask fails (step 218, DHC)",
    HearthGridRule.askAgainSeconds <= 60 && dhcGrid.contains("await guide.refresh(channelIDs:")
        && dhcGuide.contains("replacing: true, keepOnFailure: true") && dhcGuide.contains("if failed, keepOnFailure {")
)
check(
    "grid: the iPad has the grid, the iPhone keeps the list, whichever way each is held (line 33, DHC)",
    HearthGridRule.grid(pad: true) && !HearthGridRule.grid(pad: false)
        && dhcLive.contains("HearthGridRule.grid(pad: UIDevice.current.userInterfaceIdiom == .pad)")
        && dhcLive.contains(": HearthLiveGuideList(viewModel: viewModel")
)
check(
    "grid: a channel at the side, a block on now and a row with no guide play the channel; nothing else does (steps 211, 212, 214, DHC)",
    dhcGrid.contains("HearthGridChannel(entry: entry, upright: upright) { play(entry) }")
        && dhcGrid.contains(".onTapGesture { play(entry) }") && dhcGrid.contains("case .play:\n            play(entry)")
        && dhcGrid.components(separatedBy: "playMedia(intent:").count == 2
)
check(
    "grid: the present time is a line down the grid with no word (line 33, DHC)",
    dhcGrid.contains("HearthPalette.ember\n                                        .frame(width: 2")
        && dhcGrid.contains(".offset(x: CGFloat(HearthGridRule.x(now, opened: opened)) - 1)")
)
check(
    "grid: in Family mode the grid closes to line 29's sentence, a card with it, and lets go of every listing (step 220, DHC)",
    dhcGrid.contains("Text(HearthLiveWords.familyLink)") && dhcGrid.contains("card = nil\n                    guide.forget()")
        && dhcGrid.contains("HearthGuideRule.shown(family: r.family, pinned: r.pinned)")
)
check(
    "grid: nothing of it is kept on the device and no Record or reminder is drawn (steps 219, 224, DHC)",
    !dhcGrid.contains("UserDefaults") && !dhcGrid.contains("FileManager") && !dhcGrid.contains(".write(")
        && !dhcGrid.contains("Defaults[") && !dhcGrid.lowercased().contains("record") && !dhcGrid.lowercased().contains("remind")
)
check(
    "grid: the Debug lines carry counts and times only (DHC)",
    dhcGrid.contains("HWLIVE grid draw rows=") && !dhcGrid.contains("title=") && !dhcGrid.contains("name=")
)

// MARK: - Order EDV: the fails of walk EDT (steps 210, 220, 221) [via Ultra]

let edvPaging = read("Shared/Objects/PagingLibrary/PagingLibraryView/PagingLibraryView.swift")
let edvItem = read("Shared/Views/ItemView/ItemView.swift")
check(
    "library alert: none over Live TV, none when the house did not answer, upstream's elsewhere (steps 220, 224, EDV)",
    !HearthLiveRule.libraryAlert(live: true, noAnswer: false) && !HearthLiveRule.libraryAlert(live: false, noAnswer: true)
        && HearthLiveRule.libraryAlert(live: false, noAnswer: false)
        && HearthLiveRule.noAnswer(URLError(.cannotConnectToHost)) && HearthLiveRule.noAnswer(URLError(.notConnectedToInternet))
        && !HearthLiveRule.noAnswer(URLError(.badServerResponse)) && !HearthLiveRule.noAnswer(nil)
        && edvPaging.contains(".errorMessage(HearthLiveRule.libraryAlert(") && !edvPaging.contains(".errorMessage($viewModel.error)")
)
check(
    "item page: a live channel's page closes in Family mode, its bar and menu with it; Family asks the page again (step 221, EDV)",
    HearthLiveRule.pageCloses(family: true, isLive: true) && !HearthLiveRule.pageCloses(family: false, isLive: true)
        && !HearthLiveRule.pageCloses(family: true, isLive: false)
        && HearthLiveRule.askPageAgain(family: true) && !HearthLiveRule.askPageAgain(family: false)
        && edvItem.contains("HearthHiddenPage(itemID: provider.item.id, live: true) { content }")
        && edvItem.contains("pageFailed: viewModel.state == .error || hearthCloses")
        && edvItem.contains("(overflow.isEmpty && menu.isEmpty) || hearthCloses")
        && edvItem.contains(".onChange(of: hearthSwitch.generation)")
)
check(
    "grid: a press and hold on a channel at the side hearts it or takes the heart off; the iPad's guide has no three-dot button (step 210, EDV)",
    dhcGrid.contains(".contextMenu {") && dhcGrid.contains("session.setFavorite(entry, to: !hearted)")
        && dhcGrid.contains("HearthGridWords.heartOff : HearthGridWords.heartOn")
        && HearthLiveRule.libraryMenuHidden(live: true, pad: true) && !HearthLiveRule.libraryMenuHidden(live: true, pad: false)
        && !HearthLiveRule.libraryMenuHidden(live: false, pad: true)
)

// MARK: - Order FZG: About, the build, its source and the notices [via Ultra]

let fzgPage = read("Hearth/App/HearthAbout.swift")
let fzgRules = read("Hearth/App/HearthAboutRules.swift")
let fzgSettings = read("Shared/Views/SettingsView/SettingsView.swift")
let fzgMaker = read("Hearth/Notices/make_notices.py")
let fzgProject = read("Swiftfin.xcodeproj/project.pbxproj")
func fzgCode(_ text: String) -> String {
    text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
}

check(
    "about: the page's words (FZG)",
    HearthAboutWords.builtOn == "Built on Swiftfin. Plays with mpv and FFmpeg."
        && HearthAboutWords.sourceLine == "The source of this build:"
        && HearthAboutWords.sourceText == "github.com/bamford-inc/hearth-watch-ios"
        && HearthAboutWords.sourceURL == "https://" + HearthAboutWords.sourceText
        && HearthAboutWords.build("37") == "Build 37" && HearthAboutWords.version("1.0.0") == "Version 1.0.0"
)
check(
    "about: the only address in the page's code is the fork's; no household word (FZG)",
    fzgCode(fzgPage + fzgRules).components(separatedBy: "https://").count == 2
        && !fzgCode(fzgPage + fzgRules).contains("http://")
        && !["household", "Hearth and Home", "server", "house."].contains { fzgCode(fzgPage + fzgRules).contains("\"" + $0) }
)
check(
    "about: the version and build come from the bundle, never typed (FZG)",
    fzgPage.contains("forInfoDictionaryKey: \"CFBundleVersion\"")
        && fzgPage.contains("forInfoDictionaryKey: \"CFBundleShortVersionString\"")
)
check(
    "about: one row added to upstream's Settings, on every profile (FZG)",
    fzgSettings.components(separatedBy: "HearthAboutSection()").count == 2
        && !body(of: "struct HearthAboutSection", in: fzgPage).contains("HearthHousehold")
)
let fzgSample = """
{"pins": 2, "notices": [
 {"id": "pkg.a", "kind": "package", "name": "a", "version": "1.0.0", "revision": "0123456789", "licence": "MIT", "file": "LICENSE", "text": "x"},
 {"id": "pkg.b", "kind": "package", "name": "b", "version": "2.0.0", "revision": "0123456789", "licence": "No licence file at this pin", "file": "-", "text": "y"},
 {"id": "inside.app", "kind": "inside", "name": "Hearth Watch and Swiftfin", "version": "", "revision": "", "licence": "MPL-2.0", "file": "LICENSE.md", "text": "z"}
]}
"""
let fzgParsed = HearthAboutRule.parse(fzgSample.data(using: .utf8))
check(
    "about: the notices file is whole only with one package notice per pin (FZG)",
    fzgParsed.map { HearthAboutRule.whole($0) && HearthAboutRule.packages($0).count == 2 && HearthAboutRule.inside($0).count == 1 } == true
        && HearthAboutRule.parse(fzgSample.replacing("\"pins\": 2", with: "\"pins\": 3").data(using: .utf8))
        .map { HearthAboutRule.whole($0) } == false
        && HearthAboutRule.parse(Data("{}".utf8)) == nil
        && fzgParsed.map { HearthAboutRule.identifier($0.notices[0]) } == "hw.about.pkg.a"
        && fzgParsed.map { HearthAboutWords.detail($0.notices[2]) } == "MPL-2.0"
)
check(
    "about: the notices are made at build time from Package.resolved, a checkout off its pin fails the build (FZG)",
    fzgProject.contains("C6E0A1000000000000000010 /* Write Hearth Notices */,")
        && fzgProject.contains("Hearth/Notices/make_notices.py")
        && fzgMaker.contains("Package.resolved") && fzgMaker.contains("rev-parse") && fzgMaker.contains("not at its pin")
        && fzgMaker.contains("No licence file at this pin") && fzgMaker.contains("sys.exit(1)")
)

check(
    "about: a licence's hard wraps are joined, its list items and copyright lines kept (FZG)",
    HearthAboutRule.reflow("Permission is hereby granted,\nfree of charge.") == "Permission is hereby granted, free of charge."
        && HearthAboutRule.reflow("Copyright (c) 2020 A\nCopyright (c) 2021 B") == "Copyright (c) 2020 A\nCopyright (c) 2021 B"
        && HearthAboutRule.reflow("Conditions:\n1. Keep the notice.\n2. Keep the\nlist.") == "Conditions:\n1. Keep the notice.\n2. Keep the list."
        && HearthAboutRule.reflow("----- NOTICE -----\nApache") == "----- NOTICE -----\nApache"
        && HearthAboutRule.paragraphs("A\nb\n\nC") == ["A b", "C"]
)

// Order GAO [via Engineer]: the name card, section 4 line 62 and section 5h group AA (steps 278 to 284).
let gaoLine62 = script.components(separatedBy: "\n## 4.")
    .dropFirst()
    .joined()
    .components(separatedBy: "\n62. **The name card.**")
    .dropFirst()
    .first?
    .components(separatedBy: "\n63. ")
    .first ?? ""
let gao5h = script.components(separatedBy: "### 5h.").dropFirst().joined()
func gaoStep(_ n: Int) -> String {
    gao5h.components(separatedBy: "\n").first { $0.hasPrefix("\(n). ") } ?? ""
}

check(
    "name card: line 62 and steps 278 to 284 read from the script (GAO)",
    !gaoLine62.isEmpty && !gaoStep(278).isEmpty && !gaoStep(284).isEmpty
)
check(
    "name card: line 62 holds every sentence the card draws (GAO)",
    [
        HearthNameWords.title,
        HearthNameWords.help,
        HearthNameWords.button,
        HearthNameWords.badName,
        HearthNameWords.noHouse,
        HearthNameWords.full,
        HearthNameWords.haveCode,
        HearthNameWords.about
    ].allSatisfy { gaoLine62.contains("\"" + $0 + "\"") }
)
check(
    "name card: step 278's words (GAO)",
    quotes(gaoStep(278)) == [HearthNameWords.title, HearthNameWords.help, HearthNameWords.button],
    quotes(gaoStep(278)).joined(separator: " | ")
)
check("name card: step 279's words (GAO)", quotes(gaoStep(279)) == [HearthNameWords.haveCode, HearthNameWords.about])
check("name card: step 280's words (GAO)", quotes(gaoStep(280)) == [HearthNameWords.button, HearthNameWords.badName])
check("name card: step 281's words (GAO)", quotes(gaoStep(281)) == [HearthNameWords.button, HearthNameWords.noHouse])
check("name card: step 282's words (GAO)", quotes(gaoStep(282)) == [HearthNameWords.button, HearthNameWords.full])
check(
    "name card: step 283 opens step 58's card (GAO)",
    quotes(gaoStep(283)) == [HearthNameWords.haveCode, HearthWords.codeTitle] && gaoStep(283).contains("step 58")
)
check("name card: step 284's words (GAO)", quotes(gaoStep(284)) == [HearthNameWords.button, HearthNameWords.asked])
check(
    "name card: no sentence carries Jellyfin, Swiftfin, server, token, transcode or policy (GAO)",
    ![
        HearthNameWords.title,
        HearthNameWords.help,
        HearthNameWords.button,
        HearthNameWords.haveCode,
        HearthNameWords.about,
        HearthNameWords.badName,
        HearthNameWords.noHouse,
        HearthNameWords.full,
        HearthNameWords.asked,
        HearthNameWords.back
    ]
        .contains { w in banned.contains { w.lowercased().contains($0.lowercased()) } }
)
// the house's rule, case for case with media_people.py's tests (order GAE)
let gaoGood = [
    "walkout",
    "Mary Ann",
    "O'Brien",
    "O\u{2019}Brien",
    "Jean-Luc",
    "  Ann  ",
    "Zoë",
    String(repeating: "a", count: 24),
    "José María"
]
let gaoBad = ["", "   ", String(repeating: "a", count: 25), "Walk3r", "a<b", "a_b", "Hi!", "- '", "a\nb", "A.B", "12"]
check(
    "name rule: good names are taken, trimmed (GAO)",
    gaoGood.allSatisfy { HearthNameRule.clean($0) != nil } && HearthNameRule.clean("  Ann  ") == "Ann"
)
check("name rule: bad names are refused before anything is sent (GAO)", gaoBad.allSatisfy { HearthNameRule.clean($0) == nil })
check(
    "name rule: the button is greyed until the field holds a letter (GAO)",
    !HearthNameRule.buttonOn("") && !HearthNameRule.buttonOn("   ") && !HearthNameRule.buttonOn("12") && HearthNameRule.buttonOn("a")
        && HearthNameRule.buttonOn("Walk3r")
)
let gaoTok = String(repeating: "x", count: 43)
check(
    "ask: a 200 with a waiting token is the asked screen and the token kept; nothing else is (GAO)",
    { () -> Bool in
        let o = HearthAskRule.outcome(
            status: 200,
            data: Data("{\"token\":\"\(gaoTok)\",\"words\":[\"maple\",\"lantern\"],\"state\":\"waiting\"}".utf8)
        )
        return o.0 == .asked && o.1 == gaoTok
    }()
        && HearthAskRule.token(status: 200, data: Data("{\"error\":\"x\"}".utf8)) == nil
        && HearthAskRule.token(status: 200, data: Data("{\"token\":\"short\",\"state\":\"waiting\"}".utf8)) == nil
        && HearthAskRule.token(status: 200, data: Data("{\"token\":\"\(gaoTok)\",\"state\":\"in\"}".utf8)) == nil
        && HearthAskRule.token(status: 201, data: Data("{\"token\":\"\(gaoTok)\",\"state\":\"waiting\"}".utf8)) == nil
)
check(
    "ask: answers read by code: 400 the name line, 429 the full line, no answer or anything else the can't-reach line (GAO)",
    HearthAskRule.refusal(status: 400) == HearthNameWords.badName && HearthAskRule.refusal(status: 429) == HearthNameWords.full
        && [0, 401, 404, 500, 502, 503].allSatisfy { HearthAskRule.refusal(status: $0) == HearthNameWords.noHouse }
)
check(
    "ask: the body is the name, the phone's id and its kind, nothing else (GAO)",
    HearthAskRule.body(name: "Ann", device: "d", model: "iPhone") == ["name": "Ann", "device": "d", "device_name": "iPhone"]
)
check(
    "first screen: a kept ask is the asked screen, never the name card again; the code card only when asked for (GAO)",
    HearthFirstRule.screen(asking: false, wantsCode: false) == .nameCard && HearthFirstRule.screen(asking: true, wantsCode: false) == .asked
        && HearthFirstRule.screen(asking: false, wantsCode: true) == .codeCard
)
let gaoCard = sources["HearthNameCard.swift"] ?? ""
let gaoGate = sources["HearthGate.swift"] ?? ""
let gaoSend = body(of: "static func send(", in: gaoCard)
check(
    "ask: sent to the house's public name only, with no token, on an ephemeral session (GAO)",
    gaoSend.contains("HearthLink.tunnel.appending(path: \"media/ask\")") && !gaoSend.contains("HearthLink.base")
        && !gaoSend.contains("HearthLink.lan") && !gaoSend.contains("Authorization") && gaoSend.contains("configuration: .ephemeral")
)
check(
    "ask: the token is kept with setOwn in the app's own group, and only there (GAO)",
    gaoSend.contains("HearthKeychain.setOwn(HearthAskKeys.tokenItem, token)")
        && sources.filter { $0.value.contains("HearthAskKeys.tokenItem") }.keys.sorted() == [
            "HearthGate.swift",
            "HearthNameCard.swift",
            "HearthOutside.swift"
        ] // order GAP: the kept token read there too
)
check(
    "ask: no log line carries the name or the token (GAO)",
    !gaoCard.components(separatedBy: "\n")
        .contains {
            $0
                .contains("HearthLog.line(") &&
                ($0.contains("\\(name") || $0.contains("\\(token") || $0.contains("\\(typed") || $0.contains("\\(value"))
        }
        && HearthLog.scrub(gaoTok.replacing("x", with: "Ab")) == "<hidden>"
)
check(
    "ask: the HWASK line is Debug only (GAO)",
    gaoCard.contains("#if DEBUG\n        NSLog(\"%@\", \"HWASK sent status=") && gaoCard.components(separatedBy: "HWASK").count == 2
)
check(
    "gate: no household decides by HearthFirstRule with the kept ask; the household path is unchanged (GAO)",
    gaoGate.contains("HearthFirstRule.screen(asking: asking, wantsCode: wantsCode)")
        && gaoGate.contains("guard let m = household.current() else {")
        && gaoGate.contains("case .nameCard:") && gaoGate.contains("case .asked:")
        && gaoGate.contains("HearthCodeBack { model.backToNameCard() }")
)
check(
    "name card: the two quiet taps open the code card and About, nothing sent (GAO)",
    gaoCard.contains("model.showCodeCard()") && gaoCard.contains("HearthAboutPage()")
        && body(of: "func showCodeCard()", in: gaoGate).contains("screen = .codeCard")
        && !body(of: "func showCodeCard()", in: gaoGate).contains("URLRequest")
)

// Order GAP [via Ultra]: the calm line for a person outside the house, section 4 lines 63 to 65 and section 5h groups AB
// (steps 285 to 293) and AF (steps 320 to 324).
func gapLine(_ n: Int) -> String {
    script.components(separatedBy: "\n## 4.")
        .dropFirst()
        .joined()
        .components(separatedBy: "\n\(n). **")
        .dropFirst()
        .first?
        .components(separatedBy: "\n\(n + 1). ")
        .first ?? ""
}

let gapL63 = gapLine(63), gapL64 = gapLine(64), gapL65 = gapLine(65)
check(
    "calm line: lines 63, 64 and 65 and steps 285, 292, 316 and 320 read from the script (GAP)",
    !gapL63.isEmpty && !gapL64.isEmpty && !gapL65.isEmpty && !gaoStep(285).isEmpty && !gaoStep(320).isEmpty
)
check(
    "calm line: line 63 holds the asked screen's words (GAP)",
    [HearthOutsideWords.asked, HearthOutsideWords.yourWords, HearthOutsideWords.nothingElse, HearthOutsideWords.about]
        .allSatisfy { gapL63.contains("\"" + $0 + "\"") }
)
check(
    "calm line: step 285's words, in order (GAP)",
    quotes(gaoStep(285)) == [
        HearthOutsideWords.asked,
        HearthOutsideWords.yourWords,
        HearthOutsideWords.nothingElse,
        HearthOutsideWords.about
    ],
    quotes(gaoStep(285)).joined(separator: " | ")
)
check(
    "calm line: line 64 and step 316 hold the not-open words (GAP)",
    gapL64.contains("\"" + HearthOutsideWords.shutTitle + "\"") && gapL64.contains("\"" + HearthOutsideWords.shutBody + "\"")
        && Array(quotes(gaoStep(316)).prefix(2)) == [HearthOutsideWords.shutTitle, HearthOutsideWords.shutBody]
)
check(
    "calm line: line 65 and step 320 hold the full line and OK (GAP)",
    gapL65.contains("\"" + HearthOutsideWords.full + "\"") && gapL65.contains("\"" + HearthOutsideWords.ok + "\"")
        && quotes(gaoStep(320)) == [HearthOutsideWords.full, HearthOutsideWords.ok]
)
check("calm line: step 292's ran-out line (GAP)", quotes(gaoStep(292)).first == HearthOutsideWords.ranOut)
check("calm line: line 63 reads again every 20 seconds (GAP)", gapL63.contains("every 20 seconds") && HearthOutsideRule.every == 20)
check(
    "calm line: no sentence carries Jellyfin, Swiftfin, server, token, transcode, policy or PIN (GAP)",
    [
        HearthOutsideWords.yourWords,
        HearthOutsideWords.nothingElse,
        HearthOutsideWords.shutTitle,
        HearthOutsideWords.shutBody,
        HearthOutsideWords.full,
        HearthOutsideWords.ranOut
    ]
        .allSatisfy { w in !["Jellyfin", "Swiftfin", "server", "token", "transcode", "policy", "PIN"].contains { w.contains($0) } }
)

func gapAsk(_ status: Int, _ json: String?) -> HearthAskState {
    HearthAskState.read(status: status, data: json.map { Data($0.utf8) })
}

check(
    "ask read: keyed on the house's state word and code, never its sentences (GAP)",
    gapAsk(200, #"{"state": "waiting", "words": ["maple", "lantern"]}"#) == .waiting(["maple", "lantern"])
        && gapAsk(200, #"{"state": "waiting", "words": ["one"]}"#) == .waiting([])
        && gapAsk(200, #"{"state": "in"}"#) == .letIn && gapAsk(200, #"{"state": "shut"}"#) == .shut
        && gapAsk(200, #"{"state": "later", "error": "The house has been asked."}"#) == .noAnswer
        && gapAsk(200, "not json") == .noAnswer && gapAsk(401, nil) == .gone(status: 401) && gapAsk(404, nil) == .gone(status: 404)
        && gapAsk(0, nil) == .noAnswer && gapAsk(503, #"{"state": "in"}"#) == .noAnswer
        && gapAsk(403, #"{"error": "The house has closed this sign-in for now."}"#) == .noAnswer
)
check(
    "ask read: the gate's move: waiting the asked screen, in the shelf, shut line 64, gone the name card (GAP)",
    HearthOutsideRule.next(.waiting(["a", "b"]), letIn: false) == .asked && HearthOutsideRule.next(.letIn, letIn: false) == .open
        && HearthOutsideRule.next(.shut, letIn: false) == .shut && HearthOutsideRule.next(.shut, letIn: true) == .shut
        && HearthOutsideRule.next(.letIn, letIn: true) == .open
)
check(
    "ask read: a waiting ask's 401 is step 292's ran-out card; a let-in person gone, or a 404, the plain card (GAP)",
    HearthOutsideRule.next(.gone(status: 401), letIn: false) == .nameCard(ranOut: true)
        && HearthOutsideRule.next(.gone(status: 404), letIn: false) == .nameCard(ranOut: false)
        && HearthOutsideRule.next(.gone(status: 401), letIn: true) == .nameCard(ranOut: false)
)
check(
    "ask read: no answer keeps the asked screen while waiting, and the kept shelf once let in (GAP)",
    HearthOutsideRule.next(.noAnswer, letIn: false) == .asked && HearthOutsideRule.next(.noAnswer, letIn: true) == .open
)
check(
    "ask read: the house's two words, else the kept ones (closed and opened with no answer, the same screen) (GAP)",
    HearthOutsideRule.words(.waiting(["maple", "lantern"]), kept: ["x", "y"]) == ["maple", "lantern"]
        && HearthOutsideRule.words(.noAnswer, kept: ["x", "y"]) == ["x", "y"] && HearthOutsideRule.words(.noAnswer, kept: []) == []
)

func gapSeat(_ status: Int, _ json: String?) -> HearthSeatAnswer {
    HearthSeatRule.answer(status: status, data: json.map { Data($0.utf8) })
}

check(
    "seat: only the house's free false holds a play back; 401 and 403 read the house again; else it plays (GAP)",
    gapSeat(200, #"{"free": false}"#) == .full && gapSeat(200, #"{"free": true}"#) == .play
        && gapSeat(503, #"{"error": "x"}"#) == .play && gapSeat(0, nil) == .play && gapSeat(200, "{}") == .play
        && gapSeat(403, nil) == .recheck && gapSeat(401, nil) == .recheck
)
let gapTok = #"{"user_id": "u1", "access_token": "a1", "lan_url": "http://10.0.0.5:8096", "public_url": "https://films.example", "server_id": "s1"}"#
let gapTokNoLan = #"{"user_id": "u1", "access_token": "a1", "public_url": "https://films.example", "server_id": "s1"}"#
let gapOut = TokenAnswer.parse(Data(gapTok.utf8), outside: true)
check(
    "token: a person outside the house is given no house address: lan_url ignored, the public name in both places (GAP)",
    gapOut?.lanURL.absoluteString == "https://films.example" && gapOut?.publicURL.absoluteString == "https://films.example"
        && TokenAnswer.parse(Data(gapTokNoLan.utf8), outside: true)?.publicURL.absoluteString == "https://films.example"
        && TokenAnswer.parse(Data(gapTokNoLan.utf8)) == nil
        && TokenAnswer.parse(Data(gapTok.utf8))?.lanURL.absoluteString == "http://10.0.0.5:8096"
)
let gapGate = sources["HearthGate.swift"] ?? ""
let gapOutsideFile = sources["HearthOutside.swift"] ?? ""
let gapDecide = body(of: "private func decide(why: String)", in: gapGate)
check(
    "gate: a let-in person's kept token is read at the house before any kept shelf is drawn (GAP)",
    (gapDecide.range(of: "if m.source == .outside {")?.lowerBound ?? gapDecide.endIndex)
        < (gapDecide.range(of: "let reach = HearthReach.shared")?.lowerBound ?? gapDecide.startIndex)
)
check(
    "gate: no house key, LAN proof or GET /media/server for a person outside the house (GAP)",
    gapDecide.contains("if m.source != .outside { // order GAP: a person outside the house is given no house address")
        && gapDecide.contains("if m.source != .outside { // order GAP: GET /media/server")
        && gapGate.contains("TokenAnswer.parse(data, outside: m.source == .outside)")
        && gapGate.contains("home: m.source != .outside && (HearthLink.home || HearthDebug.seedAtHome)")
        && (sources["HearthPlay.swift"] ?? "").contains("let lan: URL? = HearthOutside.isOutside ? nil :")
)
check(
    "outside: every call goes to the house's public name, with the kept token (GAP)",
    body(of: "static func call(_ path: String, token: String)", in: gapOutsideFile).contains("HearthLink.tunnel.appending(path: path)")
        && !gapOutsideFile.contains("HearthLink.base") && !gapOutsideFile.contains("HearthLink.lan")
)
check(
    "gate: lines 63 and 64 read again every 20 s while they show; a refused call reads the house again (GAP)",
    gapGate.contains("try? await Task.sleep(for: .seconds(HearthOutsideRule.every))")
        && gapGate.contains(".onReceive(NotificationCenter.default.publisher(for: HearthOutside.recheck))")
        && (sources["HearthSwitch.swift"] ?? "").contains("NotificationCenter.default.post(name: HearthOutside.recheck")
)
let gapPlay = read("Shared/Coordinators/Navigation/PlayMediaAction.swift")
check(
    "play: a person outside the house asks GET /media/seat before the player; full is line 65 in place of it (GAP)",
    gapPlay.contains("if HearthOutside.isOutside {") && gapPlay.contains("guard await HearthSeat.shared.ask() == .play else { return }")
        && body(of: "func ask() async -> HearthSeatAnswer", in: gapOutsideFile).contains("HearthOutside.call(\"media/seat\"")
        && gapGate.contains(".fullScreenCover(isPresented: $seat.full)")
)
check(
    "outside: the HWOUT and HWNET lines are Debug only (GAP)",
    gapOutsideFile.components(separatedBy: "#if DEBUG\n        NSLog(\"%@\", \"HWOUT ").count == 3
        && gapOutsideFile.contains("#if DEBUG\n/// Debug only: every request")
)
check(
    "outside: the kept token is never logged, and taken out keeps it (only a gone ask drops it) (GAP)",
    !gapOutsideFile.components(separatedBy: "\n")
        .contains { ($0.contains("HearthLog.line(") || $0.contains("NSLog(")) && $0.contains("\\(token") } && body(
            of: "static func drop()",
            in: gapOutsideFile
        ).contains("setOwn(HearthAskKeys.tokenItem, nil)")
        && !(gapGate.components(separatedBy: "        case .shut:\n")
            .dropFirst()
            .first?
            .components(separatedBy: "case let .nameCard")
            .first ?? "drop()").contains("drop()")
)

// Order GAQ [via Ultra]: People on the owner's House page, section 4 lines 66 and 67 and section 5h groups AC (steps 294 to
// 302) and AE (steps 313 to 319).
let gaqL66 = gapLine(66), gaqL67 = gapLine(67)
func gaqHas(_ text: String, _ words: [String]) -> Bool {
    words.allSatisfy { text.contains("\"" + $0 + "\"") }
}

check(
    "people: lines 66 and 67 and steps 294 to 300 and 313 to 318 read from the script (GAQ)",
    !gaqL66.isEmpty && !gaqL67.isEmpty && !gaoStep(294).isEmpty && !gaoStep(300).isEmpty && !gaoStep(313).isEmpty
        && !gaoStep(318).isEmpty
)
check(
    "people: line 66 holds the group's and the let-in sheet's words (GAQ)",
    gaqHas(gaqL66, [
        HearthPeopleWords.head, HearthPeopleWords.nobody, HearthPeopleWords.asking, HearthPeopleWords.askFirst,
        HearthPeopleWords.startLevel, HearthPeopleWords.letIn, HearthPeopleWords.cancel, HearthPeopleWords.addsPhone,
        HearthPeopleWords.ceiling, HearthPeopleWords.cantLetIn, HearthPeopleWords.letInTitle("<name>"),
        HearthPeopleWords.samePerson("<name>"), HearthPeopleWords.isLetIn("<name>"), HearthPeopleWords.takenOut,
        HearthPeopleWords.personLine(level: "Up to PG-13", devices: 1, gb: 12.4), HearthPeopleWords.month(0),
        HearthPeopleWords.foot(31.0), HearthPeopleWords.devices(2), "iPhone, asked 7:42 PM", "asked yesterday",
        "asked 3 days ago"
    ])
)
check(
    "people: line 67 holds a person's sheet's words (GAQ)",
    gaqHas(gaqL67, [
        HearthPeopleWords.level, HearthPeopleWords.lowerNever, HearthPeopleWords.takeOut,
        HearthPeopleWords.takeOutTitle("<name>"), HearthPeopleWords.takeOutBody, HearthPeopleWords.cancel,
        HearthPeopleWords.takenOut, HearthPeopleWords.openAgain, HearthPeopleWords.isOpenAgain("<name>"),
        HearthPeopleWords.cantChange
    ])
)
check(
    "people: step 294's words, and steps 296, 297, 298, 300 and 313 to 318 hold theirs (GAQ)",
    quotes(gaoStep(294)) == [HearthPeopleWords.head, HearthPeopleWords.nobody, HearthPeopleWords.asking, HearthPeopleWords.letInHead]
        && gaqHas(gaoStep(296), [
            HearthPeopleWords.letInTitle("<name>"),
            HearthPeopleWords.askFirst,
            HearthPeopleWords.level,
            HearthPeopleWords.letIn,
            HearthPeopleWords.cancel
        ])
        && gaoStep(296).contains("Little kids, Up to PG, Up to PG-13, Up to R and Unfiltered")
        && gaqHas(gaoStep(297), [HearthPeopleWords.isLetIn("<name>"), HearthPeopleWords.personLine(level: "Up to PG", devices: 1, gb: 0)])
        && gaqHas(gaoStep(298), [HearthPeopleWords.samePerson("<name>"), HearthPeopleWords.addsPhone, HearthPeopleWords.devices(2)])
        && gaqHas(gaoStep(300), [HearthPeopleWords.ceiling])
        && gaqHas(gaoStep(313), [HearthPeopleWords.level, HearthPeopleWords.lowerNever, HearthPeopleWords.takeOut])
        && gaqHas(gaoStep(314), [HearthPeopleWords.takeOutTitle("<name>"), HearthPeopleWords.takeOutBody, HearthPeopleWords.cancel])
        && gaqHas(gaoStep(315), [HearthPeopleWords.takenOut, HearthPeopleWords.openAgain])
        && gaqHas(gaoStep(318), [HearthPeopleWords.openAgain, HearthPeopleWords.isOpenAgain("<name>")]),
    quotes(gaoStep(294)).joined(separator: " | ")
)
check(
    "people: the five levels in step 19's order, the sheet opening on Up to PG-13 (GAQ)",
    HearthPeopleWords.levels == ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]
        && HearthPeopleWords.startLevel == "Up to PG-13" && gaqL66.contains("the tick on \"Up to PG-13\"")
)
check(
    "people: no sentence carries Jellyfin, Swiftfin, server, token, transcode, policy or PIN (GAQ)",
    [
        HearthPeopleWords.nobody, HearthPeopleWords.askFirst, HearthPeopleWords.addsPhone, HearthPeopleWords.ceiling,
        HearthPeopleWords.cantLetIn, HearthPeopleWords.lowerNever, HearthPeopleWords.takeOutBody, HearthPeopleWords.cantChange,
        HearthPeopleWords.isLetIn("x"), HearthPeopleWords.foot(1)
    ]
        .allSatisfy { w in !["Jellyfin", "Swiftfin", "server", "token", "transcode", "policy", "PIN"].contains { w.contains($0) } }
)

func gaqRow(
    _ id: String,
    _ name: String,
    _ state: HearthPeopleRow.State,
    level: String? = nil,
    devices: Int = 1,
    gb: Double = 0
) -> HearthPeopleRow {
    HearthPeopleRow(
        id: id,
        name: name,
        state: state,
        level: level,
        devices: devices,
        words: state == .waiting ? ["a", "b"] : [],
        monthGB: gb,
        asked: nil,
        deviceName: ""
    )
}

let gaqAsk = gaqRow("a1", "walkout", .waiting)
let gaqIn = gaqRow("person-out-1", "Walkout", .letIn, level: "Up to PG", devices: 2, gb: 1.84)
let gaqShut = gaqRow("person-out-2", "Other", .shut, level: "Up to R")
check(
    "people: nobody asking and nobody let in is one line and no head (GAQ)",
    HearthPeopleRule.parts(HearthPeopleList(rows: [], totalGB: 0)) == [.nobody]
)
check(
    "people: asks alone draw no Let in head and no foot; people alone no Asking head; the foot once a person is let in (GAQ)",
    HearthPeopleRule.parts(HearthPeopleList(rows: [gaqAsk], totalGB: 0)) == [.askingHead, .ask("a1")]
        && HearthPeopleRule.parts(HearthPeopleList(rows: [gaqIn], totalGB: 0)) == [.letInHead, .person("person-out-1"), .foot]
        && HearthPeopleRule.parts(HearthPeopleList(rows: [gaqIn, gaqAsk, gaqShut], totalGB: 0))
        == [.askingHead, .ask("a1"), .letInHead, .person("person-out-1"), .person("person-out-2"), .foot]
)
check(
    "people: a person's line is the owner's level, the devices and the month to one decimal; taken out reads Taken out (GAQ)",
    HearthPeopleRule.personLine(gaqIn) == "Up to PG, 2 devices, 1.8 GB this month"
        && HearthPeopleRule.personLine(gaqRow(
            "p",
            "P",
            .letIn,
            level: "Up to PG-13",
            gb: 12.4
        )) == "Up to PG-13, 1 device, 12.4 GB this month"
        && HearthPeopleRule.personLine(gaqRow("p", "P", .letIn, level: "Up to PG")) == "Up to PG, 1 device, 0.0 GB this month"
        && HearthPeopleRule.personLine(gaqShut) == "Taken out"
        && HearthPeopleWords.foot(31) == "People outside the house this month: 31.0 GB",
    HearthPeopleRule.personLine(gaqIn)
)
var gaqCal = Calendar(identifier: .gregorian)
gaqCal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let gaqNow = gaqCal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 21, minute: 5))!
func gaqAt(_ d: Int, _ h: Int, _ m: Int) -> Date {
    gaqCal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
}

check(
    "people: the ask's third line: the kind of device, then the time that day, yesterday, then days ago (GAQ)",
    HearthPeopleWords.asked(deviceName: "iPhone", at: gaqAt(6, 19, 42), now: gaqNow, calendar: gaqCal) == "iPhone, asked 7:42 PM"
        && HearthPeopleWords.asked(deviceName: "iPad", at: gaqAt(6, 9, 5), now: gaqNow, calendar: gaqCal) == "iPad, asked 9:05 AM"
        && HearthPeopleWords.asked(deviceName: "iPhone", at: gaqAt(5, 23, 59), now: gaqNow, calendar: gaqCal) == "iPhone, asked yesterday"
        && HearthPeopleWords.asked(deviceName: "", at: gaqAt(3, 8, 0), now: gaqNow, calendar: gaqCal) == "iPhone, asked 3 days ago",
    HearthPeopleWords.asked(deviceName: "iPhone", at: gaqAt(6, 19, 42), now: gaqNow, calendar: gaqCal)
)
check(
    "people: drawn and asked only on a phone the house marks: the admin mark's away figure, or the people mark (GAQ)",
    !HearthPeopleRule.shows([:]) && !HearthPeopleRule.shows(["people": false, "pin_set": true])
        && HearthPeopleRule.shows(["people": true]) && HearthPeopleRule.shows(["away_month_gb": 0.0])
)
let gaqJSON = """
{"people": [{"id": "a1", "name": "walkout", "state": "waiting", "level": null, "devices": 1, "words": ["honey", "peach"],
 "month_gb": 0.0, "asked": 1796612520, "device_name": "iPhone"},
 {"id": "person-out-1", "name": "walkout", "state": "in", "level": "Up to PG", "devices": 2, "words": [], "month_gb": 1.8},
 {"id": "person-out-2", "name": "Other", "state": "shut", "level": "Up to R", "devices": 1, "words": [], "month_gb": 0.4},
 {"id": "x", "name": "x", "state": "lost", "level": null, "devices": 0, "words": [], "month_gb": 0}], "total_gb": 2.2}
"""
let gaqList = HearthPeopleRule.parse(Data(gaqJSON.utf8))
check(
    "people: GET /media/people read by its rows' state words; an unknown state is left out (GAQ)",
    gaqList?.rows.map(\.id) == ["a1", "person-out-1", "person-out-2"] && gaqList?.asks.first?.words == ["honey", "peach"]
        && gaqList?.asks.first?.asked == Date(timeIntervalSince1970: 1_796_612_520) && gaqList?.totalGB == 2.2
        && gaqList?.row("person-out-2")?.state == .shut && gaqList?.row("person-out-1")?.asked == nil
        && HearthPeopleRule.parse(Data("{}".utf8)) == nil && HearthPeopleRule.parse(nil) == nil
)
check(
    "people: Same person as only where the ask's name is a person's let in; it sends no level (GAQ)",
    gaqList.flatMap { l in l.asks.first.flatMap { HearthPeopleRule.match($0, in: l) } }?.id == "person-out-1"
        && HearthPeopleRule.match(gaqRow("a2", "Nobody", .waiting), in: gaqList!) == nil
        && HearthPeopleRule.letInBody(ask: "a1", level: "Up to PG", sameAs: "person-out-1") == ["ask": "a1", "same_as": "person-out-1"]
        && HearthPeopleRule.letInBody(ask: "a1", level: "Up to PG", sameAs: nil) == ["ask": "a1", "level": "Up to PG"]
)
check(
    "people: the let-in's answers: 200 done, 409 the eighth line, 404 read again, else can't let anyone in (GAQ)",
    HearthPeopleRule.letInAnswer(status: 200) == .done && HearthPeopleRule.letInAnswer(status: 409) == .ceiling
        && HearthPeopleRule.letInAnswer(status: 404) == .gone && HearthPeopleRule.letInAnswer(status: 503) == .unreachable
        && HearthPeopleRule.letInAnswer(status: 0) == .unreachable
        && HearthPeopleRule.letInLine(.ceiling) == HearthPeopleWords.ceiling
        && HearthPeopleRule.letInLine(.unreachable) == HearthPeopleWords.cantLetIn && HearthPeopleRule.letInLine(.done) == nil
)
check(
    "people: a change's answers: 200 done, 404 read again, else can't change this (GAQ)",
    HearthPeopleRule.changeAnswer(status: 200) == .done && HearthPeopleRule.changeAnswer(status: 404) == .gone
        && HearthPeopleRule.changeAnswer(status: 503) == .unreachable
        && HearthPeopleRule.changeLine(.unreachable) == HearthPeopleWords.cantChange && HearthPeopleRule.changeLine(.done) == nil
        && HearthPeopleRule.flash == 3
)
let gaqPeopleFile = sources["HearthPeople.swift"] ?? "", gaqHouseFile = sources["HearthHouse.swift"] ?? ""
check(
    "people: the route is asked only once the house marks the phone; the group is drawn only then (GAQ)",
    body(of: "func load(why: String) async", in: gaqPeopleFile).contains("guard HearthHouse.shared.people,")
        && gaqHouseFile.contains("people = HearthPeopleRule.shows(o)")
        && gaqHouseFile.contains("if house.people {\n                        HearthPeopleGroup()")
)
check(
    "people: no PIN, no raw print and no address in People (GAQ)",
    !gaqPeopleFile.contains("PIN") && !gaqPeopleFile.contains("NSLog(") && !gaqPeopleFile.contains("print(")
        && !gaqPeopleFile.contains("lanURL") && !gaqPeopleFile.contains("URL(string:")
)
check(
    "outside: a playing film asks the house every 20 s; taken out or gone closes the player (GAQ, step 316)",
    HearthOutsideRule.readsWhilePlaying(outside: true, playing: true, sinceLast: 20)
        && !HearthOutsideRule.readsWhilePlaying(outside: true, playing: true, sinceLast: 19)
        && !HearthOutsideRule.readsWhilePlaying(outside: false, playing: true, sinceLast: 60)
        && !HearthOutsideRule.readsWhilePlaying(outside: true, playing: false, sinceLast: 60)
        && HearthOutsideRule.closesPlayer(.shut) && HearthOutsideRule.closesPlayer(.gone(status: 401))
        && !HearthOutsideRule.closesPlayer(.letIn) && !HearthOutsideRule.closesPlayer(.noAnswer)
        && (sources["HearthOutsideWatch.swift"] ?? "").contains("session.stop()")
        && (sources["HearthGate.swift"] ?? "").contains("HearthOutsideWatch.start()")
)
check(
    "outside: opened again, line 64 stays until the house answers in full; no kept shelf between (GAQ, step 319)",
    HearthOutsideRule.holdsShut(wasShut: true, unreachable: true, signedIn: true)
        && HearthOutsideRule.holdsShut(wasShut: true, unreachable: false, signedIn: false)
        && !HearthOutsideRule.holdsShut(wasShut: true, unreachable: false, signedIn: true)
        && !HearthOutsideRule.holdsShut(wasShut: false, unreachable: true, signedIn: false)
        && HearthOutsideRule.keptShelfFirst(lastOpen: true, wasShut: false)
        && !HearthOutsideRule.keptShelfFirst(lastOpen: true, wasShut: true)
        && !HearthOutsideRule.keptShelfFirst(lastOpen: false, wasShut: false)
        && HearthOutsideRule.reopenEvery == 3 && HearthOutsideRule.readsAgainSoon(tries: 9)
        && !HearthOutsideRule.readsAgainSoon(tries: 10)
        && (sources["HearthGate.swift"] ?? "").contains("let wasShut = screen == .outsideShut")
        && (sources["HearthGate.swift"] ?? "").contains("keptShelfFirst(lastOpen: lastOpen, wasShut: wasShut)")
)

// MARK: - Order GAR: a let-in person's own page (section 4 line 68, section 5h group AD, steps 303 to 312) [via Ultra]

let garScript = (try? String(contentsOfFile: scriptPath, encoding: .utf8)) ?? ""
let garOwnFile = sources["HearthOwn.swift"] ?? "", garSwitchFile = sources["HearthSwitch.swift"] ?? ""
let garOutsideFile = sources["HearthOutside.swift"] ?? ""
let garSettingsFile = read("Shared/Views/SettingsView/SettingsView.swift")
let garFiltersFile = read("Hearth/App/Filter/HearthFiltersPage.swift")
check(
    "own page: the script's words of line 68 and steps 303, 304 and 311, letter for letter (GAR)",
    [
        HearthOwnWords.myProfile,
        HearthOwnWords.levelsLine,
        HearthOwnWords.deleteTitle,
        HearthOwnWords.deleteLine,
        "\"\(HearthOwnWords.delete)\"",
        "\"\(HearthOwnWords.deleteButton)\"",
        "\"\(HearthOwnWords.cancel)\""
    ]
        .allSatisfy { garScript.contains($0) }
        && garScript.contains("the rows \"Level\", \"Filters\", \"About\" and \"Delete my profile\"")
)
check(
    "own page: chosen by the house's answer: outside is My profile, never House; an outside sign-in with no answer draws neither (GAR)",
    HearthOwnRule.ownPage(outside: true) && !HearthOwnRule.ownPage(outside: false) && !HearthOwnRule.ownPage(outside: nil)
        && !HearthOwnRule.housePage(outside: true, outsideSignIn: false)
        && !HearthOwnRule.housePage(outside: nil, outsideSignIn: true)
        && !HearthOwnRule.housePage(outside: false, outsideSignIn: true)
        && HearthOwnRule.housePage(outside: false, outsideSignIn: false)
        && HearthOwnRule.housePage(outside: nil, outsideSignIn: false)
        && garSettingsFile.contains("if HearthOwnRule.ownPage(outside: hearthSwitch.shown?.outside) {\n                HearthOwnSection")
        && garSettingsFile
        .contains(
            "} else if HearthOwnRule.housePage(outside: hearthSwitch.shown?.outside, outsideSignIn: HearthOutside.isOutside) {\n                HearthHouseSection()"
        )
        && garSwitchFile.contains("outside: o[\"outside\"] as? Bool ?? false")
        && garSwitchFile.contains("words: o[\"words\"] as? [String] ?? []")
)
check(
    "own page: the levels are the house's words in step 19's order, up to the owner's level, Unfiltered only where he set it (GAR)",
    HearthOwnRule.levels(words: ["Little kids", "Up to PG", "Up to PG-13"]).map(\.word) == ["Little kids", "Up to PG", "Up to PG-13"]
        && HearthOwnRule.levels(words: ["Up to PG", "Little kids"]).map(\.word) == ["Little kids", "Up to PG"]
        && HearthOwnRule.levels(words: ["Little kids", "Up to PG", "Up to PG-13", "Up to R", "Unfiltered"]).last?.word == "Unfiltered"
        && HearthOwnRule.levels(words: []).isEmpty && HearthOwnRule.levels(words: ["Up to PG", "Made up"]).count == 1
        && HearthOwnRule.shown(outside: false, words: ["Little kids"]).count == HearthSwitchRule.ladder.count
        && !garOwnFile.contains("HearthSwitchRule.ladder")
)
check(
    "own page: no level of a person outside the house asks for a PIN, either way; the household's ask as before (GAR)",
    HearthSwitchRule.ladder.allSatisfy { !HearthOwnRule.needsPIN($0, outside: true) }
        && HearthSwitchRule.ladder.allSatisfy { HearthOwnRule.needsPIN($0, outside: false) == HearthSwitchRule.needsPIN($0) }
        && body(of: "private func pick(_ level: HearthLevel)", in: garSwitchFile)
        .contains("HearthOwnRule.needsPIN(level, outside: outside)")
        && garSwitchFile.contains("HearthOwnRule.shown(outside: outside, words: sw.reading?.words ?? [])")
        && garOwnFile.contains("sw.move(to: level, pin: nil)")
)
check(
    "own page: the head is the typed name, kept when the house took the ask and dropped with it (GAR)",
    HearthOwnRule.head("Robin") == "Robin" && HearthOwnRule.head("  ") == "My profile" && HearthOwnRule.head(nil) == "My profile"
        && (sources["HearthNameCard.swift"] ?? "").contains("HearthOutside.keptName = name")
        && body(of: "static func drop()", in: garOutsideFile).contains("removeObject(forKey: nameKey)")
)
check(
    "own page: the delete: 200 and 404 done, anything else changes nothing; done drops the kept token and reads again (GAR)",
    HearthOwnRule.deleteAnswer(status: 200) == .done && HearthOwnRule.deleteAnswer(status: 404) == .done
        && HearthOwnRule.deleteAnswer(status: 0) == .sentence(HearthOwnWords.deleteUnreachable)
        && HearthOwnRule.deleteAnswer(status: 503) == .sentence(HearthOwnWords.deleteUnreachable)
        && HearthOwnRule.deletePath == "media/people/me/delete"
        && body(of: "static func deleted()", in: garOutsideFile).contains("drop()")
        && body(of: "static func deleted()", in: garOutsideFile).contains("post(name: recheck")
        && garOwnFile.contains(".alert(HearthOwnWords.deleteTitle")
)
check(
    "own page: Filters of a person outside the house has no For and no Words (GAR)",
    !HearthOwnRule.filtersFor(outside: true) && !HearthOwnRule.filtersWords(outside: true)
        && HearthOwnRule.filtersFor(outside: false) && HearthOwnRule.filtersWords(outside: false)
        && garFiltersFile.contains("if HearthOwnRule.filtersFor(outside: outside) {")
        && garFiltersFile.contains("if HearthOwnRule.filtersWords(outside: outside) {")
)
check(
    "own page: no PIN, no House, no Unfiltered, no raw print and no address in the page's file (GAR)",
    !garOwnFile.contains("PIN") && !garOwnFile.contains("\"House") && !garOwnFile.contains("Unfiltered")
        && !garOwnFile.contains("NSLog(") && !garOwnFile.contains("print(") && !garOwnFile.contains("URL(string:")
        && !garOwnFile.contains("HearthHouse")
)

// MARK: - Order GAS: what is not drawn for a person outside the house (section 5h group AG, steps 325 to 332) [via Ultra]

let gasRulesFile = sources["HearthOutsideShelfRules.swift"] ?? ""
let gasStopFile = sources["HearthStop.swift"] ?? "", gasPinFile = sources["HearthStopPin.swift"] ?? ""
let gasLibFile = read("Shared/Objects/Libraries/UserViewLibrary.swift")
let gasCalls = [sources["HearthSwitch.swift"] ?? "", sources["HearthFilter.swift"] ?? "", sources["HearthHouse.swift"] ?? ""]
check(
    "outside shelf: the kind is the house's switch answer, or before it the house's let-in, never a list in the build (GAS)",
    HearthOutsideShelf.outside(answered: true, letIn: false) && HearthOutsideShelf.outside(answered: nil, letIn: true)
        && !HearthOutsideShelf.outside(answered: false, letIn: false) && !HearthOutsideShelf.outside(answered: nil, letIn: false)
        && garSwitchFile.contains("HearthOutsideShelf.answered = r.outside")
        && (sources["HearthHousehold.swift"] ?? "").contains("HearthOutsideShelf.letIn = true")
        && !gasRulesFile.contains("walkout")
)
check(
    "outside shelf: no Live TV row and no Downloads row in Media, no download control under Play; a household phone's as before (GAS)",
    !HearthOutsideShelf.liveShown(outside: true) && HearthOutsideShelf.liveShown(outside: false)
        && !HearthOutsideShelf.downloadsShown(outside: true) && HearthOutsideShelf.downloadsShown(outside: false)
        && gasLibFile.contains("HearthOutsideShelf.liveShown(outside: HearthOutsideShelf.isOutside) || $0.value.collectionType != .livetv")
        && (sources["HearthOfflineList.swift"] ?? "").contains("HearthOutsideShelf.downloadsShown(outside: HearthOutsideShelf.isOutside)")
        && (sources["HearthOfflineViews.swift"] ?? "")
        .contains("HearthOutsideShelf.downloadsShown(outside: HearthOutsideShelf.isOutside), // order GAS")
)
check(
    "outside shelf: no living room TV row and no other person under Other screens outside the house; a household phone's rows as before (GAS)",
    HearthOutsideShelf.otherRows([1, 2], outside: true).isEmpty && HearthOutsideShelf.otherRows([1, 2], outside: false) == [1, 2]
        && gasPinFile.contains("let rows = HearthOutsideShelf.otherRows(")
)
check(
    "outside shelf: a stop time on their own profile: its lines in Family mode with no PIN, later and lift ask nothing, no PIN line; a household phone's as before (GAS)",
    HearthOutsideShelf.stopLines(family: true, pinSet: false, outside: true)
        && !HearthOutsideShelf.stopLines(family: false, pinSet: false, outside: true)
        && !HearthOutsideShelf.stopLines(family: true, pinSet: false, outside: false)
        && HearthOutsideShelf.stopLines(family: true, pinSet: true, outside: false)
        && [HearthStopRule.Move.later, .lift].allSatisfy {
            !HearthOutsideShelf.asksPIN(HearthStopRule.asksPIN($0), outside: true)
                && HearthOutsideShelf.asksPIN(HearthStopRule.asksPIN($0), outside: false)
        }
        && HearthOutsideShelf.under(HearthStopWords.rule, pinLine: HearthStopWords.rule, outside: true) == nil
        && HearthOutsideShelf.under(HearthStopWords.rule, pinLine: HearthStopWords.rule, outside: false) == HearthStopWords.rule
        && HearthOutsideShelf.under(HearthStopWords.levelFirst, pinLine: HearthStopWords.rule, outside: true) == HearthStopWords.levelFirst
        && gasStopFile.contains("pinLine: HearthStopWords.rule,")
        && HearthStopRule.body(at: nil, for: nil, pin: nil, move: .lift).keys.sorted() == ["lift"]
        && HearthStopRule.body(at: 100, for: nil, pin: nil, move: .later).keys.sorted() == ["at"]
        && body(of: "private func freeMove(", in: gasStopFile).contains("sw.stopOwn(at: at, move: move)")
        && body(of: "func stopOwn(", in: gasPinFile).contains("stopMove(at: at, for: nil, pin: nil, move: move)")
        && gasStopFile
        .contains("if other == nil, !HearthOutsideShelf.asksPIN(HearthStopRule.asksPIN(move), outside: HearthOutsideShelf.isOutside) {")
)
check(
    "outside shelf: the house routes the fence closes are never asked from outside the house, the ones it opens are; a household phone asks all (GAS)",
    [
        "media/offline",
        "media/offline/ask",
        "media/offline/renew",
        "media/offline/release",
        "media/tv-code",
        "media/cast",
        "media/pin",
        "media/unrated",
        "media/words",
        "/media/offline/ask",
        "hearth-offline/ask/1"
    ]
        .allSatisfy { HearthOutsideShelf.holds(house: $0, outside: true) && !HearthOutsideShelf.holds(house: $0, outside: false) }
        && HearthOutsideShelf.openHouse.allSatisfy { !HearthOutsideShelf.holds(house: $0, outside: true) }
        && !HearthOutsideShelf.holds(house: "media/filter/track/abc", outside: true)
        && !HearthOutsideShelf.holds(house: "media/offlinex", outside: true)
        && HearthOutsideShelf.held("GET", "media/offline").0 == 404 && HearthOutsideShelf.held("GET", "media/offline").1 == nil
        && gasCalls
        .allSatisfy { $0.contains("if HearthOutsideShelf.holds(house: path, outside: HearthOutsideShelf.isOutside) { // order GAS") }
)
check(
    "outside shelf: Jellyfin's live TV routes read as such and a film's do not; Debug names every Jellyfin request (GAS)",
    HearthOutsideShelf.liveRoute(server: "/LiveTv/Channels") && HearthOutsideShelf.liveRoute(server: "/LiveTv/Programs")
        && !HearthOutsideShelf.liveRoute(server: "/Items/abc/PlaybackInfo") && !HearthOutsideShelf.liveRoute(server: "/UserViews")
        && read("Shared/Extensions/URLSessionConfiguration.swift").contains(".hearthNetLogged")
        && garOutsideFile.contains("var hearthNetLogged: URLSessionConfiguration {")
)

// Order IBK [via Engineer]: every picture asked with the person's token as the SDK's header; the app's own profile as /Users/Me.
let ibkHouse = URL(string: "https://media.house.invalid")!
check(
    "pictures: the token rides as the SDK's own header, only to the house signed in to, never with no token (IBK)",
    HearthPictureRule.header(token: "t", deviceID: "d", device: "p", client: "c", version: "1")
        == "MediaBrowser DeviceId=d, Device=p, Client=c, Version=1, Token=t"
        && HearthPictureRule.header(token: nil, deviceID: "d", device: "p", client: "c", version: "1") == nil
        && HearthPictureRule.header(token: "", deviceID: "d", device: "p", client: "c", version: "1") == nil
        && HearthPictureRule.sameHouse(URL(string: "https://media.house.invalid/Items/a/Images/Primary?tag=x")!, base: ibkHouse)
        && HearthPictureRule.sameHouse(URL(string: "https://MEDIA.house.invalid:443/Users/a/Images/Primary")!, base: ibkHouse)
        && HearthPictureRule.sameHouse(
            URL(string: "http://lan.house.invalid:8096/Videos/a/Trickplay/320/0.jpg")!,
            base: URL(string: "http://lan.house.invalid:8096/")!
        )
        && !HearthPictureRule.sameHouse(URL(string: "https://images.provider.invalid/t/p/a.jpg")!, base: ibkHouse)
        && !HearthPictureRule.sameHouse(URL(string: "http://media.house.invalid/Items/a/Images/Primary")!, base: ibkHouse)
        && !HearthPictureRule.sameHouse(URL(string: "https://media.house.invalid:8920/Items/a/Images/Primary")!, base: ibkHouse)
)
let ibkPipeline = read("Shared/Extensions/Nuke/ImagePipeline.swift")
let ibkAuth = read("Hearth/App/HearthPictureAuth.swift")
let ibkManager = read("Shared/Services/UserSession/UserSessionManager.swift")
let ibkUsers = read("Shared/Services/UserSession/UserSession+Users.swift")
let ibkSigned = "HearthPictureAuth.signed(URLRequest(url: url))"
check(
    "pictures: the three pipelines and the two kept-poster fetches sign each request; the app asks its own profile as /Users/Me (IBK)",
    ibkPipeline.components(separatedBy: "config.dataLoader = HearthPictureLoader(dataLoader)").count == 3
        && ibkPipeline.contains("ImagePipeline(configuration: .init(dataLoader: HearthPictureLoader(DataLoader())))")
        && ibkAuth.contains("forHTTPHeaderField: \"Authorization\"")
        && !ibkAuth.contains("ApiKey") && !ibkAuth.contains("queryAPIKey") && !ibkAuth.contains("NSLog") && !ibkAuth.contains("print(")
        && ibkManager.contains("HearthPictureAuth.use(newSession?.client)")
        && read("Hearth/App/HearthShelf.swift").contains(ibkSigned) && read("Hearth/App/HearthOffline.swift").contains(ibkSigned)
        && !sources.values.contains { $0.contains(".data(from:") }
        && [ibkManager, read("Shared/Objects/Libraries/UserViewLibrary.swift")]
        .allSatisfy { !$0.contains("getUser(id:") && $0.contains("getCurrentUser()") }
        && ibkUsers.contains("send(Paths.getCurrentUser)") && ibkUsers.contains("guard response.value.id == id else")
        && ibkUsers.contains("guard response.value.id == user.id else") && !ibkUsers.contains("self.getUser(id: self.user.id)")
)

print("\(passed + failed) checks, \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
