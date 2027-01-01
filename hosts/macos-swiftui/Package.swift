// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FerroMemories",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "FerroScopedKnowledge", type: .dynamic, targets: ["FerroScopedKnowledge"]),
        .executable(name: "ferro-memories-knowledge", targets: ["FerroKnowledgeWorker"]),
        .executable(name: "FerroMemories", targets: ["FerroMemories"]),
        .executable(name: "ferro-memories", targets: ["FerroMemoriesCli"]),
        .library(name: "FerroMemoriesKit", targets: ["FerroMemoriesKit"]),
    ],
    targets: [
        .target(name: "FerroScopedKnowledge"),
        .executableTarget(name: "FerroKnowledgeWorker", dependencies: ["FerroScopedKnowledge"]),
        .testTarget(name: "ScopedKnowledgeTests", dependencies: ["FerroScopedKnowledge"], resources: [.copy("Vectors")]),
        .target(
            name: "FerroMemoriesKit",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .executableTarget(
            name: "FerroMemoriesCli",
            dependencies: ["FerroMemoriesKit"]
        ),
        .executableTarget(
            name: "FerroMemories",
            dependencies: ["FerroMemoriesKit"],
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "FerroMemoriesTests",
            dependencies: ["FerroMemories", "FerroMemoriesKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "FerroMemoriesKitTests",
            dependencies: ["FerroMemoriesKit"]
        ),
        .testTarget(
            name: "FerroMemoriesCliTests",
            dependencies: ["FerroMemoriesCli", "FerroMemoriesKit"]
        ),
    ]
)
