//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import MPVCore
#if canImport(UIKit)
import SwiftUI
import UIKit

typealias PlatformColor = UIColor
/// The UIKit view type used by the video surface.
public typealias MPVPlatformView = UIView
typealias PlatformViewRepresentable = UIViewRepresentable
typealias PlatformWindow = UIWindow
#elseif canImport(AppKit)
import AppKit
import SwiftUI

typealias PlatformColor = NSColor
/// The AppKit view type used by the video surface.
public typealias MPVPlatformView = NSView
typealias PlatformViewRepresentable = NSViewRepresentable
typealias PlatformWindow = NSWindow
#endif
