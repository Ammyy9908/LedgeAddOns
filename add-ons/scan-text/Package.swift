// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "ScanText", platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.20.0")],
    targets: [
        .target(name: "ScanTextCore"),
        .executableTarget(name: "ScanText", dependencies: ["ScanTextCore", "LedgeKit"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "ScanTextTests", dependencies: ["ScanTextCore"])
    ])
