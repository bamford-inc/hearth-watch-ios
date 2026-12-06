//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthGear.swift: the gear at the top right of the shelf (order 2026-11-16-1728-CIT) [via Engineer]. Ours,
// MPL-2.0. Every path in the app and in USER-SCRIPT.md says "the gear in Hearth Watch, then House" (section 6, "A gear,
// where the borrowed app draws a picture"), so upstream's Settings button draws this gear and never the person's
// picture. Drawn as the picked home render (`home-pill-2`, the first-ranked home of design/2026-11-15-app): the outline
// system gear, regular weight, about 24 points across, in the house ink. The button keeps upstream's label "Settings".
//

import SwiftUI

struct HearthGear: View {

    var body: some View {
        Image(systemName: "gearshape")
            .font(.system(size: 24, weight: .regular))
            .foregroundStyle(HearthPalette.ink)
            .accessibilityIdentifier("hw.gear")
    }
}
