// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "CutOut", platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.20.0")],
    targets: [
        .target(name: "CutOutCore"),
        .executableTarget(name: "CutOut", dependencies: ["CutOutCore", "LedgeKit"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CutOutTests", dependencies: ["CutOutCore"])
    ])
