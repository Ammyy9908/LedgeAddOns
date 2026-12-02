// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WindowPreviews",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.30.0")],
    targets: [
        // What the add-on knows and what it shows, testable without Ledge.
        .target(name: "WindowPreviewsCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: a session that sends what Core builds.
        .executableTarget(name: "WindowPreviews", dependencies: ["WindowPreviewsCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "WindowPreviewsTests", dependencies: ["WindowPreviewsCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
