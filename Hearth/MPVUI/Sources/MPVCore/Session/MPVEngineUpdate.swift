//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

package enum MPVEngineUpdate: Sendable {

    case state(MPVPlaybackState)
    case paused(Bool)
    case timing(position: Duration, duration: Duration, isSeekable: Bool)
    case frameRate(Double?)
    case chapter(Int?)
    case videoFrame(Bool)
    case playbackReady(Bool)
    case seekCompleted(MPVSeekResult)
    case externalTrackLoaded(MPVExternalTrackLoadResult)
    case buffer(MPVBufferStatus)
    case media(MPVMediaInformation)
    case diagnostics(MPVPlaybackDiagnostics)
    case dolbyVision(MPVDolbyVisionStatus)
    case color(MPVRenderColorStatus)
    case audio(volume: Double, isMuted: Bool, playbackRate: Double)
    case textSubtitles(TextSubtitleSnapshot)
    case error(MPVPlayerError, fatal: Bool)
    case log(MPVLogMessage)
}
