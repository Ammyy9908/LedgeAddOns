// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadAloud",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.40.0")],
    targets: [
        // The queue, getting text out of files and pages, and what Ledge draws, testable without Ledge.
        .target(name: "ReadAloudCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: saving, fetching links and asking Ledge to read.
        .executableTarget(name: "ReadAloud", dependencies: ["ReadAloudCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "ReadAloudTests", dependencies: ["ReadAloudCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
