//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthLiveRules.swift: live TV's words and rules, plain enough for Hearth/Check to compile
// (order 2026-11-18-1812-CPV, row 7 of the live TV plan) [via Archiver]. Ours, MPL-2.0.
//

import Foundation

/// The script's words for live TV, letter for letter (USER-SCRIPT.md section 4, lines 29 and 30).
enum HearthLiveWords {
    /// Line 30: a channel that gives no picture.
    static let notAnswering = "This channel is not answering right now. The house checks every channel twice a day."
    /// Line 29: a channel opened by a link or an old card in Family mode, adult's phone. No name, no logo, no Play.
    static let familyLink = "Live TV is not shown in Family mode."
}

enum HearthLiveRule {

    /// Order EDV (steps 220 and 224): upstream's library alert ("Error", the house's status code, "Dismiss") is
    /// drawn neither over Live TV, whose page says it in its own line, nor when the house did not answer, where the
    /// shelf's line says it. Every other library keeps upstream's alert.
    static func libraryAlert(live: Bool, noAnswer: Bool) -> Bool {
        !live && !noAnswer
    }

    /// Order EDV: the URL errors that mean the house did not answer at all (not a refusal, not a bad answer).
    static let noAnswerCodes: Set<Int> = [-1001, -1003, -1004, -1005, -1006, -1009, -1018, -1020]

    static func noAnswer(_ error: Error?) -> Bool {
        guard let error else { return false }

        let e = error as NSError
        return e.domain == NSURLErrorDomain && noAnswerCodes.contains(e.code)
    }

    /// Order EDV (step 221): a live channel's page left open closes to line 29's sentence the moment the house says
    /// Family, with no tap; a pinned profile reads the film's line, as a hidden page does.
    static func pageCloses(family: Bool, isLive: Bool) -> Bool {
        family && isLive
    }

    /// Order EDV (step 221): when the mode or level moves to Family, an open page is asked of the house again, so a
    /// film above the level closes to the hidden page's sentence (the house refuses it) and one at or below stays.
    static func askPageAgain(family: Bool) -> Bool {
        family
    }

    /// Order EDV (step 210): on the iPad's guide the three-dot button is gone (its Layout changed the Media page
    /// behind, its Random played a channel at random); the iPhone's list keeps upstream's button.
    static func libraryMenuHidden(live: Bool, pad: Bool) -> Bool {
        live && pad
    }

    /// A live channel is never played direct, so the phone never asks a channel's own host: the house carries it
    /// (plan design item 12). A film keeps upstream's choice.
    static func directPlayAllowed(isLive: Bool) -> Bool {
        !isLive
    }

    /// Line 30's figures: the not-answering line is up inside these seconds of the tap. Order CVW (the owner 2026-11-19: "Live
    /// tv times out to fast to let the show actually start") set them from the house's own start times, measured on its
    /// LAN on 2026-11-19 (tools/live_start.py, the first picture ffmpeg decodes): 2.7 to 18.3 s (median 7.8 s) for a
    /// channel the house has read before; about 28 s at the slowest for one it has not (its 20.0 s worst first bytes and
    /// a 10 s wait for a picture on two channels); none failed in 90 s. At home 45 s (the order's most), away 60 s.
    static func scriptSeconds(home: Bool) -> Int {
        home ? 45 : 60
    }

    /// The player opens a little after the tap (1.5 s in order CPV's walk); the wait is counted from the player opening.
    static let tapLead: TimeInterval = 3

    /// Seconds from the player opening with no picture before a channel is called not answering: line 30's figure,
    /// less the time from the tap to the player opening. A channel that stalls once it has moved is not this rule.
    static func giveUp(home: Bool) -> TimeInterval {
        TimeInterval(scriptSeconds(home: home)) - tapLead
    }

    /// How long the line stands over the player before the player closes and he is back at the list.
    static let lineSeconds: TimeInterval = 3

    /// A live channel with no picture yet that failed, or waited past its time, is not answering.
    static func notAnswering(isLive: Bool, moved: Bool, failed: Bool, sinceOpen: TimeInterval, home: Bool) -> Bool {
        guard isLive, !moved else { return false }

        return failed || sinceOpen >= giveUp(home: home)
    }

    /// Upstream's error alert stays for a film; for a live channel the house's line says it, in the player's line.
    static func upstreamAlert(failed: Bool, isLive: Bool) -> Bool {
        failed && !isLive
    }

    /// The Family line under an empty search: an adult in Family mode reads it; a pinned profile reads nothing under
    /// the shelf line (script section 4, line 29: nothing that says something is not shown).
    static func familySearchLine(family: Bool, pinned: Bool) -> Bool {
        family && !pinned
    }

    /// The one sentence of a page that did not load in Family mode: a channel this phone has listed for this
    /// person in Unfiltered reads the Live TV line, anything else the film's line. A pinned profile never reads it.
    static func hiddenPageLine(channelSeen: Bool, pinned: Bool) -> String {
        channelSeen && !pinned ? HearthLiveWords.familyLink : HearthSwitchWords.familyLink
    }
}

extension Array {

    /// Order CPV: Live TV after the shelves of films and shows (script Job 10: it sits under Movies and Shows).
    func hearthLiveLast(_ isLive: (Element) -> Bool) -> [Element] {
        filter { !isLive($0) } + filter(isLive)
    }
}
