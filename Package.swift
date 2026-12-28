// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vellum",
    platforms: [.iOS(.v16)],
    products: [
        .executable(name: "Vellum", targets: ["VellumApp"]),
    ],
    targets: [
        .target(
            name: "VellumCore"
        ),
        .executableTarget(
            name: "VellumApp",
            dependencies: ["VellumCore"]
        ),
        .testTarget(
            name: "VellumCoreTests",
            dependencies: ["VellumCore"]
        ),
    ]
)
