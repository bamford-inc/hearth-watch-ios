//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import MPVCore

/// Tracks only SwiftUI-created surfaces so removing the current owner can hand
/// rendering back to the most recently active surface that remains on screen.
@MainActor
enum MPVPlayerSurfaceRegistry {

    static let shared = MPVSwiftUISurfaceRegistry<MPVPlatformVideoPlayer>(
        isAttachedToWindow: { $0.window != nil },
        activate: { $0.activateRenderingSurface() }
    )
}
