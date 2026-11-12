// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Shepherd",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Shepherd", targets: ["Shepherd"]),
    ],
    targets: [
        .target(name: "ShepherdCore"),
        .executableTarget(name: "Shepherd", dependencies: ["ShepherdCore"]),
        .testTarget(name: "ShepherdCoreTests", dependencies: ["ShepherdCore"]),
    ]
)
