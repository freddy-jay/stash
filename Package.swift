// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Stash",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "StashCore"),
        .executableTarget(name: "Stash", dependencies: ["StashCore"]),
        .testTarget(name: "StashCoreTests", dependencies: ["StashCore"]),
    ]
)
