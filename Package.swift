// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Voicerest",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "VoiceAudioRT"),
        .target(name: "VoicerestCore", dependencies: ["VoiceAudioRT"]),
        .executableTarget(name: "Voicerest", dependencies: ["VoicerestCore"]),
        .executableTarget(name: "VoicerestSelfCheck", dependencies: ["VoicerestCore", "VoiceAudioRT"])
    ],
    swiftLanguageModes: [.v5]
)
