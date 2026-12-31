// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cutout",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.27.0")],
    targets: [
        // What gets captured, file names, the settings and what each surface shows, testable without a screen.
        .target(name: "CutoutCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: pauses the screen, lets the person pick, and shows the result in a corner.
        .executableTarget(name: "Cutout", dependencies: ["CutoutCore", .product(name: "LedgeKit", package: "LedgeKit")],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CutoutTests", dependencies: ["CutoutCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
