// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIWorklog",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.36.0")],
    targets: [
        // Reading sessions, prices, the ledger and what each surface draws, testable without Ledge.
        .target(name: "AIWorklogCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: the files, git and the clock.
        .executableTarget(name: "AIWorklog", dependencies: ["AIWorklogCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "AIWorklogTests", dependencies: ["AIWorklogCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
