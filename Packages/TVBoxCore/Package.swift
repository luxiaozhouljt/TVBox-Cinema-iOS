// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TVBoxCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "TVBoxCore",
            targets: ["TVBoxCore"]
        )
    ],
    targets: [
        .target(
            name: "TVBoxCore",
            path: "Sources/TVBoxCore"
        ),
        .testTarget(
            name: "TVBoxCoreTests",
            dependencies: ["TVBoxCore"],
            path: "Tests/TVBoxCoreTests"
        )
    ]
)
