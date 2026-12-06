//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CoreMedia
import VideoToolbox

/// Codec support is capability evidence, never evidence of a particular decode session.
enum MPVAppleHardwareProbe {

    static func supports(_ codec: String?, probe: (CMVideoCodecType) -> Bool = { VTIsHardwareDecodeSupported($0) }) -> Bool? {
        let type: CMVideoCodecType? = switch codec {
        case "h264": kCMVideoCodecType_H264
        case "hevc", "h265": kCMVideoCodecType_HEVC
        case "av1": kCMVideoCodecType_AV1
        case "vp9": kCMVideoCodecType_VP9
        case "mpeg2video": kCMVideoCodecType_MPEG2Video
        default: nil
        }

        return type.map(probe)
    }
}
