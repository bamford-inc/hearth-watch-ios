//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthOwnRules.swift: a let-in person's own page, the words and the rules (order 2026-12-03-2249-GAR,
// Hearth Watch G12) [via Ultra]. Ours, MPL-2.0. In the check (Hearth/Check/run.sh). Script: USER-SCRIPT.md section 4
// line 68 and section 5h group AD, steps 303 to 312. Which page the gear holds is chosen by the kind the house's own
// answer carries (GET /media/switch's `outside`), and the levels a person may pick are the house's `words` (the levels
// up to the one the owner set), never a list in the build.
//

import Foundation

enum HearthOwnWords {
    /// Line 68: the row in Settings, where a phone of the household has House.
    static let myProfile = "My profile"
    static let level = "Level"
    static let filters = "Filters"
    static let about = "About"
    static let delete = "Delete my profile"
    /// Line 68: under the list of levels (step 304).
    static let levelsLine = "The highest level here was set when you were let in."
    /// Line 68 and step 311: the confirm.
    static let deleteTitle = "Delete your profile?"
    static let deleteLine = "Your profile, what you have watched and your places in films are removed for good."
    static let deleteButton = "Delete"
    static let cancel = "Cancel"
    /// Ours (line 4's way): the house did not answer the delete; nothing changed on the phone.
    static let deleteUnreachable = "Can't delete your profile until the house answers. Nothing changed."
}

enum HearthOwnRule {

    /// The gear holds "My profile" only when the house's answer says this phone is a person outside the house.
    static func ownPage(outside: Bool?) -> Bool {
        outside == true
    }

    /// House (and every upstream row beside it) is drawn only when neither the house's answer nor the phone's sign-in
    /// is outside the house: a let-in person's phone with no answer yet draws nothing of House.
    static func housePage(outside: Bool?, outsideSignIn: Bool) -> Bool {
        outside != true && !outsideSignIn
    }

    /// The levels a person outside the house may pick: the house's words (Little kids up to the level the owner set), in
    /// step 19's order; a word the ladder does not know is left out.
    static func levels(words: [String]) -> [HearthLevel] {
        HearthSwitchRule.ladder.filter { words.contains($0.word) }
    }

    /// The pill's sheet and the Level page list these levels: a person outside the house the house's words, any other
    /// phone the whole ladder.
    static func shown(outside: Bool, words: [String]) -> [HearthLevel] {
        outside ? levels(words: words) : HearthSwitchRule.ladder
    }

    /// No level of a person outside the house asks for a PIN, either way (line 68).
    static func needsPIN(_ level: HearthLevel, outside: Bool) -> Bool {
        outside ? false : HearthSwitchRule.needsPIN(level)
    }

    /// The page's head: the name they typed, kept on the phone when the house took the ask.
    static func head(_ name: String?) -> String {
        let n = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? HearthOwnWords.myProfile : n
    }

    /// The Filters page of a person outside the house: no "For" and no "Words" (line 68).
    static func filtersFor(outside: Bool) -> Bool {
        !outside
    }

    static func filtersWords(outside: Bool) -> Bool {
        !outside
    }

    enum DeleteAnswer: Equatable {
        /// The profile is gone at the house: the phone keeps nothing of it and shows the name card.
        case done
        /// Nothing changed; the sentence under the rows.
        case sentence(String)
    }

    /// POST /media/people/me/delete: 200 deleted; 404 nothing of theirs at the house any more, the same on the phone;
    /// anything else (no answer, 503) changes nothing.
    static func deleteAnswer(status: Int) -> DeleteAnswer {
        status == 200 || status == 404 ? .done : .sentence(HearthOwnWords.deleteUnreachable)
    }

    /// The house's route for the person's own delete (order GAI).
    static let deletePath = "media/people/me/delete"
}
