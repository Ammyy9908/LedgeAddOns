// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrackpadEdges",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.27.0")],
    targets: [
        // Which touches are slides, the model and what each surface shows, testable without Ledge or a trackpad.
        .target(name: "TrackpadEdgesCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: listens to the trackpad and changes the levels.
        .executableTarget(name: "TrackpadEdges", dependencies: ["TrackpadEdgesCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "TrackpadEdgesTests", dependencies: ["TrackpadEdgesCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
