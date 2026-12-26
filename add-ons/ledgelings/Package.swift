// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ledgelings",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.39.0")],
    targets: [
        // The drawings, care, and what Claude Code's hooks say, testable without a screen.
        .target(name: "LedgelingsCore"),
        // The program Ledge runs: the pet's window, its card and the settings page.
        .executableTarget(name: "Ledgelings", dependencies: ["LedgelingsCore", .product(name: "LedgeKit", package: "LedgeKit")],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "LedgelingsTests", dependencies: ["LedgelingsCore"]),
    ]
)
