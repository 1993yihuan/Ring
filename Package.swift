// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ring",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Ring", targets: ["RingApp"]),
        .library(name: "RingCore", targets: ["RingCore"])
    ],
    targets: [
        .target(
            name: "RingCore",
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .executableTarget(
            name: "RingApp",
            dependencies: ["RingCore"],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "RingCoreTests",
            dependencies: ["RingCore"],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "RingAppTests",
            dependencies: ["RingApp", "RingCore"],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
