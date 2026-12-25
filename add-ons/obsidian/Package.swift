// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Obsidian",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.37.0")],
    targets: [
        // The vault's files, daily notes, and what Ledge draws, testable without Ledge or Obsidian.
        .target(name: "ObsidianCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: saved choices, the clock and opening Obsidian.
        .executableTarget(name: "Obsidian", dependencies: ["ObsidianCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "ObsidianTests", dependencies: ["ObsidianCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
