//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/Filter/HearthPlayerFiltersRules.swift: the rules of the player's Filters, the entry of that name in the
// player's own menu (order 2026-11-16-1943-CJP, F12) [via Ultra]. Ours, MPL-2.0. Foundation only, so Hearth/Check
// compiles it. USER-SCRIPT.md section 4 line 18 and Job 8 step 5: on an adult's phone the menu has Filters, on a screen
// that is a boy's it has none; a tap pauses the film and shows the same six rows the Filters page shows; Done asks the
// house for the film's moments again at once, and the film goes on from the same second with the change in force.
// Nothing is kept per film.
//

import Foundation

enum HearthPlayerFiltersWords {
    /// Section 4 line 18: over the six rows in the player.
    static let top = "A change starts now and holds for every film you watch."
    /// Section 4 line 18: the one button.
    static let done = "Done"
    /// Section 4 line 18: at the foot.
    static let foot = "Clean to, Words and Reset: the gear in Hearth Watch, then House, then Filters."
}

enum HearthPlayerFiltersRule {

    /// The menu's Filters: an adult's phone only. A pinned profile's screen (a boy's, the wall, the stand-in) never has
    /// it, and neither does a phone whose reading of the house has not come yet.
    static func offered(pinned: Bool?) -> Bool {
        pinned == false
    }

    /// The player's menu with the entry: upstream's own list as resolved, without the entry, then Filters last when it is
    /// offered. Generic so the check runs it without upstream's types.
    static func menu<T: Equatable>(_ resolved: [T], entry: T, pinned: Bool?) -> [T] {
        resolved.filter { $0 != entry } + (offered(pinned: pinned) ? [entry] : [])
    }

    enum Step: Equatable {
        /// The film pauses where it is.
        case pause
        /// The six rows are read from the house (GET /media/filter/settings, the page's own call).
        case load
        /// The film's moments are asked for again at once and applied (the play's own ask, with ?rev=).
        case ask
        /// The film goes on from where it paused.
        case play
    }

    /// A tap on Filters: the film pauses first, then the rows are read. Nothing here plays the film.
    static func onOpen() -> [Step] {
        [.pause, .load]
    }

    /// Done: the ask first, then the film goes on (only when it was playing at the tap; a film the person had paused
    /// stays paused).
    static func onDone(wasPlaying: Bool) -> [Step] {
        wasPlaying ? [.ask, .play] : [.ask]
    }

    /// Step 82: the film went on within 2 seconds of the place where it paused, and did not start over.
    static func wentOn(pausedAt: Double, goingOnAt: Double) -> Bool {
        goingOnAt >= pausedAt - 0.5 && goingOnAt <= pausedAt + 2
    }
}
