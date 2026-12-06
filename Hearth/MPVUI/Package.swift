// swift-tools-version: 6.3

import PackageDescription

// Cross-compilation evaluates the manifest on the host. The Android build and
// Skip supply this flag so Apple artifacts never enter the Android graph.
let android = (Context.environment["TARGET_OS_ANDROID"] ?? "0") != "0"

// Hearth Watch (order GCD): MPVUI 0.10.0's engine rebuilt by its own recipe without its GPL parts and
// without libsmbclient (Recipe/), laid here by lay_engine.sh. LGPL: mpv LGPL-2.1-or-later, FFmpeg LGPL-3.0-or-later.
private let binaryTargets: [Target] = android ? [] : [
    .binaryTarget(name: "Libmpv-LGPL", path: "Libmpv.xcframework"),
]
// MPVBUILD_BINARY_TARGETS_END

let package = Package(
    name: "MPVUI",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .tvOS(.v18),
    ],
    products: [.library(name: "MPVCore", targets: ["MPVCore"])] + (android ? [.library(
        name: "MPVCoreAndroid",
        type: .dynamic,
        targets: ["MPVCoreAndroid"]
    )] : []) + (android ? [] : [
        .library(
            name: "MPVUI",
            targets: ["MPVUI"]
        ),
    ]),
    dependencies: [],
    targets: [
        .target(
            name: "CMPV",
            dependencies: android ? [] : ["Libmpv-LGPL"],
            path: "Sources/CMPV",
            publicHeadersPath: "include",
            linkerSettings: android ? [.linkedLibrary("mpv")] : []
        ),
        .target(name: "MPVCore", dependencies: ["CMPV"], path: "Sources/MPVCore"),
    ] + (android ? [.target(name: "MPVCoreAndroid", dependencies: ["MPVCore", "CMPV"], path: "Sources/MPVCoreAndroid")] : []) +
        (android ? [] : [
            .target(
                name: "MPVUI",
                dependencies: [
                    "Libmpv-LGPL",
                    "MPVCore",
                    .target(name: "_MPVUIPictureInPicture", condition: .when(platforms: [.macOS])),
                ],
                path: "Sources",
                exclude: ["MPVCore", "MPVCoreAndroid", "CMPV", "Player/PictureInPicture/_MPVUIPictureInPicture"],
                sources: ["Engine", "Models", "Player", "Views", "MPVCoreExports.swift"],
                linkerSettings: [
                    .linkedFramework("AVFoundation"),
                    .linkedFramework("AVKit"),
                    .linkedFramework("CoreImage"),
                    .linkedFramework("AudioToolbox"),
                    .linkedFramework("CoreAudio"),
                    .linkedFramework("CoreFoundation"),
                    .linkedFramework("CoreGraphics"),
                    .linkedFramework("CoreMedia"),
                    .linkedFramework("CoreText"),
                    .linkedFramework("CoreVideo"),
                    .linkedFramework("Foundation"),
                    .linkedFramework("IOSurface"),
                    .linkedFramework("Metal"),
                    .linkedFramework("QuartzCore"),
                    .linkedFramework("Security"),
                    .linkedFramework("VideoToolbox"),
                    .linkedFramework("AppKit", .when(platforms: [.macOS])),
                    .linkedFramework("OpenGL", .when(platforms: [.macOS])),
                    .linkedFramework("IOKit", .when(platforms: [.macOS])),
                    .linkedFramework("UIKit", .when(platforms: [.iOS, .tvOS, .visionOS])),
                    .linkedLibrary("bz2"),
                    .linkedLibrary("iconv"),
                    .linkedLibrary("expat"),
                    .linkedLibrary("resolv"),
                    .linkedLibrary("xml2"),
                    .linkedLibrary("z"),
                    .linkedLibrary("c++"),
                ]
            ),
            .target(
                name: "_MPVUIPictureInPicture",
                path: "Sources/Player/PictureInPicture/_MPVUIPictureInPicture",
                publicHeadersPath: "include",
                linkerSettings: [.linkedFramework("AppKit", .when(platforms: [.macOS]))]
            ),
        ]) + binaryTargets,
    swiftLanguageModes: [.v6]
)
