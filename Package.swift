// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "HerculesResolve",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "HerculesResolveCore", targets: ["HerculesResolveCore"]),
        .executable(name: "HerculesResolve", targets: ["HerculesResolve"]),
    ],
    targets: [
        .target(
            name: "HerculesResolveCore",
            path: "Sources/HerculesResolveCore"
        ),
        .executableTarget(
            name: "HerculesResolve",
            dependencies: ["HerculesResolveCore"],
            path: "Sources/HerculesResolve",
            resources: [
                .copy("Resources/controller.jpg"),
                .copy("Resources/icon.png"),
                .copy("Resources/profiles.default.json"),
                .copy("Resources/scripts"),
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreMIDI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
        .testTarget(
            name: "HerculesResolveTests",
            dependencies: ["HerculesResolveCore"],
            path: "Tests/HerculesResolveTests"
        ),
    ]
)
