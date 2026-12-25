// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SelectionBar",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.37.0")],
    targets: [
        // What the add-on knows and what it shows, testable without Ledge.
        .target(name: "SelectionBarCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: a session that sends what Core builds.
        .executableTarget(name: "SelectionBar", dependencies: ["SelectionBarCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "SelectionBarTests", dependencies: ["SelectionBarCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
