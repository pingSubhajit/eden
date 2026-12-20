// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Eden",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Eden", targets: ["Eden"]),
        .library(name: "DevToolsLite", type: .dynamic, targets: ["DevToolsLite"]),
        .library(name: "DevToolsFull", type: .dynamic, targets: ["DevToolsFull"]),
    ],
    dependencies: [
        // What the Mac app shares with Eden for iPhone and iPad.
        .package(path: "../../packages/EdenCore"),
    ],
    targets: [
        .target(name: "EdenPluginAPI", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Both packages compile the same tools via their Shared symlink.
        .target(name: "DevToolsLite", dependencies: ["EdenPluginAPI"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "DevToolsFull", dependencies: ["EdenPluginAPI"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "DevToolsFullUnitTests",
            dependencies: ["DevToolsFull", "DevToolsLite", "EdenPluginAPI"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Eden",
            dependencies: ["EdenPluginAPI", .product(name: "EdenCore", package: "EdenCore")],
            path: "Sources/Eden",
            // Same reasoning as the canvas app next door: the whole interface is
            // main-thread by nature, and Swift 6's strict isolation buys nothing
            // here but ceremony.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "EdenTests",
            dependencies: [
                "Eden", "EdenPluginAPI",
                .product(name: "EdenCore", package: "EdenCore"),
                .product(name: "EdenCoreTesting", package: "EdenCore"),
            ],
            path: "Tests/EdenTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
