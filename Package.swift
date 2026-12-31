// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Nibmark",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NibmarkCore"),
        .target(name: "NibmarkEditor", dependencies: ["NibmarkCore"]),
        .executableTarget(name: "Nibmark", dependencies: ["NibmarkCore", "NibmarkEditor"]),
        .testTarget(name: "NibmarkCoreTests", dependencies: ["NibmarkCore"]),
        .testTarget(name: "NibmarkEditorTests", dependencies: ["NibmarkEditor", "NibmarkCore"]),
    ]
)
