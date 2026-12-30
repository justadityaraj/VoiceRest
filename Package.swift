// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceApp",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "VoiceAppCore"),
        .executableTarget(name: "VoiceApp", dependencies: ["VoiceAppCore"]),
        .executableTarget(name: "VoiceAppSelfCheck", dependencies: ["VoiceAppCore"])
    ],
    swiftLanguageModes: [.v5]
)
