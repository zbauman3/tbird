// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "TbirdKit",
    platforms: [.macOS("27.3")],
    products: [
        .library(name: "EditorCore", targets: ["EditorCore"]),
        .library(name: "EditorUI", targets: ["EditorUI"]),
        .library(name: "WordFormat", targets: ["WordFormat"]),
        .library(name: "MarkdownFormat", targets: ["MarkdownFormat"]),
        .library(name: "HTMLFormat", targets: ["HTMLFormat"]),
        .library(name: "Decisions", targets: ["Decisions"]),
        .library(name: "Speech", targets: ["Speech"]),
        .library(name: "VoiceCommands", targets: ["VoiceCommands"]),
    ],
    targets: [
        .target(name: "EditorCore"),
        .target(name: "EditorUI", dependencies: ["EditorCore"]),
        .target(name: "WordFormat", dependencies: ["EditorCore"]),
        .target(name: "MarkdownFormat", dependencies: ["EditorCore"]),
        .target(name: "HTMLFormat", dependencies: ["EditorCore"]),
        .target(name: "Speech"),
        .target(name: "Decisions"),
        .target(name: "VoiceCommands", dependencies: ["EditorCore", "Decisions"]),
        .testTarget(name: "EditorCoreTests", dependencies: ["EditorCore"]),
        .testTarget(name: "EditorUITests", dependencies: ["EditorUI", "EditorCore"]),
        .testTarget(name: "WordFormatTests", dependencies: ["WordFormat", "EditorCore"]),
        .testTarget(name: "MarkdownFormatTests", dependencies: ["MarkdownFormat", "EditorCore"]),
        .testTarget(name: "HTMLFormatTests", dependencies: ["HTMLFormat", "EditorCore"]),
        .testTarget(name: "SpeechTests", dependencies: ["Speech"]),
        .testTarget(name: "VoiceCommandsTests", dependencies: ["VoiceCommands", "EditorCore", "Decisions"], resources: [.copy("Phrases")]),
        .testTarget(name: "DecisionsTests", dependencies: ["Decisions"]),
    ],
    swiftLanguageModes: [.v6]
)
