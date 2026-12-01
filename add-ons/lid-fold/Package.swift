// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LidFold",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.28.0")],
    targets: [
        // What the add-on knows and what it shows, testable without Ledge.
        .target(name: "LidFoldCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: a session that sends what Core builds.
        .executableTarget(name: "LidFold", dependencies: ["LidFoldCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "LidFoldTests", dependencies: ["LidFoldCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
