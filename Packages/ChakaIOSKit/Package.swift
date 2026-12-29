// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ChakaIOSKit",
    platforms: [
        .iOS(.v16),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "ChakaIOSKit",
            targets: ["ChakaIOSKit"]
        ),
    ],
    targets: [
        .target(
            name: "ChakaIOSKit",
            path: "Sources/ChakaIOSKit"
        ),
        .testTarget(
            name: "ChakaIOSKitTests",
            dependencies: ["ChakaIOSKit"],
            path: "Tests/ChakaIOSKitTests"
        ),
    ]
)
