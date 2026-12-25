// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bookmarks",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.38.0")],
    targets: [
        // The library, its files, browser bookmarks and what Ledge draws, testable without Ledge or the network.
        .target(name: "BookmarksCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: the disk, the network, the clipboard and the file panels.
        .executableTarget(name: "Bookmarks", dependencies: ["BookmarksCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "BookmarksTests", dependencies: ["BookmarksCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
