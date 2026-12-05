// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DuostoreKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "DuostoreCore", targets: ["DuostoreCore"]),
        .library(name: "DuostoreDemo", targets: ["DuostoreDemo"]),
        .library(name: "DuostoreFeatures", targets: ["DuostoreFeatures"]),
        .library(name: "DuostoreSources", targets: ["DuostoreSources"]),
        .library(name: "DuostoreMCP", targets: ["DuostoreMCP"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "0.12.1"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", exact: "2.29.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", exact: "1.8.0"),
        .package(url: "https://github.com/apple/swift-log.git", exact: "1.17.2")
    ],
    targets: [
        .target(name: "DuostoreCore"),
        .target(name: "DuostoreDemo", dependencies: ["DuostoreCore"]),
        .target(name: "DuostoreFeatures", dependencies: ["DuostoreCore", "DuostoreDemo"]),
        .target(name: "DuostoreSources", dependencies: ["DuostoreCore"]),
        .target(
            name: "DuostoreMCP",
            dependencies: [
                "DuostoreCore",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Logging", package: "swift-log")
            ],
            resources: [.copy("Docs")]
        ),
        .testTarget(name: "DuostoreSourcesTests", dependencies: ["DuostoreSources", "DuostoreCore", "DuostoreMCP"]),
        .testTarget(name: "DuostoreCoreTests", dependencies: ["DuostoreCore"]),
        .testTarget(name: "DuostoreDemoTests", dependencies: ["DuostoreDemo"]),
        .testTarget(name: "DuostoreMCPTests", dependencies: ["DuostoreMCP", "DuostoreDemo"]),
        .testTarget(name: "DuostoreFeaturesTests", dependencies: ["DuostoreFeatures", "DuostoreDemo", "DuostoreMCP"])
    ],
    swiftLanguageModes: [.v6]
)
