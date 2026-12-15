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
        // Prebuilt Universal macOS (arm64 + x86_64) transcribe.cpp v0.6.0 with embedded Apple Metal GPU acceleration
        .binaryTarget(
            name: "CTranscribe",
            url: "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip",
            checksum: "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
        ),
        .target(
            name: "VibeRemoteCore",
            path: "Sources/VibeRemoteCore",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .executableTarget(
            name: "VibeRemoteCompanion",
            dependencies: ["VibeRemoteCore", "CTranscribe"],
            path: "Sources/VibeRemoteCompanion",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Accelerate"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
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
