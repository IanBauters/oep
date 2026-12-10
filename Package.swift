// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OEPStudio",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OEPKit", targets: ["OEPKit"]),
        .executable(name: "OEPStudio", targets: ["OEPStudio"]),
        .executable(name: "oeptool", targets: ["oeptool"])
    ],
    targets: [
        // The format itself: model, ZIP container, validator and the menu player logic.
        // Foundation and CryptoKit only, so other players can reuse it.
        .target(name: "OEPKit", path: "Sources/OEPKit"),
        // The Mac authoring app.
        .executableTarget(name: "OEPStudio", dependencies: ["OEPKit"], path: "Sources/OEPStudio"),
        // Command-line validator and inspector: `oeptool validate Film.oep`.
        .executableTarget(name: "oeptool", dependencies: ["OEPKit"], path: "Sources/oeptool"),
        .testTarget(name: "OEPKitTests", dependencies: ["OEPKit"], path: "Tests/OEPKitTests")
    ]
)
