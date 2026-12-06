//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import MPVCore

/// Resolves the configured pipeline separately from the screen's actual output.
struct MPVHDRSurfacePolicy {

    let usesExtendedDynamicRange: Bool
    let dynamicRange: MPVPresentationStatus.DynamicRange
    let fallbackReason: MPVPresentationStatus.FallbackReason?

    init(
        displaySupportsHDR: Bool,
        native: Bool,
        policy: MPVPlayerConfiguration.HDRPolicy,
        sourceIsHDR: Bool,
        supportsLayerPolicy: Bool,
        supportsMetalHDR: Bool
    ) {
        if native {
            usesExtendedDynamicRange = false // AVFoundation owns conversion.

            guard supportsLayerPolicy else {
                dynamicRange = .automatic
                fallbackReason = policy == .automatic ? nil : .unsupportedPolicy
                return
            }

            switch policy {
            case .automatic: dynamicRange = .automatic
            case .disabled: dynamicRange = .sdr
            case .always: dynamicRange = .hdr
            case .constrained: dynamicRange = .constrainedHDR
            }

            fallbackReason = policy != .disabled && !displaySupportsHDR
                && (sourceIsHDR || policy != .automatic)
                ? .displayDoesNotSupportHDR : nil

            return
        }

        let requestsHDR = policy == .always || policy == .constrained
            || (policy == .automatic && sourceIsHDR)
        usesExtendedDynamicRange = requestsHDR && displaySupportsHDR && supportsMetalHDR

        dynamicRange = usesExtendedDynamicRange
            ? (policy == .constrained && supportsLayerPolicy ? .constrainedHDR : .hdr)
            : .sdr

        if requestsHDR && !supportsMetalHDR {
            fallbackReason = .unsupportedPolicy
        } else if requestsHDR && !displaySupportsHDR {
            fallbackReason = .displayDoesNotSupportHDR
        } else if policy == .constrained && !supportsLayerPolicy {
            fallbackReason = .unsupportedPolicy
        } else {
            fallbackReason = nil
        }
    }
}
