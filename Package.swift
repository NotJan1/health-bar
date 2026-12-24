// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HealthBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "HealthBar", targets: ["HealthBar"])
    ],
    targets: [
        .target(
            name: "HealthBarCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "HealthBar",
            dependencies: ["HealthBarCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Phase 1 verification tool: dumps raw sensor access to the terminal.
        .executableTarget(
            name: "smcprobe",
            dependencies: ["HealthBarCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "HealthBarCoreTests",
            dependencies: ["HealthBarCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
