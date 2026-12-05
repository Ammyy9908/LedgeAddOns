// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceTranscribe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.34.0")],
    targets: [
        // What the add-on knows and what it shows, testable without Ledge.
        .target(name: "VoiceTranscribeCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: a session that sends what Core builds.
        .executableTarget(name: "VoiceTranscribe", dependencies: ["VoiceTranscribeCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "VoiceTranscribeTests", dependencies: ["VoiceTranscribeCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
