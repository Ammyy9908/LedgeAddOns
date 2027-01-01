// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Haul",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/Ammyy9908/LedgeKit.git", exact: "0.38.0")],
    targets: [
        // Links, running yt-dlp, what it answers, and what each surface draws, testable without Ledge or yt-dlp.
        .target(name: "HaulCore", dependencies: [.product(name: "LedgeKit", package: "LedgeKit")]),
        // The program Ledge runs: the clipboard when Paste is pressed, the files, and what runs when.
        .executableTarget(name: "Haul", dependencies: ["HaulCore", .product(name: "LedgeKit", package: "LedgeKit")]),
        .testTarget(name: "HaulTests", dependencies: ["HaulCore", .product(name: "LedgeKit", package: "LedgeKit")]),
    ]
)
