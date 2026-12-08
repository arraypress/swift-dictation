// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "swift-dictation",
    // macOS 26 is the engine's floor: SpeechAnalyzer, the reason no model
    // has to be downloaded, does not exist before it.
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "Dictation", targets: ["Dictation"]),
    ],
    dependencies: [
        .package(url: "https://github.com/arraypress/swift-speech-transcriber.git", "2.1.0"..<"3.0.0"),
    ],
    targets: [
        .target(
            name: "Dictation",
            dependencies: [
                .product(name: "SpeechTranscriber", package: "swift-speech-transcriber"),
                .product(name: "WhisperTranscriber", package: "swift-speech-transcriber"),
                .product(name: "MLXTranscriber", package: "swift-speech-transcriber"),
            ]
        ),
        .testTarget(name: "DictationTests", dependencies: ["Dictation"]),
    ]
)

// Swift 7's import rule, today: a file must import every module whose members
// it uses, rather than leaning on another file's imports.
for target in package.targets where target.type != .system && target.type != .binary && target.type != .plugin {
    target.swiftSettings = (target.swiftSettings ?? []) + [.enableUpcomingFeature("MemberImportVisibility")]
}
