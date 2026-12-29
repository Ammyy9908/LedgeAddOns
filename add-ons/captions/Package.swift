// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Captions",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.41.0")],
    targets: [
        // The choices and what Ledge draws, testable without Ledge.
        .target(name: "CaptionsCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: saving the choices and asking Ledge to caption.
        .executableTarget(name: "Captions", dependencies: ["CaptionsCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "CaptionsTests", dependencies: ["CaptionsCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
