//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

struct RootView: View {

    @StateObject
    private var rootCoordinator: RootCoordinator = .init()

    var body: some View {
        ZStack {
            switch rootCoordinator.state {
            case .initial:
                // Hearth Watch (order CGI): the kept shelf while the borrowed app starts, on a phone the house last opened to
                HearthEarlyShelf {
                    ProgressView()
                }

            case .error:
                ErrorView(error: rootCoordinator.error ?? ErrorMessage(L10n.unknownError))

            case .ready:
                // Hearth Watch (order CGH): the house gate in place of the server and user screens
                HearthGate()
            }
        }
        .animation(.linear(duration: 0.1), value: rootCoordinator.state)
        .task {
            HearthPerf.mark("root-task")
            rootCoordinator.start()
        }
    }
}
