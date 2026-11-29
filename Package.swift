// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "RoomcraftCore", targets: ["RoomcraftCore"]),
]

var targets: [Target] = [
    .target(
        name: "RoomcraftCore",
        path: "Sources/RoomcraftCore"
    ),
    .testTarget(
        name: "RoomcraftCoreTests",
        dependencies: ["RoomcraftCore"],
        path: "Tests/RoomcraftCoreTests"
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
    targets: targets
)
