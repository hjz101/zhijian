// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KeyboardCore",
    platforms: [
        .iOS("26.0"),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "KeyboardCore",
            targets: ["KeyboardCore"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.21"),
    ],
    targets: [
        .target(
            name: "KeyboardCore",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .testTarget(
            name: "KeyboardCoreTests",
            dependencies: ["KeyboardCore"]
        ),
    ]
)
