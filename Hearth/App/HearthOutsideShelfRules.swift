//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOutsideShelfRules.swift: what is not drawn for a person outside the house, and what such a phone
// never asks (order 2026-12-03-2249-GAS, Hearth Watch G12b) [via Ultra]. Ours, MPL-2.0. In the check
// (Hearth/Check/run.sh). Script: USER-SCRIPT.md section 1f, 2e and section 5h group AG, steps 325 to 332; plan order
// FZH's card section 2 (the owner 2026-12-03, A0560 and A0561): no Live TV, no download, no living room TV, and a stop
// time on their own profile only, asked with no PIN. The kind is the house's own answer (GET /media/switch's
// `outside`, or before its first answer the house's let-in of the kept ask), never a list in the build.
//

import Foundation

enum HearthOutsideShelf {

    // MARK: the kind, from the house's answers

    /// The house's last GET /media/switch said `outside` (nil before any answer).
    nonisolated(unsafe) static var answered: Bool?
    /// The household this phone signs in with is the kept ask the house let in (HearthHousehold's source `outside`).
    nonisolated(unsafe) static var letIn = false

    /// A person outside the house: the house's switch answer says so, or before it the house's let-in does. A
    /// household answer (`outside` false) with no let-in is the household.
    static func outside(answered: Bool?, letIn: Bool) -> Bool {
        answered == true || letIn
    }

    static var isOutside: Bool {
        outside(answered: answered, letIn: letIn)
    }

    // MARK: what is drawn

    /// The Live TV row in Media (script step 325, 326): never for a person outside the house, at any level.
    static func liveShown(outside: Bool) -> Bool {
        !outside
    }

    /// The Downloads row in Media and the download control under Play (steps 325, 327).
    static func downloadsShown(outside: Bool) -> Bool {
        !outside
    }

    /// The rows under "Other screens" on the pill's sheet (the living room TV and any other person, step 328 and 329):
    /// none for a person outside the house, whatever an answer carried.
    static func otherRows<T>(_ rows: [T], outside: Bool) -> [T] {
        outside ? [] : rows
    }

    // MARK: the stop time (steps 328 to 330)

    /// Whether the stop part lists its lines: Family mode, and on a household phone only once a house PIN exists (order
    /// DVQ); a person outside the house has no PIN anywhere, so their own lines show in Family mode.
    static func stopLines(family: Bool, pinSet: Bool, outside: Bool) -> Bool {
        family && (pinSet || outside)
    }

    /// Whether a move of the stop time asks the house PIN: later and lift do on a household phone (order DQE); a
    /// person outside the house is never asked, the move is sent as it is.
    static func asksPIN(_ householdAsks: Bool, outside: Bool) -> Bool {
        householdAsks && !outside
    }

    /// The line under the stop part: the household's, but outside the house never the rule that names the PIN
    /// (`pinLine`, the stop rules' own words; the other lines, "Pick a level first. ...", name none).
    static func under(_ household: String?, pinLine: String, outside: Bool) -> String? {
        outside && household == pinLine ? nil : household
    }

    // MARK: what is never asked

    /// The house's routes a phone outside the house never asks: live TV is Jellyfin's own (below), offline films,
    /// the living room TV's code and send, the words lists, the PIN and the unrated list. The house's fence
    /// (order GAC) answers them 404; the app does not ask. Paths without the leading slash.
    static let closedHouse = [
        "media/offline",
        "media/tv-code",
        "media/cast",
        "media/words",
        "media/filter/words",
        "media/pin",
        "media/unrated",
        "hearth-offline/"
    ]

    /// The house routes order GAC's fence opens for kind outside: none of them is held here.
    static let openHouse = [
        "media/ask",
        "media/token",
        "media/server",
        "media/switch",
        "media/away",
        "media/seat",
        "media/filter/settings",
        "media/filter/events",
        "media/filter/track/",
        "media/stop",
        "media/people/me/delete",
        "auth/signout"
    ]

    /// Jellyfin's own live TV routes (the channels, the guide, a channel's stream).
    static let closedServer = ["/livetv/"]

    /// Whether this phone holds a request to the house's `path` (no leading slash, no query) without sending it.
    static func holds(house path: String, outside: Bool) -> Bool {
        guard outside else { return false }

        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return closedHouse.contains { p == $0 || p.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") || p.hasPrefix($0 + "?") }
    }

    /// A request held: nothing is sent; the caller reads the fence's own answer, 404. Debug names it `HWHELD`, so the
    /// walk can tell a held ask from a sent one (`HWNET`).
    static func held(_ method: String, _ path: String) -> (Int, Data?) {
        #if DEBUG
        NSLog("%@", "HWHELD \(method) /\(path)")
        #endif
        return (404, nil)
    }

    /// Whether a Jellyfin path is one of its live TV routes.
    static func liveRoute(server path: String) -> Bool {
        let p = path.lowercased()
        return closedServer.contains { p.contains($0) } || p.hasSuffix("/livetv")
    }
}
