// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GhosttyWorkspace",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Manifold", path: "../.."),
        .package(url: "https://github.com/hudsonkit/Termini.git", revision: "140238ec0d03ce0ad794765a6ceebcf2445f0894")
    ],
    targets: [
        .executableTarget(name: "GhosttyWorkspace", dependencies: [
            .product(name: "Manifold", package: "Manifold"), .product(name: "Termini", package: "Termini")
        ])
    ]
)
