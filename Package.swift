// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "lanternforge-build-server",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "BuildServerCore", targets: ["BuildServerCore"]),
        .executable(name: "LanternForge", targets: ["LanternForge"])
    ],
    targets: [
        .target(name: "BuildServerCore"),
        .executableTarget(
            name: "LanternForge",
            dependencies: ["BuildServerCore"],
            path: "Sources/MacBuildServer"
        ),
        .testTarget(
            name: "BuildServerCoreTests",
            dependencies: ["BuildServerCore"]
        )
    ]
)
