//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

package enum MPVAudioStatusParser {

    package static func parse(
        output: String?,
        codec: String?,
        sourceChannels: String?,
        outputChannels: String?,
        outputFormat: String?,
        native: MPVNodeValue?
    ) -> MPVAudioStatus {
        var result = MPVAudioStatus()
        result.output = output
        result.codec = codec
        result.sourceChannels = sourceChannels
        result.outputChannels = outputChannels
        result.outputFormat = outputFormat

        // A stale/foreign native node cannot establish the active output's state.
        if output == "avfoundation", let fields = native?.mapValue {
            result.nativePath = fields["path"]?.stringValue
            result.allowsStereoSpatialization = fields["allows-stereo"]?.boolValue
            result.allowsMultichannelSpatialization = fields["allows-multichannel"]?.boolValue
            result.isSpatialAudioEnabledForRoute = fields["route-spatial-enabled"]?.boolValue
        }

        return result
    }
}
