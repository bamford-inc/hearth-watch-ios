//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// Order GAO (Hearth Watch G9, 2026-12-05) [via Engineer]: the name card, the first screen on a phone the house does not
// know. Rulings: the owner 2026-11-17 (ledger A0251), family members only, by invitation, his alone; 2026-12-03 (A0560,
// A0561), never true public, each family member a sign-in of their own at a level he sets. Script: USER-SCRIPT.md
// section 4 line 62, section 5h group AA (steps 278 to 284). Render: order GAN's pick name-card-2 ("One Left Edge").
// Hearth/Check compiles this file and compares every sentence with the script.

/// The script's words, letter for letter (section 4 line 62, steps 278 to 284).
enum HearthNameWords {
    static let title = "A name for your profile"
    static let help = "The name the family knows you by."
    static let button = "Ask to come in"
    static let haveCode = "I have a household code"
    static let about = "About"
    static let badName = "Use letters and spaces, 24 at most."
    static let noHouse = "Can't reach the house. Try again in a little while."
    static let full = "The house can't take another name right now. Try again tomorrow."
    /// Step 284 and line 63's first sentence: the screen the card gives way to (the rest of line 63 is order GAP's).
    static let asked = "The house has been asked."
    /// Ours: the spoken name of the code card's way back to the name card (an arrow, no letters drawn).
    static let back = "Back"
}

/// The house's rule for a name (Alfred/home-hub/recipe-reader/media_people.py clean_name, order GAE), held on the phone
/// too, so a name the house would refuse is answered at once and never sent.
enum HearthNameRule {
    static let maxLength = 24
    static let apostrophes: Set<Character> = ["'", "\u{2019}"]

    /// The name as it is sent (outer spaces trimmed, composed), or nil when the house would refuse it.
    static func clean(_ typed: String) -> String? {
        let name = typed.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)
        guard (1 ... maxLength).contains(name.count), name.allSatisfy(
            { $0.isLetter || $0 == " " || $0 == "-" || apostrophes.contains($0) }
        ),
              name.contains(where: \.isLetter) else { return nil }

        return name
    }

    /// The button is greyed until the field holds a letter (line 62).
    static func buttonOn(_ typed: String) -> Bool {
        typed.contains(where: \.isLetter)
    }
}

/// What a tap on "Ask to come in" comes to.
enum HearthAskOutcome: Equatable {
    /// The house took the ask: its token is kept in the app's own Keychain and the asked screen shows.
    case asked
    /// One plain sentence under the field; the field keeps what was typed.
    case refused(String)
}

/// POST /media/ask's answer, read by its status code, never by the house's own sentence (order GAE).
enum HearthAskRule {
    /// A 200 with a token: the token. Anything else: nil.
    static func token(status: Int, data: Data?) -> String? {
        guard status == 200, let data,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = obj["token"] as? String, token.count >= 20,
              obj["state"] as? String == "waiting"
        else { return nil }

        return token
    }

    /// The sentence under the field for an answer that is not a kept ask: 400 the name rule, 429 the house taking no
    /// more asks, and no answer (0) or any other code the house not answering.
    static func refusal(status: Int) -> String {
        switch status {
        case 400: HearthNameWords.badName
        case 429: HearthNameWords.full
        default: HearthNameWords.noHouse
        }
    }

    static func outcome(status: Int, data: Data?) -> (HearthAskOutcome, String?) {
        if let token = token(status: status, data: data) {
            return (.asked, token)
        }
        return (.refused(refusal(status: status)), nil)
    }

    /// The body of the ask: the name as typed (trimmed), the phone's own id, and "iPhone" or "iPad". Nothing else.
    static func body(name: String, device: String, model: String) -> [String: String] {
        ["name": name, "device": device, "device_name": model]
    }
}

/// The first screen on a phone with no household (the gate's order): a kept ask shows the asked screen, never the
/// name card again; else the name card, or the code card when the person tapped "I have a household code".
enum HearthFirstRule {
    static func screen(asking: Bool, wantsCode: Bool) -> HearthScreen {
        if wantsCode {
            return .codeCard
        }
        return asking ? .asked : .nameCard
    }
}

/// The app's own Keychain item that holds the ask's token (never the shared group; never a log line).
enum HearthAskKeys {
    static let tokenItem = "askToken"
}
