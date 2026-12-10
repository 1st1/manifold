// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Manifold",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "Manifold", targets: ["Manifold"]),
        .executable(name: "manifold-demo", targets: ["ManifoldDemo"]),
        .executable(name: "field-notes", targets: ["FieldNotes"])
    ],
    targets: [
        .target(name: "Manifold"),
        .executableTarget(name: "ManifoldDemo", dependencies: ["Manifold"], path: "Examples/BendChrome"),
        .executableTarget(name: "FieldNotes", dependencies: ["Manifold"], path: "Examples/FieldNotes"),
        .testTarget(name: "ManifoldTests", dependencies: ["Manifold"])
    ]
)
