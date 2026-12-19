// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "InputEngine",
    platforms: [
        .iOS("26.0"),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "InputEngine",
            targets: ["InputEngine"]
        ),
        .executable(
            name: "RimeDictCompiler",
            targets: ["RimeDictCompiler"]
        ),
    ],
    dependencies: [
        .package(path: "../KeyboardCore"),
        .package(url: "https://github.com/ghostflyby/librime-xcframework.git", exact: "1.18.0-pack.0.0.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.21"),
    ],
    targets: [
        // Headers-only dependency on `Rime` so app/extension targets control linking
        // via `RimeDynamic` / `RimeDynamicStub` without duplicate symbols.
        .target(
            name: "InputEngine",
            dependencies: [
                .product(name: "KeyboardCore", package: "KeyboardCore"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                .product(name: "Rime", package: "librime-xcframework"),
                // Xcode promotes shared SwiftPM products to dynamic frameworks in app-hosted test graphs;
                // link via RimeDynamicStub on iOS so host/extension share one RimeDynamic.framework while macOS uses RimeStatic.
                .product(name: "RimeDynamicStub", package: "librime-xcframework", condition: .when(platforms: [.iOS])),
            ]
        ),
        .executableTarget(
            name: "RimeDictCompiler",
            dependencies: [
                .product(name: "Rime", package: "librime-xcframework"),
                .product(name: "RimeStatic", package: "librime-xcframework"),
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
            ]
        ),
        .testTarget(
            name: "InputEngineTests",
            dependencies: [
                "InputEngine",
                .product(name: "KeyboardCore", package: "KeyboardCore"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                .product(name: "RimeStatic", package: "librime-xcframework"),
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
            ]
        ),
    ]
)
