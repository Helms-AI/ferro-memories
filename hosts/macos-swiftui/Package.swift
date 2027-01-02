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
    dependencies: [
        .package(url: "https://github.com/Helms-AI/ferro-ui.git", revision: "6d0cbfaad745e9bbac114901aa4e89e773e94456"),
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
            dependencies: [
                "FerroMemoriesKit",
                .product(name: "FerroUIThemeKit", package: "ferro-ui"),
                .product(name: "FerroUIWindow", package: "ferro-ui"),
            ],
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
