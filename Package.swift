// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "RoomcraftCore", targets: ["RoomcraftCore"]),
    .executable(name: "roomcraft", targets: ["RoomcraftCLI"]),
]

var targets: [Target] = [
    .target(
        name: "RoomcraftCore",
        dependencies: [
            .product(name: "ZIPFoundation", package: "ZIPFoundation"),
        ],
        path: "Sources/RoomcraftCore"
    ),
    .executableTarget(
        name: "RoomcraftCLI",
        dependencies: ["RoomcraftCore"],
        path: "Sources/RoomcraftCLI"
    ),
    .testTarget(
        name: "RoomcraftCoreTests",
        dependencies: ["RoomcraftCore"],
        path: "Tests/RoomcraftCoreTests",
        resources: [.copy("Fixtures")]
    ),
]

#if os(macOS)
products.append(.executable(name: "RoomcraftApp", targets: ["RoomcraftApp"]))
targets.append(
    .executableTarget(
        name: "RoomcraftApp",
        dependencies: ["RoomcraftCore"],
        path: "Sources/RoomcraftApp"
    )
)
#endif

let package = Package(
    name: "Roomcraft",
    platforms: [
        .macOS(.v14),
    ],
    products: products,
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
    ],
    targets: targets
)
