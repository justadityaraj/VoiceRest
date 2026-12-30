// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceApp",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "VoiceAudioRT"),
        .target(name: "VoiceAppCore", dependencies: ["VoiceAudioRT"]),
        .executableTarget(name: "VoiceApp", dependencies: ["VoiceAppCore"]),
        .executableTarget(name: "VoiceAppSelfCheck", dependencies: ["VoiceAppCore", "VoiceAudioRT"])
    ],
    swiftLanguageModes: [.v5]
)
