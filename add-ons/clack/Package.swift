// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Clack",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.39.0")],
    targets: [
        // What the add-on knows, what it shows and its sounds, testable without Ledge.
        .target(name: "ClackCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: a session that plays a sound for each key and sends what Core builds.
        .executableTarget(name: "Clack", dependencies: ["ClackCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "ClackTests", dependencies: ["ClackCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
