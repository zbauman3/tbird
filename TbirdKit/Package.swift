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
        .library(name: "LayaModel", targets: ["LayaModel"]),
        .library(name: "SpeechInput", targets: ["SpeechInput"]),
        .library(name: "AppleSpeech", targets: ["AppleSpeech"]),
        .library(name: "VoiceCommands", targets: ["VoiceCommands"]),
        .library(name: "VoiceUI", targets: ["VoiceUI"]),
        .executable(name: "voice-model", targets: ["VoiceModelTool"]),
    ],
    targets: [
        .target(name: "EditorCore"),
        .target(name: "EditorUI", dependencies: ["EditorCore"]),
        .target(name: "WordFormat", dependencies: ["EditorCore"]),
        .target(name: "MarkdownFormat", dependencies: ["EditorCore"]),
        .target(name: "HTMLFormat", dependencies: ["EditorCore"]),
        .target(name: "SpeechInput"),
        .target(name: "AppleSpeech", dependencies: ["SpeechInput"]),
        .target(name: "Decisions"),
        .target(name: "LayaModel", dependencies: ["Decisions"]),
        .target(name: "VoiceCommands", dependencies: ["EditorCore", "Decisions", "SpeechInput"]),
        .target(name: "VoiceUI", dependencies: ["SpeechInput", "VoiceCommands"]),
        .executableTarget(name: "VoiceModelTool", dependencies: ["VoiceCommands", "Decisions", "LayaModel"]),
        .testTarget(name: "EditorCoreTests", dependencies: ["EditorCore"]),
        .testTarget(name: "EditorUITests", dependencies: ["EditorUI", "EditorCore"]),
        .testTarget(name: "WordFormatTests", dependencies: ["WordFormat", "EditorCore"]),
        .testTarget(name: "MarkdownFormatTests", dependencies: ["MarkdownFormat", "EditorCore"]),
        .testTarget(name: "HTMLFormatTests", dependencies: ["HTMLFormat", "EditorCore"]),
        .testTarget(name: "SpeechInputTests", dependencies: ["SpeechInput"]),
        .testTarget(name: "AppleSpeechTests", dependencies: ["AppleSpeech", "SpeechInput", "VoiceCommands"]),
        .testTarget(name: "VoiceCommandsTests", dependencies: ["VoiceCommands", "EditorCore", "Decisions", "SpeechInput"], resources: [.copy("Phrases")]),
        .testTarget(name: "DecisionsTests", dependencies: ["Decisions"]),
        .testTarget(name: "LayaModelTests", dependencies: ["LayaModel", "Decisions"]),
        .testTarget(name: "VoiceUITests", dependencies: ["VoiceUI", "VoiceCommands", "EditorCore", "SpeechInput"]),
    ],
    swiftLanguageModes: [.v6]
)
