// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Nibmark",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NibmarkCore"),
        .target(name: "NibmarkEditor", dependencies: ["NibmarkCore"]),
        .target(name: "NibmarkSettings", dependencies: ["NibmarkCore"]),
        .executableTarget(name: "Nibmark", dependencies: ["NibmarkCore", "NibmarkEditor", "NibmarkSettings"]),
        .testTarget(name: "NibmarkCoreTests", dependencies: ["NibmarkCore"]),
        .testTarget(name: "NibmarkEditorTests", dependencies: ["NibmarkEditor", "NibmarkCore"]),
        .testTarget(name: "NibmarkSettingsTests", dependencies: ["NibmarkSettings", "NibmarkCore"]),
    ]
)
