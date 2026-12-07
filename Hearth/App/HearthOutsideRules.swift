//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// Order GAP (Hearth Watch G10, 2026-12-06) [via Ultra]: the calm line for a person outside the house: asked, not open
// right now, the house is full. Rulings: the owner 2026-11-17 (ledger A0251), family members only, by invitation, his
// alone; 2026-12-03 (A0560, A0561), never true public, each a sign-in of their own at a level he sets. Script:
// USER-SCRIPT.md section 4 lines 63, 64 and 65, section 5h groups AB (steps 285 to 293) and AF (steps 320 to 324).
// Every screen is keyed on the house's answers (`waiting`, `in`, `shut`, the seat's `free`), never on its sentences.
// Hearth/Check compiles this file and compares every sentence with the script.

/// The script's words, letter for letter (section 4 lines 63 to 65, steps 285, 292, 316 and 320).
enum HearthOutsideWords {
    /// Line 63 (the first sentence is the name card's, order GAO).
    static let asked = HearthNameWords.asked
    static let yourWords = "If the person who invited you asks, these are your two words."
    static let nothingElse = "Nothing else to do. It opens by itself when you are let in."
    /// Line 64.
    static let shutTitle = "Hearth Watch isn't open on this phone right now."
    static let shutBody = "Nothing to do. If the house opens it again, it opens by itself."
    /// Line 65. "two" is the house's number for people outside it playing at once, said as a word (the seat's answer
    /// carries no number, so the line carries the house's default, outside_streams_max 2).
    static let full = "The house is sharing with two others right now. Try again in a little while."
    static let ok = "OK"
    /// Step 292: under the name card's field when the last ask ran out before anyone let the person in.
    static let ranOut = "Your last ask ran out. Ask again when you are ready."
    static let about = "About"
}

/// GET /media/ask, read by its code and its `state` word (orders GAE and GAI).
enum HearthAskState: Equatable {
    /// `waiting`, with the house's two words for the ask (none when the answer carries no pair).
    case waiting([String])
    /// `in`: the person is let in; the kept token is their sign-in.
    case letIn
    /// `shut`: taken out; the token is kept and opens again by itself.
    case shut
    /// 401 or 404: the ask or the person is gone (a waiting ask lapses at seven days: 401).
    case gone(status: Int)
    /// No answer, or one this build does not know: nothing changes on the screen.
    case noAnswer

    static func read(status: Int, data: Data?) -> HearthAskState {
        switch status {
        case 200:
            guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let state = obj["state"] as? String else { return .noAnswer }

            switch state {
            case "waiting":
                let words = (obj["words"] as? [String]) ?? []
                return .waiting(words.count == 2 ? words : [])

            case "in": return .letIn

            case "shut": return .shut

            default: return .noAnswer
            }

        case 401, 404:
            return .gone(status: status)

        default:
            return .noAnswer
        }
    }
}

/// What the gate does with a phone that keeps an ask's token.
enum HearthOutsideNext: Equatable {
    /// Line 63, with these words (the kept ones when the house did not answer).
    case asked
    /// On to the household's own path with the kept token: the token call, the seed, the shelf.
    case open
    /// Line 64.
    case shut
    /// The token is dropped: the name card, with step 292's line when an ask ran out before anyone let it in.
    case nameCard(ranOut: Bool)
}

enum HearthOutsideRule {
    /// Line 63: read again every 20 seconds while the asked or the not-open screen shows (and on every open and every
    /// return to the front, the gate's own runs).
    static let every: Double = 20

    /// The gate's move. `letIn`: the house said `in` or `shut` for this token before (kept as a mark on the phone).
    static func next(_ s: HearthAskState, letIn: Bool) -> HearthOutsideNext {
        switch s {
        case .waiting: .asked
        case .letIn: .open
        case .shut: .shut
        case let .gone(status): .nameCard(ranOut: status == 401 && !letIn)
        case .noAnswer: letIn ? .open : .asked // a let-in phone with no answer: the kept shelf, as the household's
        }
    }

    /// The two words to draw: the house's, else the ones kept from its last answer.
    static func words(_ s: HearthAskState, kept: [String]) -> [String] {
        if case let .waiting(w) = s, w.count == 2 {
            return w
        }
        return kept.count == 2 ? kept : []
    }

    /// Order GAQ (step 316): while a film plays for a person outside the house, the house is asked whether the phone is
    /// still open every 20 seconds (the shelf's own reads do not run while the player is up).
    static func readsWhilePlaying(outside: Bool, playing: Bool, sinceLast: Double) -> Bool {
        outside && playing && sinceLast >= every
    }

    /// Order GAQ (step 319): a phone the house opens again keeps line 64's screen until the house has answered in
    /// full (the switch read and the media sign-in); no kept shelf in between, not even for a moment.
    static func holdsShut(wasShut: Bool, unreachable: Bool, signedIn: Bool) -> Bool {
        wasShut && (unreachable || !signedIn)
    }

    /// Order GAQ (step 319): the kept shelf is drawn ahead of the house's answer only on a phone that was not taken out.
    static func keptShelfFirst(lastOpen: Bool, wasShut: Bool) -> Bool {
        lastOpen && !wasShut
    }

    /// Order GAQ (step 319): while the house's answer after an open again is short, it is read again every 3 seconds,
    /// ten times at most; then the 20 second reads of line 64 go on.
    static let reopenEvery: Double = 3
    static let reopenTries = 10

    static func readsAgainSoon(tries: Int) -> Bool {
        tries < reopenTries
    }

    /// Order GAQ (step 316): taken out, or gone, closes the player; the gate then draws line 64's screen.
    static func closesPlayer(_ s: HearthAskState) -> Bool {
        switch s {
        case .shut, .gone: true
        default: false
        }
    }
}

/// GET /media/seat (order GAK), asked before a person outside the house starts a film.
enum HearthSeatAnswer: Equatable {
    case play
    /// `{"free": false}`: line 65 in place of the player, nothing plays.
    case full
    /// 401 or 403: the sign-in is gone or shut; the gate reads the house again and nothing plays.
    case recheck
}

enum HearthSeatRule {
    /// Only the house's `free: false` holds a play back; 401 and 403 send the gate to read the ask again; anything else
    /// (a 503, no answer) lets the play go on, as a household play does (the house forces the level and the number of
    /// people; the seat is asked of the app, order GAK).
    static func answer(status: Int, data: Data?) -> HearthSeatAnswer {
        if status == 401 || status == 403 {
            return .recheck
        }
        guard status == 200, let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let free = obj["free"] as? Bool else { return .play }

        return free ? .play : .full
    }
}
