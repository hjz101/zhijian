// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KeyboardRenderer",
    platforms: [
        .iOS("26.0"),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "KeyboardRendererCore",
            targets: ["KeyboardRendererCore"]
        ),
        .library(
            name: "KeyboardRenderer",
            targets: ["KeyboardRenderer"]
        ),
    ],
    dependencies: [
        .package(path: "../KeyboardCore"),
        .package(path: "../InputEngine"),
    ],
    targets: [
        .target(
            name: "KeyboardRendererCore",
            dependencies: [
                .product(name: "KeyboardCore", package: "KeyboardCore"),
            ]
        ),
        .target(
            name: "KeyboardRenderer",
            dependencies: [
                "KeyboardRendererCore",
                .product(name: "KeyboardCore", package: "KeyboardCore"),
                .product(name: "InputEngine", package: "InputEngine"),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "KeyboardRendererCoreTests",
            dependencies: [
                "KeyboardRendererCore",
                .product(name: "KeyboardCore", package: "KeyboardCore"),
            ]
        ),
    ]
)
