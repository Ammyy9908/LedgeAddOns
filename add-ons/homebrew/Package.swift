// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Homebrew",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.27.0")],
    targets: [
        // Running brew, what it answers, the model and what each surface draws, testable without Ledge or Homebrew.
        .target(name: "HomebrewCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: which commands run and when, and the settings.
        .executableTarget(name: "Homebrew", dependencies: ["HomebrewCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "HomebrewTests", dependencies: ["HomebrewCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
