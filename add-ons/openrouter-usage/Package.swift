// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenRouterUsage",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.27.0")],
    targets: [
        // What OpenRouter answers, the model and what each surface draws, testable without Ledge or the network.
        .target(name: "OpenRouterUsageCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: the Keychain, the requests and the clock.
        .executableTarget(name: "OpenRouterUsage", dependencies: ["OpenRouterUsageCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "OpenRouterUsageTests", dependencies: ["OpenRouterUsageCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
