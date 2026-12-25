// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Topograph",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TopographCore", targets: ["TopographCore"]),
        .executable(name: "TopographApp", targets: ["TopographApp"]),
        .executable(name: "topograph", targets: ["TopographCLI"])
    ],
    targets: [
        .target(
            name: "TopographCore",
            path: "Sources/TopographCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "TopographApp",
            dependencies: ["TopographCore"],
            path: "Sources/TopographApp"
        ),
        .executableTarget(
            name: "TopographCLI",
            dependencies: ["TopographCore"],
            path: "Sources/TopographCLI"
        ),
        .testTarget(
            name: "TopographCoreTests",
            dependencies: ["TopographCore"],
            path: "Tests/TopographCoreTests"
        )
    ]
)
