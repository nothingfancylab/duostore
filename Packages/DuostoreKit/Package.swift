// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DuostoreKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "DuostoreCore", targets: ["DuostoreCore"]),
        .library(name: "DuostoreDemo", targets: ["DuostoreDemo"]),
        .library(name: "DuostoreFeatures", targets: ["DuostoreFeatures"])
    ],
    targets: [
        .target(name: "DuostoreCore"),
        .target(name: "DuostoreDemo", dependencies: ["DuostoreCore"]),
        .target(name: "DuostoreFeatures", dependencies: ["DuostoreCore", "DuostoreDemo"]),
        .testTarget(name: "DuostoreCoreTests", dependencies: ["DuostoreCore"]),
        .testTarget(name: "DuostoreDemoTests", dependencies: ["DuostoreDemo"]),
        .testTarget(name: "DuostoreFeaturesTests", dependencies: ["DuostoreFeatures", "DuostoreDemo"])
    ],
    swiftLanguageModes: [.v6]
)
