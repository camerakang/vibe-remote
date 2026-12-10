// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VibeRemoteCompanion",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "VibeRemoteCore",
            targets: ["VibeRemoteCore"]
        ),
        .executable(
            name: "VibeRemoteCompanion",
            targets: ["VibeRemoteCompanion"]
        ),
        .executable(
            name: "VibeRemoteSelfTest",
            targets: ["VibeRemoteSelfTest"]
        ),
    ],
    targets: [
        .target(
            name: "VibeRemoteCore",
            path: "Sources/VibeRemoteCore",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .executableTarget(
            name: "VibeRemoteCompanion",
            dependencies: ["VibeRemoteCore"],
            path: "Sources/VibeRemoteCompanion",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "VibeRemoteSelfTest",
            dependencies: ["VibeRemoteCore"],
            path: "Sources/VibeRemoteSelfTest",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
    ]
)
