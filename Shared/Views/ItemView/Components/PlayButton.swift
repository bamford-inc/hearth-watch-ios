//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import Logging
import SwiftUI

struct PlayButton: View {

    @AppTheme
    private var theme

    @ObservedObject
    var provider: ItemContentGroupProvider

    @PlayMedia
    private var playMedia

    // Hearth Watch (order CGI): Play is greyed while the house is unreachable
    @ObservedObject
    private var hearthReach = HearthReach.shared
    // Hearth Watch (order CJJ): Play is greyed while a boy's screen waits for a film to be cleaned
    @ObservedObject
    private var hearthFilter = HearthFilter.shared
    // Hearth Watch (order DAZ): a film on the device plays with nothing connected
    @ObservedObject
    private var hearthOffline = HearthOffline.shared

    private var mediaSource: String? {
        guard provider.playbackIntent?.item.mediaSources?.count ?? 0 > 1 else { return nil }

        return provider.playbackIntent?.mediaSource?.displayTitle
    }

    private func play(fromBeginning: Bool = false) {
        guard var playbackIntent = provider.playbackIntent ?? hearthOffline.intent(provider.item.id) else {
            provider.logger.error("Play selected with no playback intent")
            return
        }

        if fromBeginning {
            playbackIntent.configuration.startSeconds = .zero
        }

        playMedia(intent: playbackIntent)
    }

    var body: some View {
        Button {
            play()
        } label: {
            HStack {
                Image(systemName: "play.fill")

                VStack(spacing: 2) {
                    // Hearth Watch (order CGJ): "Resume from 20:14" where the house holds a place in a film
                    Text(HearthResume.label(provider.playbackIntent?.item) ?? provider.playbackIntent?.item.playButtonLabel ?? L10n.play)

                    if let mediaSource {
                        Marquee(mediaSource, speed: 40, delay: 3, fade: 5)
                            .font(.caption)
                            .fontWeight(.medium)
                    }
                }
            }
            .font(.callout)
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backport
            .glassEffect(
                .regular.selection(
                    tint: theme.accentColor,
                    foregroundColor: theme.accentColor.overlayColor
                ),
                in: .capsule
            )
        }
        .buttonBorderShape(.capsule)
        .buttonStyle(BasicHoverButtonStyle())
        .accessibilityLabel(L10n.play)
        .accessibilityValue(HearthResume.label(provider.playbackIntent?.item) ?? provider.playbackIntent?.item.playButtonLabel ?? L10n.play)
        .contextMenu {
            if (provider.playbackIntent?.item.userData?.playbackPositionTicks ?? 0) > 0 {
                Button(L10n.playFromBeginning, systemImage: "gobackward") {
                    play(fromBeginning: true)
                }
            }
        }
        .disabled(!HearthReachRule.playAllowed(
            unreachable: hearthReach.unreachable && !hearthOffline.playable(provider.item.id),
            hasIntent: provider.playbackIntent != nil || hearthOffline.playable(provider.item.id)
        ) || !hearthFilter.playAllowed(provider.item.id))
        .hearthGreyed((hearthReach.unreachable && !hearthOffline.playable(provider.item.id)) || !hearthFilter.playAllowed(provider.item.id))
    }
}
