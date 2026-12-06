//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOfflineListRules.swift: the list of what is on the device, its sizes, its total and take off
// (order 2026-11-21-0902-DBD) [via Engineer]. Ours, MPL-2.0. USER-SCRIPT.md section 4 lines 40 to 42, section 5f
// group S. Pure rules, so the check compiles them (Hearth/Check/run.sh); the words are HearthOfflineWords'.
//

import Foundation

enum HearthOfflineList {

    // MARK: where the list is reached (line 41; section 3, a pinned profile)

    /// The row "Downloads" in Media, on every profile that is not pinned: the control's own rule, so an unread
    /// switch shows the row only with a film on the device, and a pinned profile never.
    static func rowShown(pinned: Bool?, films: Int) -> Bool {
        HearthOfflineRule.controlShown(pinned: pinned, onDevice: films > 0)
    }

    /// The second line under line 4's line and the list itself: never on a pinned profile, with a film shown.
    static func exceptShown(pinned: Bool?, films: Int) -> Bool {
        pinned != true && films > 0
    }

    // MARK: which films the list shows (lines 40 and 41)

    /// The level the house last allowed a film under, from its answer to the film's page asked as the person while
    /// the pill reads `pill`. A 200 lowers it to the pill's level; a 400 or 404 at a level the film was not downloaded
    /// under, where the house had allowed it, takes the allowance back (the house's answer rules); any other answer,
    /// or a film gone from the shelf at a level it was downloaded under (order DBB), leaves it as it was.
    static func houseLevel(was: String?, kept: String?, status: Int, pill: String?) -> String? {
        guard let p = HearthOfflineRule.rank(pill) else { return was }

        let w = HearthOfflineRule.rank(was)
        switch status {
        case 200:
            if let w, w <= p {
                return was
            }
            return pill

        case 400, 404:
            if HearthOfflineRule.shows(downloadedUnder: kept, pill: pill) {
                return was // gone from the shelf: DBB's line, the film still shows
            }
            if let w, w <= p {
                return nil
            }
            return was

        default:
            return was
        }
    }

    /// A film on the device is in the list, the total and the second line while the pill reads the level it was
    /// downloaded under or a higher one (line 40), or a level the house has allowed it under (line 41: with the house
    /// in reach its answer rules, and the device keeps that answer for when nothing is connected). Two level words
    /// compared; the app never judges a film.
    static func listed(kept: String?, houseLevel: String?, pill: String?) -> Bool {
        HearthOfflineRule.shows(downloadedUnder: kept, pill: pill)
            || HearthOfflineRule.shows(downloadedUnder: houseLevel, pill: pill)
    }

    // MARK: sizes and the total (line 41: "2 films, 5.1 GB")

    /// A size as the row reads it, in tenths of a GB (HearthOfflineRule.gb's own rounding, at least 0.1).
    static func tenths(_ bytes: Int64) -> Int {
        max(1, Int((Double(max(bytes, 0)) / 100_000_000).rounded()))
    }

    static func gb(tenths t: Int) -> String {
        "\(t / 10).\(t % 10) GB"
    }

    /// The total at the list's head: the films' sizes as their rows read them, added, so the total is the sum a
    /// person adds from the rows. nil with no film (line 41: no total over "Nothing downloaded.").
    static func total(_ sizes: [Int64]) -> String? {
        guard !sizes.isEmpty else { return nil }

        return HearthOfflineWords.total(sizes.count, gb(tenths: sizes.reduce(0) { $0 + tenths($1) }))
    }

    /// Line 42's three-second line: the film's own size, read from its file before it goes.
    static func removed(_ bytes: Int64) -> String {
        HearthOfflineWords.removed(gb(tenths: tenths(bytes)))
    }

    /// The row's two actions as the picked render draws them (downloads-list-1): "Renew" at the left while it is
    /// offered (line 38), "Remove download" at the right, always (line 42).
    static func actions(renew: Bool) -> [String] {
        (renew ? [HearthOfflineTimerWords.renew] : []) + [HearthOfflineWords.remove]
    }
}
