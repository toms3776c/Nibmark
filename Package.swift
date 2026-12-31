// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Nibmark",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NibmarkCore"),
        .executableTarget(name: "Nibmark", dependencies: ["NibmarkCore"]),
        .testTarget(name: "NibmarkCoreTests", dependencies: ["NibmarkCore"]),
    ]
)
