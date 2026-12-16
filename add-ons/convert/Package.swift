// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Convert", platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.20.0")],
    targets: [
        .target(name: "ConvertCore"),
        .executableTarget(name: "Convert", dependencies: ["ConvertCore", "LedgeKit"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "ConvertTests", dependencies: ["ConvertCore"])
    ])
