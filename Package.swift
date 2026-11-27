// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlantUMLStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PlantUMLStudioCore", targets: ["PlantUMLStudioCore"]),
        .executable(name: "PlantUMLStudioApp", targets: ["PlantUMLStudioApp"]),
        .executable(name: "plantuml-studio", targets: ["PlantUMLStudioCLI"])
    ],
    targets: [
        .target(
            name: "PlantUMLStudioCore",
            path: "Sources/PlantUMLStudioCore"
        ),
        .executableTarget(
            name: "PlantUMLStudioApp",
            dependencies: ["PlantUMLStudioCore"],
            path: "Sources/PlantUMLStudioApp"
        ),
        .executableTarget(
            name: "PlantUMLStudioCLI",
            dependencies: ["PlantUMLStudioCore"],
            path: "Sources/PlantUMLStudioCLI"
        ),
        .testTarget(
            name: "PlantUMLStudioCoreTests",
            dependencies: ["PlantUMLStudioCore"],
            path: "Tests/PlantUMLStudioCoreTests"
        )
    ]
)
